import Foundation

/// Triangles in the form RealityKit's MeshDescriptor wants them.
public struct MeshData: Equatable, Sendable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    public var textureCoordinates: [SIMD2<Float>] = []
    public var triangles: [UInt32] = []
}

public enum ScreenGeometry {
    /// A screen centred on the origin and facing +Z, with rounded corners. Given a radius, it bends
    /// around a vertical axis with its sides coming towards the viewer, keeping its width along the curve.
    public static func screen(width: Float, height: Float, radius: Float? = nil, cornerRadius: Float = 0) -> MeshData {
        let corner = min(cornerRadius, width / 2, height / 2)
        var mesh = MeshData()
        // Each column is one vertical strip of picture, so only its top and bottom need vertices.
        for x in columns(width: width, corner: corner) {
            let intoCorner = max(0, abs(x) - (width / 2 - corner))
            let trimmed = corner - max(0, corner * corner - intoCorner * intoCorner).squareRoot()
            let top = height / 2 - trimmed

            var position = SIMD3<Float>(x, 0, 0)
            var normal = SIMD3<Float>(0, 0, 1)
            if let radius {
                let angle = x / radius
                position = [radius * sin(angle), 0, radius * (1 - cos(angle))]
                normal = [-sin(angle), 0, cos(angle)]
            }
            for y in [-top, top] {
                mesh.positions.append([position.x, y, position.z])
                mesh.normals.append(normal)
                mesh.textureCoordinates.append([x / width + 0.5, y / height + 0.5])
            }
        }
        for left in stride(from: UInt32(0), to: UInt32(mesh.positions.count) - 2, by: 2) {
            mesh.triangles += [left, left + 2, left + 1, left + 1, left + 2, left + 3]
        }
        return mesh
    }

    /// Where to place the columns: evenly across the middle, and closer together around the corners.
    private static func columns(width: Float, corner: Float) -> [Float] {
        let straight = width / 2 - corner
        let middle = (0...64).map { straight * (Float($0) / 32 - 1) }
        guard corner > 0 else { return middle }
        let rounded = (1...12).map { straight + corner * sin(Float($0) / 12 * .pi / 2) }
        return rounded.reversed().map { -$0 } + middle + rounded
    }

    /// The same bend made of flat strips, for what can't be round. Each is given by its middle, how far it's turned
    /// around the vertical axis (counterclockwise, seen from above), and its width.
    public static func strips(width: Float, radius: Float) -> [(middle: SIMD3<Float>, turn: Float, width: Float)] {
        let count = 16
        let step = width / radius / Float(count)
        return (0..<count).map { index in
            let angle = (Float(index) + 0.5 - Float(count) / 2) * step
            return ([radius * sin(angle), 0, radius * (1 - cos(angle))], -angle, 2 * radius * tan(step / 2))
        }
    }

    /// Which way someone faces, in radians counterclockwise from straight ahead (-Z), given where their
    /// headset looks and which way its top points.
    public static func heading(looking forward: SIMD3<Float>, up: SIMD3<Float>) -> Float {
        // Someone lying on their back looks at the ceiling, which says nothing about where their feet are.
        // The top of their head does: it points the other way.
        let facing = abs(forward.y) < 0.75 ? forward : (forward.y > 0 ? -up : up)
        return atan2(-facing.x, -facing.z)
    }

    /// Where a screen goes so that it squarely faces someone whose eyes are at `eyes`.
    ///
    /// - Parameters:
    ///   - heading: Which way they face, in radians, counterclockwise from straight ahead (-Z).
    ///   - elevation: How far above eye level to look, in degrees.
    /// - Returns: The screen's centre, and its rotation as a quaternion (x, y, z, w).
    public static func placement(
        eyes: SIMD3<Float>, heading: Float, distance: Float, elevation: Float
    ) -> (position: SIMD3<Float>, rotation: SIMD4<Float>) {
        let pitch = elevation * .pi / 180
        let direction = SIMD3<Float>(-sin(heading) * cos(pitch), sin(pitch), -cos(heading) * cos(pitch))
        let (sh, ch) = (sin(heading / 2), cos(heading / 2))
        let (sp, cp) = (sin(pitch / 2), cos(pitch / 2))
        return (eyes + direction * distance, [ch * sp, sh * cp, -sh * sp, ch * cp])
    }

    /// Stars scattered over the inside of a sphere, as small squares facing its centre.
    ///
    /// Real geometry stays sharp however close you look, which a sky picture wouldn't.
    public static func stars(count: Int, radius: Float, sizes: ClosedRange<Float>, seed: UInt64) -> MeshData {
        var random = SeededRandom(state: seed)
        var mesh = MeshData()
        for index in 0..<UInt32(count) {
            let height = Float.random(in: -1...1, using: &random)
            let angle = Float.random(in: 0..<(2 * .pi), using: &random)
            let ring = max(0, 1 - height * height).squareRoot()
            let outward = SIMD3<Float>(ring * cos(angle), height, ring * sin(angle))
            // Any vector not parallel to `outward` gives two directions along the sphere's surface.
            let reference: SIMD3<Float> = abs(outward.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]
            let right = normalized(cross(reference, outward))
            let up = cross(outward, right)
            // Squaring favours faint stars over bright ones, as in a real sky.
            let unit = Float.random(in: 0...1, using: &random)
            let size = sizes.lowerBound + (sizes.upperBound - sizes.lowerBound) * unit * unit
            for (x, y) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                mesh.positions.append(outward * radius + (right * x + up * y) * size / 2)
                mesh.normals.append(-outward)
                mesh.textureCoordinates.append([(x + 1) / 2, (y + 1) / 2])
            }
            let first = index * 4
            mesh.triangles += [first, first + 2, first + 1, first + 1, first + 2, first + 3]
        }
        return mesh
    }

    static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        [a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x]
    }

    static func normalized(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        vector / (vector * vector).sum().squareRoot()
    }
}

/// SplitMix64. The same seed always gives the same sky.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
