import AVFoundation
import ReVisionCore
import UIKit

/// The one player behind both the window and the theater, so moving between them never misses a beat.
@Observable
final class Playback {
    let player = AVPlayer()

    private(set) var item: SavedVideo?
    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var isPlaying = false
    /// The segment that was just jumped over, for as long as it's worth offering to go back.
    private(set) var skipped: SkipSegment?
    private(set) var problem: String?
    private(set) var hasCaptions = false
    /// The caption on screen, for the curved theater screen, which can't draw its own.
    private(set) var caption: String?

    /// Counts how often playback has moved to another place, for whoever keeps their own clock.
    private(set) var jumps = 0

    var speed: Float = 1 {
        didSet {
            player.defaultRate = speed
            if isPlaying { player.rate = speed }
        }
    }
    var showsCaptions = false {
        didSet { Task { await selectCaptions() } }
    }

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private var plan = SkipPlan()
    @ObservationIgnored private var lastSaved = 0.0
    /// Jumps the player hasn't finished making. Until it has, it still reports the time it's leaving.
    @ObservationIgnored private var pendingSeeks = 0
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var hideSkipNotice: Task<Void, Never>?
    @ObservationIgnored private let captionReader = CaptionReader()

    init(library: Library, preferences: Preferences) {
        self.library = library
        self.preferences = preferences
        // The player outlives every window, so nothing here needs to be undone.
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        observation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in self?.playingChanged() }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveProgress() }
        }
        captionReader.onCaption = { [weak self] in self?.caption = $0 }
    }

    var layout: VideoLayout { item?.layout ?? VideoLayout() }

    /// Width over height of the picture each eye sees.
    var aspectRatio: Double {
        layout.aspectRatio(frameWidth: item?.width ?? 0, frameHeight: item?.height ?? 0)
    }

    var chapter: Chapter? {
        item?.chapters.last { $0.start <= time }
    }

    func open(_ item: SavedVideo, at time: Double) {
        self.item = item
        self.time = time
        duration = item.duration ?? 0
        lastSaved = time
        plan = SkipPlan(segments: item.skipSegments, skipping: preferences.skipping)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        Task { await load(item, at: time) }
    }

    func close() {
        saveProgress()
        player.replaceCurrentItem(with: nil)
        item = nil
        problem = nil
        skipped = nil
        caption = nil
    }

    func togglePlaying() {
        if isPlaying { return player.pause() }
        if duration > 0, time > duration - 0.5 { seek(to: 0) }  // it's over, so this means "again"
        player.play()
    }

    func seek(to time: Double) {
        let target = max(0, min(time, max(duration - 0.1, 0)))
        self.time = target
        pendingSeeks += 1
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.arrived() }
        }
    }

    private func arrived() {
        pendingSeeks -= 1
        jumps += 1
    }

    func skip(by seconds: Double) {
        seek(to: time + seconds)
    }

    /// Goes back to the start of the segment that was just skipped, and leaves it alone this time.
    func watchSkipped() {
        guard let skipped else { return }
        plan.keep(skipped)
        self.skipped = nil
        seek(to: skipped.start)
    }

    /// Corrects how the picture is unpacked, and remembers it for next time.
    func setLayout(_ layout: VideoLayout) {
        guard var item, item.layout != layout else { return }
        library.update(item.id) { $0.layout = layout }
        item.layout = layout
        self.item = item
        Task { await load(item, at: time) }
    }

    /// The window's own controls can switch captions too, so the remote asks how they were left.
    func noticeCaptions() async {
        guard let current = player.currentItem, let group = try? await current.asset.loadMediaSelectionGroup(for: .legible) else { return }
        showsCaptions = current.currentMediaSelection.selectedMediaOption(in: group) != nil
    }

    func saveProgress() {
        guard let item else { return }
        lastSaved = time
        library.update(item.id) { $0.recordPlayback(at: time) }
    }

    // MARK: Inside

    private func load(_ item: SavedVideo, at time: Double) async {
        do {
            let asset = try await PlayableAsset.make(from: library.mediaURL(for: item), layout: item.layout)
            let length = try await asset.load(.duration).seconds
            guard self.item?.id == item.id, self.item?.layout == item.layout else { return }  // something else was opened meanwhile
            if length.isFinite, length > 0 { duration = length }
            let playerItem = AVPlayerItem(asset: asset)
            playerItem.externalMetadata = metadata(for: item)
            playerItem.add(captionReader.output)
            problem = nil
            itemObservation = playerItem.observe(\.status) { [weak self] _, _ in
                Task { @MainActor in self?.statusChanged() }
            }
            player.replaceCurrentItem(with: playerItem)
            await player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            await selectCaptions()
            player.play()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func statusChanged() {
        guard let current = player.currentItem, current.status == .failed else { return }
        problem = current.error?.localizedDescription ?? "The file may be damaged."
    }

    private func tick(_ time: Double) {
        guard item != nil, pendingSeeks == 0, time.isFinite else { return }
        self.time = time
        if isPlaying, let segment = plan.segment(at: time) {
            seek(to: segment.end)
            skipped = segment
            hideSkipNotice?.cancel()
            hideSkipNotice = Task {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { skipped = nil }
            }
        }
        if abs(time - lastSaved) >= 10 { saveProgress() }
    }

    private func playingChanged() {
        isPlaying = player.timeControlStatus != .paused
        if !isPlaying { saveProgress() }
    }

    private func selectCaptions() async {
        guard let current = player.currentItem, let group = try? await current.asset.loadMediaSelectionGroup(for: .legible) else {
            hasCaptions = false
            return
        }
        let wanted = AVMediaSelectionGroup.mediaSelectionOptions(from: group.options, filteredAndSortedAccordingToPreferredLanguages: Locale.preferredLanguages)
        let option = wanted.first ?? group.options.first
        hasCaptions = option != nil
        current.select(showsCaptions ? option : nil, in: group)
        if !showsCaptions { caption = nil }
    }

    private func metadata(for item: SavedVideo) -> [AVMetadataItem] {
        func entry(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol) -> AVMetadataItem {
            let entry = AVMutableMetadataItem()
            entry.identifier = identifier
            entry.value = value
            entry.extendedLanguageTag = "und"
            return entry
        }
        var entries = [entry(.commonIdentifierTitle, item.title as NSString)]
        if let channel = item.channel { entries.append(entry(.iTunesMetadataTrackSubTitle, channel as NSString)) }
        if let artwork = try? Data(contentsOf: library.thumbnailURL(for: item)) {
            entries.append(entry(.commonIdentifierArtwork, artwork as NSData))
        }
        return entries
    }
}

/// Listens to the caption track and passes on its text.
@MainActor private final class CaptionReader: NSObject, AVPlayerItemLegibleOutputPushDelegate {
    var onCaption: (String?) -> Void = { _ in }

    /// A player item keeps its outputs, so each one gets its own.
    var output: AVPlayerItemLegibleOutput {
        let output = AVPlayerItemLegibleOutput(mediaSubtypesForNativeRepresentation: [])
        output.setDelegate(self, queue: .main)
        return output
    }

    nonisolated func legibleOutput(
        _ output: AVPlayerItemLegibleOutput, didOutputAttributedStrings strings: [NSAttributedString],
        nativeSampleBuffers nativeSamples: [Any], forItemTime itemTime: CMTime
    ) {
        let text = strings.map(\.string).joined(separator: "\n")
        MainActor.assumeIsolated { onCaption(text.isEmpty ? nil : text) }
    }
}
