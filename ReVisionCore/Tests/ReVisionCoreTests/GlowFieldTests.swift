import Testing

@testable import ReVisionCore

struct GlowFieldTests {
    private static let red: [UInt8] = [0, 0, 200, 255], green: [UInt8] = [0, 200, 0, 255], blue: [UInt8] = [200, 0, 0, 255]
    private static let black: [UInt8] = [0, 0, 0, 255]

    /// The glow of a frame with a colour in each quarter, clockwise from the top left. Without any, its left half is red
    /// and its right half blue.
    private func render(
        _ field: inout GlowField, quarters: [[UInt8]] = [red, blue, blue, red], turns: Int = 0, elapsed: Double
    ) -> [UInt8] {
        let (width, height) = (32, 18)
        var frame = [UInt8]()
        for y in 0..<height {
            for x in 0..<width { frame += quarters[y < height / 2 ? (x < width / 2 ? 0 : 1) : (x < width / 2 ? 3 : 2)] }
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

    /// Each quarter turn clockwise takes a quarter of the frame to where the next one was.
    @Test(arguments: [0, 1, 2, 3]) func followsVideosThatAreStoredTurned(turns: Int) {
        var field = GlowField()
        let image = render(&field, quarters: [Self.red, Self.green, Self.blue, Self.black], turns: turns, elapsed: 10)
        let (right, bottom) = (GlowField.columns - 13, GlowField.rows - 9)
        let corners = [pixel(image, 12, 8), pixel(image, right, 8), pixel(image, right, bottom), pixel(image, 12, bottom)]
        for (quarter, expected) in [[1, 0, 0], [0, 1, 0], [0, 0, 1], [0, 0, 0]].enumerated() {
            let corner = corners[(quarter + turns) % 4]
            #expect(corner[0..<3].map { $0 > 30 ? 1 : 0 } == expected, "\(corner)")
            #expect(corner[3] > 30)
        }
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
