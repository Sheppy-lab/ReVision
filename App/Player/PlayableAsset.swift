import AVFoundation
import ReVisionCore

/// Prepares a file so visionOS shows it the way it was filmed.
nonisolated enum PlayableAsset {
    /// Ordinary videos play as they are, and so do those that already say what they are. Other 3D and immersive
    /// ones get their layout attached first.
    ///
    /// visionOS plays side-by-side 3D and 180° or 360° video natively, but only when the file says that's
    /// what it is. YouTube's files don't, so this presents the same frames with the missing labels.
    /// The file itself isn't changed.
    static func make(from file: URL, layout: VideoLayout) async throws -> AVAsset {
        let source = AVURLAsset(url: file)
        guard try await layout != ownLayout(of: source) else { return source }

        let labelled = AVMutableComposition()
        for track in try await source.load(.tracks) where [.video, .audio, .subtitle, .text].contains(track.mediaType) {
            guard let copy = labelled.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: track.trackID) else { continue }
            let (range, descriptions, transform) = try await track.load(.timeRange, .formatDescriptions, .preferredTransform)
            let (isEnabled, language, languageTag) = try await track.load(.isEnabled, .languageCode, .extendedLanguageTag)
            try copy.insertTimeRange(range, of: track, at: range.start)
            copy.isEnabled = isEnabled  // or a film with sound in several languages would play them all at once
            copy.languageCode = language
            copy.extendedLanguageTag = languageTag
            guard track.mediaType == .video else { continue }
            copy.preferredTransform = transform
            for description in descriptions {
                copy.replaceFormatDescription(description, with: try label(description, as: layout))
            }
        }
        return labelled
    }

    /// What a video says about itself. Those from 180° and 360° cameras do; YouTube's don't. A spatial video from
    /// an iPhone counts as an ordinary one here, because the system unpacks it without any help.
    static func ownLayout(of asset: AVAsset) async throws -> VideoLayout {
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
            let description = try await track.load(.formatDescriptions).first,
            let labels = CMFormatDescriptionGetExtensions(description) as? [CFString: Any]
        else { return VideoLayout() }
        func says(_ label: CFString, _ value: CFString) -> Bool { labels[label] as? String == value as String }

        var layout = VideoLayout()
        if says(kCMFormatDescriptionExtension_ViewPackingKind, kCMFormatDescriptionViewPackingKind_SideBySide) {
            layout.eyes = .sideBySide
        } else if says(kCMFormatDescriptionExtension_ViewPackingKind, kCMFormatDescriptionViewPackingKind_OverUnder) {
            layout.eyes = .topBottom
        }
        if says(kCMFormatDescriptionExtension_ProjectionKind, kCMFormatDescriptionProjectionKind_Equirectangular) {
            layout.shape = .sphere360
        } else if labels[kCMFormatDescriptionExtension_ProjectionKind] != nil,
            !says(kCMFormatDescriptionExtension_ProjectionKind, kCMFormatDescriptionProjectionKind_Rectilinear)
        {
            layout.shape = .dome180  // the others all cover about half of what's around you
        }
        return layout
    }

    private static func label(_ description: CMFormatDescription, as layout: VideoLayout) throws -> CMFormatDescription {
        let size = CMVideoFormatDescriptionGetDimensions(description)
        var extensions = CMFormatDescriptionGetExtensions(description) as? [CFString: Any] ?? [:]

        switch layout.shape {
        case .screen: extensions[kCMFormatDescriptionExtension_ProjectionKind] = kCMFormatDescriptionProjectionKind_Rectilinear
        case .dome180: extensions[kCMFormatDescriptionExtension_ProjectionKind] = kCMFormatDescriptionProjectionKind_HalfEquirectangular
        case .sphere360: extensions[kCMFormatDescriptionExtension_ProjectionKind] = kCMFormatDescriptionProjectionKind_Equirectangular
        }
        if layout.eyes != .mono {
            extensions[kCMFormatDescriptionExtension_ViewPackingKind] =
                layout.eyes == .sideBySide ? kCMFormatDescriptionViewPackingKind_SideBySide : kCMFormatDescriptionViewPackingKind_OverUnder
            extensions[kCMFormatDescriptionExtension_HasLeftStereoEyeView] = true
            extensions[kCMFormatDescriptionExtension_HasRightStereoEyeView] = true
        } else if extensions.removeValue(forKey: kCMFormatDescriptionExtension_ViewPackingKind) != nil {
            extensions[kCMFormatDescriptionExtension_HasLeftStereoEyeView] = nil
            extensions[kCMFormatDescriptionExtension_HasRightStereoEyeView] = nil
        }
        if let pixel = layout.pixelAspectRatio(frameWidth: Int(size.width), frameHeight: Int(size.height)) {
            extensions[kCMFormatDescriptionExtension_PixelAspectRatio] = [
                kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing: pixel.horizontal,
                kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing: pixel.vertical,
            ]
        }

        var labelled: CMFormatDescription?
        let status = CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: CMFormatDescriptionGetMediaSubType(description), width: size.width, height: size.height,
            extensions: extensions as CFDictionary, formatDescriptionOut: &labelled)
        guard status == noErr, let labelled else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return labelled
    }
}
