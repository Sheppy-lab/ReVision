import CoreTransferable
import ReVisionCore
import SwiftUI

/// The saved videos, below whatever is still on its way.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var isImporting = false
    @State private var isAdding = false
    @State private var search = ""
    @State private var problem: Problem?

    private struct Problem {
        var title: String
        var message: String
    }

    var body: some View {
        let (library, downloads) = (model.library, model.downloads.downloads)
        let found = library.items.filter { $0.matches(search) }
        NavigationStack {
            Group {
                if library.items.isEmpty && downloads.isEmpty {
                    EmptyLibrary()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 32) {
                            if !downloads.isEmpty, search.isEmpty {
                                VStack(spacing: 12) {
                                    ForEach(downloads) { DownloadRow(download: $0) }
                                }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 28)], alignment: .leading, spacing: 32) {
                                ForEach(found) { VideoCard(item: $0) }
                            }
                            if found.isEmpty, !search.isEmpty {
                                ContentUnavailableView.search(text: search)
                            } else if !library.items.isEmpty, search.isEmpty {
                                Text("^[\(library.items.count) video](inflect: true) · \(library.byteCount.formatted(.byteCount(style: .file)))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(32)
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(text: $search, prompt: "Titles and channels")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    PasteButton(payloadType: SharedLink.self) { links in save(links) }
                    if isAdding {
                        ProgressView().accessibilityLabel("Adding from Files")
                    } else {
                        Button("Add from Files", systemImage: "folder") { isImporting = true }
                    }
                    SurroundingsMenu()
                }
            }
        }
        .dropDestination(for: SharedLink.self) { links, _ in save(links) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.movie], allowsMultipleSelection: true, onCompletion: importVideos)
        .alert(problem?.title ?? "", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
        } message: {
            Text(problem?.message ?? "")
        }
    }

    @discardableResult
    private func save(_ shared: [SharedLink]) -> Bool {
        let links = shared.compactMap { YouTubeLink(text: $0.text) }
        let new = links.filter { !model.downloads.isSaved($0) }
        for link in new { model.downloads.save(link) }
        if links.isEmpty {
            problem = Problem(title: "No YouTube video there", message: "Copy a video's link first. In the YouTube app, that's Share, then Copy link.")
        } else if new.isEmpty {
            problem = Problem(title: "Already in your library", message: "To get it in another quality, delete the one you have first.")
        }
        return !new.isEmpty
    }

    private func importVideos(_ result: Result<[URL], any Error>) {
        Task {
            isAdding = true
            defer { isAdding = false }
            var failures: [String] = []
            do {
                for file in try result.get() {
                    do {
                        try await model.library.importVideo(from: file)
                    } catch {
                        failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            } catch {
                failures.append(error.localizedDescription)
            }
            guard !failures.isEmpty else { return }
            let title = failures.count == 1 ? "Couldn't add a video" : "Couldn't add \(failures.count) videos"
            problem = Problem(title: title, message: failures.joined(separator: "\n"))
        }
    }
}

/// Something pasted or dropped. Apps share links as addresses or as plain text, so this takes either.
struct SharedLink: Transferable {
    var text: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (address: URL) in SharedLink(text: address.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in SharedLink(text: text) })
    }
}

private struct EmptyLibrary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Nothing saved yet", systemImage: "square.stack")
        } description: {
            if model.mac.paired == nil {
                Text("First, pair your Mac in Settings. It does the downloading.")
            } else {
                Text("Open a video in the YouTube tab and choose Save, or copy a link in the YouTube app and paste it here.")
            }
        }
    }
}

private struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let download: PendingDownload

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(download.video?.title ?? "YouTube video \(download.link.videoID)")
                    .font(.headline)
                    .lineLimit(1)
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if let progress = download.progress {
                    ProgressView(value: progress)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if download.isFailed {
                Button("Try again", systemImage: "arrow.clockwise") { model.downloads.retry(download.id) }
            }
            Button("Cancel", systemImage: "xmark") { model.downloads.cancel(download.id) }
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.circle)
        .padding(20)
        .background(.thinMaterial, in: .rect(cornerRadius: 24))
    }

    private var status: String {
        if case .failed(let message) = download.stage { return message }
        guard let mac = model.mac.paired else { return "Waiting for you to pair a Mac in Settings" }
        guard model.mac.isReachable || download.stage == .copying else {
            return "Waiting for \(mac.name). Is ReVision Companion running there?"
        }
        let speed = download.speed.map { " · \(Int64($0).formatted(.byteCount(style: .file)))/s" } ?? ""
        return switch download.stage {
        case .waiting, .onMac(.preparing): "Looking up the video"
        case .onMac(.queued): "Waiting its turn"
        case .onMac(.converting): "Converting for Vision Pro"
        case .copying: "Copying to your Vision Pro"
        case .onMac, .failed: "Downloading to \(mac.name)" + speed
        }
    }
}

private struct VideoCard: View {
    @Environment(AppModel.self) private var model
    @State private var isDeleting = false
    let item: SavedVideo

    var body: some View {
        Button {
            model.play(item)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                picture
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(2)
                    if let channel = item.channel {
                        Text(channel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 6)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenName)
        .accessibilityValue(item.watchedFraction.map { "\($0.formatted(.percent.precision(.fractionLength(0)))) watched" } ?? "")
        .contextMenu {
            Button("Watch in the theater", systemImage: "theatermasks") { model.play(item, inTheater: true) }
            Button("Play from the start", systemImage: "arrow.counterclockwise") { model.play(item, fromStart: true) }
            Button("Delete…", systemImage: "trash", role: .destructive) { isDeleting = true }
        }
        .confirmationDialog("Delete “\(item.title)”?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { model.library.delete(item) }
        } message: {
            Text("This frees up \(item.byteCount.formatted(.byteCount(style: .file))). You'd need your Mac to save it again.")
        }
    }

    private var picture: some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: model.library.thumbnailURL(for: item)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(.tertiary)
                }
                .id(model.library.thumbnailVersion)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 6) {
                    ForEach(features + [item.duration.map(clock)].compactMap(\.self), id: \.self) { badge in
                        Text(badge)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.7), in: .capsule)
                    }
                }
                .padding(12)
            }
            .overlay(alignment: .bottom) {
                if let watched = item.watchedFraction {
                    ProgressView(value: watched).tint(.white)
                }
            }
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.hoverEffect, .rect(cornerRadius: 20))
            .hoverEffect()
    }

    private var sharpness: String? {
        switch min(item.width ?? 0, item.height ?? 0) {
        case 4000...: "8K"
        case 2000...: "4K"
        default: nil
        }
    }

    /// What sets it apart from an ordinary video.
    private var features: [String] {
        let shape: String? =
            switch item.layout.shape {
            case .screen: nil
            case .dome180: "180°"
            case .sphere360: "360°"
            }
        return [item.layout.eyes == .mono ? nil : "3D", shape, sharpness].compactMap(\.self)
    }

    /// What VoiceOver calls it. Left to itself, visionOS 26 leaves out the badges, and visionOS 27 starts with them.
    private var spokenName: String {
        let length = item.duration.map {
            Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
        return ([item.title, item.channel, length].compactMap(\.self) + features).joined(separator: ", ")
    }
}
