import AVFoundation
import MediaAccessibility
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
    /// The video's captions, if it has any.
    private var captions: Captions?
    /// The caption on screen, for the curved theater screen, which can't draw its own.
    private(set) var caption: String?
    /// How many quarter turns clockwise put the frames upright. Phones store some videos on their side or upside down.
    private(set) var turns = 0
    /// Whether it's a spatial video, whose second picture only the system can get at.
    private var isSpatial = false

    /// Counts how often playback has moved to another place, for whoever keeps their own clock.
    private(set) var jumps = 0

    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    var speed: Float = 1 {
        didSet {
            player.defaultRate = speed
            if isPlaying { player.rate = speed }
        }
    }
    var hasCaptions: Bool { captions != nil }
    /// Changes the headset's own setting, like the system's player, and so carries over to other videos and other apps.
    var showsCaptions: Bool {
        get { areCaptionsOn }
        set {
            let setting: MACaptionAppearanceDisplayType = newValue ? .alwaysOn : .forcedOnly
            MACaptionAppearanceSetDisplayType(.user, setting)
            selectCaptions(by: setting)
        }
    }
    /// Whether there are any at the moment. With the headset's setting on "Auto" they come and go by themselves.
    private var areCaptionsOn = false

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private var plan = SkipPlan()
    @ObservationIgnored private var lastSaved = 0.0
    /// Jumps the player hasn't finished making. Until it has, it still reports the time it's leaving.
    @ObservationIgnored private var pendingJumps: Set<UUID> = []
    @ObservationIgnored private var isLoading = false
    /// Not if it was paused before its format was corrected, or if nobody's there any more to see it.
    @ObservationIgnored private var playsOnceLoaded = true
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
        NotificationCenter.default.addObserver(forName: AVPlayerItem.mediaSelectionDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.noticeCaptions() }
        }
        captionReader.onCaption = { [weak self] in self?.captionChanged(to: $0) }
    }

    private struct Captions {
        var group: AVMediaSelectionGroup
        /// The language that suits the viewer best.
        var option: AVMediaSelectionOption
    }

    var layout: VideoLayout { item?.layout ?? VideoLayout() }

    /// Width over height of the picture each eye sees.
    var aspectRatio: Double {
        layout.aspectRatio(frameWidth: item?.width ?? 0, frameHeight: item?.height ?? 0)
    }

    /// The glow needs the video decoded a second time. A single 8K one is already about all the headset's decoder can do.
    var canGlow: Bool {
        max(item?.width ?? 0, item?.height ?? 0) <= 4096
    }

    /// Only the system can show 3D, and its screen is always flat. Bending an upright picture gains nothing.
    var canCurve: Bool {
        layout == VideoLayout() && !isSpatial && aspectRatio > 1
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
        (turns, isSpatial) = (0, false)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        (isLoading, playsOnceLoaded) = (true, true)
        Task { await load(item, at: time) }
    }

    func close() {
        saveProgress()
        player.replaceCurrentItem(with: nil)
        pendingJumps = []
        isLoading = false
        item = nil
        captions = nil
        problem = nil
        skipped = nil
        caption = nil
    }

    func togglePlaying() {
        if isPlaying { return pause() }
        if duration > 0, time > duration - 0.5 { seek(to: 0) }  // it's over, so this means "again"
        playsOnceLoaded = true
        player.play()
    }

    /// Stops the video, or keeps it from starting if it's still loading.
    func pause() {
        playsOnceLoaded = false
        player.pause()
    }

    func seek(to time: Double) {
        let target = max(0, min(time, max(duration - 0.1, 0)))
        self.time = target
        let jump = UUID()
        pendingJumps.insert(jump)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.arrived(jump) }
        }
    }

    private func arrived(_ jump: UUID) {
        guard pendingJumps.remove(jump) != nil else { return }  // it belonged to a video that's gone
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
        if !isLoading { playsOnceLoaded = player.timeControlStatus != .paused }
        isLoading = true
        Task { await load(item, at: time) }
    }

    /// The system's player has a speed menu of its own, so this asks how that was left.
    func noticeSpeed() {
        if player.defaultRate != speed { speed = player.defaultRate }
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
            let captions = await findCaptions(in: asset)
            let picture = try await asset.loadTracks(withMediaType: .video).first?.load(.preferredTransform, .mediaCharacteristics)
            guard isCurrent(item) else { return }
            if length.isFinite, length > 0 { duration = length }
            turns = picture.map { quarterTurns(in: $0.0) } ?? 0
            isSpatial = picture?.1.contains(.containsStereoMultiviewVideo) ?? false
            let playerItem = AVPlayerItem(asset: asset)
            playerItem.externalMetadata = metadata(for: item)
            playerItem.add(captionReader.output)
            problem = nil
            itemObservation = playerItem.observe(\.status) { [weak self] _, _ in
                Task { @MainActor in self?.statusChanged() }
            }
            let jump = UUID()
            pendingJumps = [jump]  // the new item says it's at the start until it's where it should be
            player.replaceCurrentItem(with: playerItem)
            self.captions = captions
            selectCaptions(by: MACaptionAppearanceGetDisplayType(.user))
            await player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            arrived(jump)
            guard player.currentItem === playerItem else { return }
            isLoading = false
            if playsOnceLoaded { player.play() }
        } catch {
            guard isCurrent(item) else { return }
            isLoading = false
            problem = error.localizedDescription
        }
    }

    /// Whether nothing else was opened, and nothing corrected, while this was loading.
    private func isCurrent(_ item: SavedVideo) -> Bool {
        self.item?.id == item.id && self.item?.layout == item.layout
    }

    private func statusChanged() {
        guard let current = player.currentItem, current.status == .failed else { return }
        problem = current.error?.localizedDescription ?? "The file may be damaged."
    }

    private func tick(_ time: Double) {
        guard item != nil, pendingJumps.isEmpty, time.isFinite else { return }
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

    private func findCaptions(in asset: AVAsset) async -> Captions? {
        guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return nil }
        let options = AVMediaSelectionGroup.mediaSelectionOptions(from: group.options, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles])
        // The system's player remembers which ones were picked there.
        let languages = MACaptionAppearanceCopySelectedLanguages(.user).takeRetainedValue() as? [String] ?? []
        let suited = AVMediaSelectionGroup.mediaSelectionOptions(from: options, filteredAndSortedAccordingToPreferredLanguages: languages + Locale.preferredLanguages)
        let usual = options.first { $0 == group.defaultOption } ?? options.first
        return (suited.first ?? usual).map { Captions(group: group, option: $0) }
    }

    private func selectCaptions(by setting: MACaptionAppearanceDisplayType) {
        // "Auto" is up to the system. It shows them to those who need them, such as when the video is in a foreign language.
        if let captions, setting != .automatic {
            player.currentItem?.select(setting == .alwaysOn ? captions.option : nil, in: captions.group)
        }
        noticeCaptions()
    }

    private func noticeCaptions() {
        let selected = captions.flatMap { player.currentItem?.currentMediaSelection.selectedMediaOption(in: $0.group) }
        areCaptionsOn = selected.map { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) } ?? false
        if !areCaptionsOn { caption = nil }
    }

    private func captionChanged(to text: String?) {
        caption = text
        // On "Auto", visionOS can show captions without saying that any are selected.
        if text != nil, MACaptionAppearanceGetDisplayType(.user) == .automatic { areCaptionsOn = true }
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

/// How far a track's transform turns the picture clockwise, in quarters.
nonisolated func quarterTurns(in transform: CGAffineTransform) -> Int {
    (Int((atan2(transform.b, transform.a) / (.pi / 2)).rounded()) + 4) % 4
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
