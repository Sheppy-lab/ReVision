import AVFoundation

/// Hands out tiny copies of the frames on screen, for the glow.
///
/// They come from a second, silent player that keeps up with the first. Reading them from the first one looks simpler,
/// but then the screen it plays on stays empty.
final class FrameReader {
    private let player = AVPlayer()
    private var output: AVPlayerItemVideoOutput?
    private var lastCorrection = 0.0

    init() {
        player.isMuted = true
        player.appliesMediaSelectionCriteriaAutomatically = false
    }

    /// The frame that's on screen now, or nil if that's still the one it gave last time.
    func nextFrame(of original: AVPlayer) -> CVPixelBuffer? {
        guard let item = original.currentItem else {
            stop()
            return nil
        }
        if player.currentItem?.asset !== item.asset { open(item.asset) }
        keepUp(with: original)

        guard let output else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    /// Nobody's looking at the glow, so there's no need to spend any power on it.
    func stop() {
        guard player.currentItem != nil else { return }
        player.replaceCurrentItem(with: nil)
        output = nil
    }

    private func open(_ asset: AVAsset) {
        // Asking for frames this small lets the video hardware do the averaging, and without asking for ordinary colours,
        // HDR would come out pale.
        let output = AVPlayerItemVideoOutput(outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 32,
            kCVPixelBufferHeightKey as String: 18,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        let item = AVPlayerItem(asset: asset)
        item.add(output)
        self.output = output
        lastCorrection = 0
        player.replaceCurrentItem(with: item)
    }

    private func keepUp(with original: AVPlayer) {
        if player.rate != original.rate { player.rate = original.rate }
        let (now, time) = (CACurrentMediaTime(), original.currentTime())
        // Nobody can tell when a glow is a little off. Not correcting it too often gives a slow start time to catch up.
        guard now - lastCorrection > 1, abs((player.currentTime() - time).seconds) > 0.25 else { return }
        lastCorrection = now
        let slack = CMTime(value: 1, timescale: 10)
        player.seek(to: time, toleranceBefore: slack, toleranceAfter: slack)
    }
}
