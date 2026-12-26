import Foundation

extension VideoLayout {
    /// 3D films often squeeze both eyes into an ordinary 16:9 frame. This is how much wider than tall
    /// each pixel must be drawn to undo that, or nil if the picture isn't squeezed.
    public func pixelAspectRatio(frameWidth: Int, frameHeight: Int) -> (horizontal: Int, vertical: Int)? {
        guard shape == .screen, frameHeight > 0 else { return nil }
        let frameShape = Double(frameWidth) / Double(frameHeight)
        switch eyes {
        case .mono: return nil
        case .sideBySide: return frameShape < 2.7 ? (2, 1) : nil
        case .topBottom: return frameShape > 1.3 ? (1, 2) : nil
        }
    }

    /// The width-to-height ratio of what one eye sees.
    public func aspectRatio(frameWidth: Int, frameHeight: Int) -> Double {
        guard frameWidth > 0, frameHeight > 0 else { return 16 / 9 }
        var ratio = Double(frameWidth) / Double(frameHeight)
        switch eyes {
        case .mono: break
        case .sideBySide: ratio /= 2
        case .topBottom: ratio *= 2
        }
        if let pixel = pixelAspectRatio(frameWidth: frameWidth, frameHeight: frameHeight) {
            ratio *= Double(pixel.horizontal) / Double(pixel.vertical)
        }
        return ratio
    }
}
