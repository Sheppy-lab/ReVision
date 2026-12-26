import Testing

@testable import ReVisionCore

struct GlowFieldTests {
    /// A frame that's red on the left half and blue on the right.
    private func render(_ field: inout GlowField, turns: Int = 0, elapsed: Double) -> [UInt8] {
        let (width, height) = (32, 18)
        var frame = [UInt8]()
        for _ in 0..<height {
            for x in 0..<width { frame += x < width / 2 ? [0, 0, 200, 255] : [200, 0, 0, 255] }
            frame += [9, 9, 9, 9]  // padding at the end of each row, which must be ignored
        }
        return frame.withUnsafeBytes {
            field.update(frame: $0, width: width, height: height, bytesPerRow: width * 4 + 4, turns: turns, elapsed: elapsed)
        }
    }

    private func pixel(_ image: [UInt8], _ x: Int, _ y: Int) -> [UInt8] {
        Array(image[(y * GlowField.columns + x) * 4..<(y * GlowField.columns + x) * 4 + 4])
    }

    @Test func eachSideGlowsInItsOwnColour() {
        var field = GlowField()
        let image = render(&field, elapsed: 10)
        #expect(image.count == GlowField.columns * GlowField.rows * 4)
        let left = pixel(image, 8, GlowField.rows / 2)
        let right = pixel(image, GlowField.columns - 9, GlowField.rows / 2)
        #expect(left[0] > 60 && left[2] == 0, "left is red: \(left)")
        #expect(right[2] > 60 && right[0] == 0, "right is blue: \(right)")
    }

    @Test(arguments: [0, 1, 2, 3]) func followsVideosThatAreStoredTurned(turns: Int) {
        var field = GlowField()
        let image = render(&field, turns: turns, elapsed: 10)
        let (middle, center) = (GlowField.columns / 2, GlowField.rows / 2)
        // Where the frame's red left side ends up: turning it clockwise takes it to the top, then the right, then the bottom.
        let sides = [pixel(image, 8, center), pixel(image, middle, 6), pixel(image, GlowField.columns - 9, center), pixel(image, middle, GlowField.rows - 7)]
        let (red, blue) = (sides[turns], sides[(turns + 2) % 4])
        #expect(red[0] > 30 && red[2] == 0, "\(red)")
        #expect(blue[2] > 30 && blue[0] == 0, "\(blue)")
    }

    @Test func fadesOutTowardsItsEdges() {
        var field = GlowField()
        let image = render(&field, elapsed: 10)
        #expect(pixel(image, 0, 0) == [0, 0, 0, 0])
        let row = GlowField.rows / 2
        let alphas = (0..<GlowField.columns / 2).map { pixel(image, $0, row)[3] }
        #expect(alphas == alphas.sorted())
        #expect(alphas.last == 255)
        // Premultiplied colour can never exceed its alpha.
        for index in stride(from: 0, to: image.count, by: 4) {
            #expect(image[index..<index + 3].allSatisfy { $0 <= image[index + 3] })
        }
    }

    @Test func followsCutsGradually() {
        var field = GlowField()
        let first = pixel(render(&field, elapsed: 0.05), 8, 20)[0]
        let second = pixel(render(&field, elapsed: 0.05), 8, 20)[0]
        let settled = pixel(render(&field, elapsed: 10), 8, 20)[0]
        #expect(first > 0 && first < second && second < settled)
    }
}
