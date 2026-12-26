import AVFoundation
import ReVisionCore

/// Prepares a file so visionOS shows it the way it was filmed.
nonisolated enum PlayableAsset {
    /// Ordinary videos play as they are. 3D and immersive ones get their layout attached first.
    ///
    /// visionOS plays side-by-side 3D and 180° or 360° video natively, but only when the file says that's
    /// what it is. YouTube's files don't, so this presents the same frames with the missing labels.
    /// The file itself isn't changed.
    static func make(from file: URL, layout: VideoLayout) async throws -> AVAsset {
        let source = AVURLAsset(url: file)
        guard layout != VideoLayout() else { return source }

        let labelled = AVMutableComposition()
        for track in try await source.load(.tracks) where [.video, .audio].contains(track.mediaType) {
            guard let copy = labelled.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: track.trackID) else { continue }
            let (range, descriptions, transform) = try await track.load(.timeRange, .formatDescriptions, .preferredTransform)
            try copy.insertTimeRange(range, of: track, at: range.start)
            guard track.mediaType == .video else { continue }
            copy.preferredTransform = transform
            for description in descriptions {
                copy.replaceFormatDescription(description, with: try label(description, as: layout))
            }
        }
        return labelled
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
