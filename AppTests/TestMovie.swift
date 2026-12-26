import AVFoundation

/// Movies made on the spot, so the tests need no media files.
nonisolated enum TestMovie {
    /// Every frame is red in its upper half and blue in its lower half, or the other way around once they've swapped.
    /// With a picture for each eye, the left one is red and the right one blue. In HDR they're as bright as here, and
    /// have a lot of room above them.
    @concurrent
    static func make(
        width: Int, height: Int, seconds: Int = 1, turned: Bool = false, sideBySide: Bool = false, isHDR: Bool = false, swapsAfter: Int = .max
    ) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        if turned { input.transform = CGAffineTransform(rotationAngle: .pi / 2) }  // how phones store upright videos
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let frame = try picture(width: width, height: height, isHDR: isHDR) { x, y in sideBySide ? x < width / 2 : y < height / 2 }
        let swapped = try picture(width: width, height: height, isHDR: isHDR) { x, y in sideBySide ? x >= width / 2 : y >= height / 2 }
        for index in 0..<(seconds * 30) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(index / 30 < swapsAfter ? frame : swapped, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return url
    }

    private static func picture(width: Int, height: Int, isHDR: Bool, isRed: (Int, Int) -> Bool) throws -> CVPixelBuffer {
        var frame: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &frame)
        guard let frame else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(frame, [])
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let rowLength = CVPixelBufferGetBytesPerRow(frame)
        let bytes = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        // What HDR calls 148 out of 255 is as bright as white is otherwise.
        let full: UInt8 = isHDR ? 148 : 255
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes + y * rowLength + x * 4
                (pixel[0], pixel[1], pixel[2], pixel[3]) = isRed(x, y) ? (0, 0, full, 255) : (full, 0, 0, 255)
            }
        }
        if isHDR {
            for (key, value) in [
                (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020),
                (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ),
                (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020),
            ] { CVBufferSetAttachment(frame, key, value, .shouldPropagate) }
        }
        return frame
    }
}

/// Waits for something to become true. It only gives up after a long while, because simulators on borrowed Macs can be very
/// slow.
func eventually(within limit: Duration = .seconds(150), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return true
}
