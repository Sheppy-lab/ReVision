// Temporary. Reads the glow's frames the way that left the screen empty, to see whether the tests notice.
import AVFoundation

final class FrameReader {
    private var pictureOutput: (item: AVPlayerItem, output: AVPlayerItemVideoOutput)?

    func nextFrame(of player: AVPlayer) -> CVPixelBuffer? {
        guard let item = player.currentItem else { return nil }
        if pictureOutput?.item !== item {
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 32,
                kCVPixelBufferHeightKey as String: 18,
            ])
            item.add(output)
            pictureOutput = (item, output)
        }
        guard let output = pictureOutput?.output else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    func stop() {}
}
