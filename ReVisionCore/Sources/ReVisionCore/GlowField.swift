import Foundation

/// The light a bright screen throws on the wall behind it, computed from a tiny copy of each frame.
///
/// The result is a small picture that's larger than the screen. Close to the screen it takes on the
/// colours of the nearest part of the frame, and it fades to nothing at its edges.
public struct GlowField: Sendable {
    public static let columns = 64
    public static let rows = 40
    /// The glow's size compared with the screen's.
    public static let reach = SIMD2<Float>(1.7, 2.1)

    private var colors = [SIMD3<Float>](repeating: .zero, count: columns * rows)
    private let opacity: [Float]

    public init() {
        opacity = (0..<Self.columns * Self.rows).map { index in
            let place = Self.place(index)
            // 0 at the screen's edge, 1 at the glow's.
            let beyond = SIMD2(max(0, abs(place.x) - 0.5), max(0, abs(place.y) - 0.5)) / (Self.reach / 2 - 0.5)
            let fade = max(0, 1 - (beyond * beyond).sum().squareRoot())
            return fade * fade
        }
    }

    /// Blends a frame into the glow and returns it as premultiplied RGBA, top row first.
    ///
    /// - Parameters:
    ///   - frame: BGRA pixels, top row first.
    ///   - turns: How many quarter turns clockwise it takes to put the frame upright.
    ///   - elapsed: Seconds since the last frame. Colours take about a quarter of a second to
    ///     follow the picture, so cuts don't flash.
    public mutating func update(
        frame: UnsafeRawBufferPointer, width: Int, height: Int, bytesPerRow: Int, turns: Int = 0, elapsed: Double
    ) -> [UInt8] {
        let (across, down) = turns.isMultiple(of: 2) ? (width, height) : (height, width)
        // sums[y][x] holds the total of every pixel above and to the left, which makes averaging any
        // rectangle four lookups instead of a loop.
        let stride = across + 1
        var sums = [SIMD3<Float>](repeating: .zero, count: stride * (down + 1))
        for y in 0..<down {
            var row = SIMD3<Float>.zero
            for x in 0..<across {
                let (column, line) =
                    switch turns {
                    case 1: (y, height - 1 - x)
                    case 2: (width - 1 - x, height - 1 - y)
                    case 3: (width - 1 - y, x)
                    default: (x, y)
                    }
                let pixel = line * bytesPerRow + column * 4
                row += SIMD3(Float(frame[pixel + 2]), Float(frame[pixel + 1]), Float(frame[pixel]))
                sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + row
            }
        }

        let follow = Float(1 - exp(-elapsed / 0.25))
        var pixels = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        for index in 0..<Self.columns * Self.rows {
            let place = Self.place(index)
            let (left, right) = Self.span(around: place.x, count: across)
            let (top, bottom) = Self.span(around: place.y, count: down)
            let total =
                sums[bottom * stride + right] - sums[top * stride + right]
                - sums[bottom * stride + left] + sums[top * stride + left]
            let average = total / Float((right - left) * (bottom - top))
            colors[index] += (average - colors[index]) * follow

            let color = colors[index] * opacity[index]
            pixels[index * 4] = UInt8(max(0, min(255, color.x)))
            pixels[index * 4 + 1] = UInt8(max(0, min(255, color.y)))
            pixels[index * 4 + 2] = UInt8(max(0, min(255, color.z)))
            pixels[index * 4 + 3] = UInt8(opacity[index] * 255)
        }
        return pixels
    }

    /// Where a glow pixel sits, measured in screens from the middle: the screen itself is ±0.5.
    private static func place(_ index: Int) -> SIMD2<Float> {
        let x = (Float(index % columns) + 0.5) / Float(columns) - 0.5
        let y = (Float(index / columns) + 0.5) / Float(rows) - 0.5
        return SIMD2(x, y) * reach
    }

    /// The stretch of frame pixels, about a quarter of its length, nearest to a place.
    private static func span(around place: Float, count: Int) -> (Int, Int) {
        let middle = (max(-0.5, min(0.5, place)) + 0.5) * Float(count)
        let reach = max(1, Float(count) * 0.125)
        let lower = max(0, min(count - 1, Int(middle - reach)))
        let upper = max(lower + 1, min(count, Int((middle + reach).rounded(.up))))
        return (lower, upper)
    }
}
