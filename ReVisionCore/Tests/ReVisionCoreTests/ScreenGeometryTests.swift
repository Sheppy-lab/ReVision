import Foundation
import Testing

@testable import ReVisionCore

struct ScreenGeometryTests {
    /// Every triangle has to face the way its normals say, or RealityKit won't draw it.
    private func expectConsistentWinding(_ mesh: MeshData, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(mesh.triangles.count.isMultiple(of: 3) && !mesh.triangles.isEmpty, sourceLocation: sourceLocation)
        for start in stride(from: 0, to: mesh.triangles.count, by: 3) {
            let corners = mesh.triangles[start..<start + 3].map { mesh.positions[Int($0)] }
            let face = ScreenGeometry.cross(corners[1] - corners[0], corners[2] - corners[0])
            let normal = mesh.normals[Int(mesh.triangles[start])]
            #expect((face * normal).sum() >= 0, "triangle \(start / 3) faces away", sourceLocation: sourceLocation)
        }
    }

    @Test func flatScreenFillsItsSize() {
        let mesh = ScreenGeometry.screen(width: 4, height: 2.25, cornerRadius: 0.1)
        expectConsistentWinding(mesh)
        #expect(mesh.positions.map(\.x).min() == -2 && mesh.positions.map(\.x).max() == 2)
        #expect(mesh.positions.map(\.y).min() == -1.125 && mesh.positions.map(\.y).max() == 1.125)
        #expect(mesh.positions.allSatisfy { $0.z == 0 })
        #expect(mesh.textureCoordinates.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        // The outermost columns shrink by the corner radius, which is what rounds the corners.
        #expect(abs(mesh.positions[0].y + 1.025) < 1e-4)
        #expect(zip(mesh.positions, mesh.positions.dropFirst(2)).allSatisfy { $0.x <= $1.x })
    }

    @Test func curvedScreenKeepsItsWidthAndDistance() {
        let radius: Float = 5
        let mesh = ScreenGeometry.screen(width: 8, height: 3, radius: radius, cornerRadius: 0.2)
        expectConsistentWinding(mesh)
        // Bent around someone 5 m away, every column is 5 m from them.
        for position in mesh.positions {
            let away = SIMD2(position.x, position.z - radius)
            #expect(abs((away * away).sum().squareRoot() - radius) < 1e-3)
        }
        // Measured along the curve, it's still 8 m wide.
        let row = stride(from: 0, to: mesh.positions.count, by: 2).map { SIMD2(mesh.positions[$0].x, mesh.positions[$0].z) }
        let length = zip(row, row.dropFirst()).reduce(Float(0)) { sum, pair in
            let step = pair.1 - pair.0
            return sum + (step * step).sum().squareRoot()
        }
        #expect(abs(length - 8) < 0.01)
        #expect(mesh.positions.allSatisfy { $0.z >= 0 })  // the sides come forward
    }

    /// Looking further and further up, until they're on their back with their head tipped, changes nothing
    /// about which way someone faces.
    @Test(arguments: [0, 0.7, -2.5], [-80, -30, 0, 30, 60, 90, 100] as [Float])
    func headingSurvivesLyingDown(heading: Float, pitch: Float) {
        let (sinH, cosH, sinP, cosP) = (sin(heading), cos(heading), sin(pitch * .pi / 180), cos(pitch * .pi / 180))
        let found = ScreenGeometry.heading(
            looking: [-sinH * cosP, sinP, -cosH * cosP], up: [sinH * sinP, cosP, cosH * sinP])
        #expect(abs(found - heading) < 1e-4)
    }

    @Test(arguments: [0, 0.7, -2.5], [-20, 0, 75, 90] as [Float])
    func screensFaceTheViewer(heading: Float, elevation: Float) {
        let eyes = SIMD3<Float>(0.3, 1.4, -0.2)
        let (position, q) = ScreenGeometry.placement(eyes: eyes, heading: heading, distance: 6, elevation: elevation)
        let offset = position - eyes
        #expect(abs((offset * offset).sum().squareRoot() - 6) < 1e-4)
        #expect(abs(offset.y - 6 * sin(elevation * .pi / 180)) < 1e-4)

        // Rotating the screen's +Z must give the direction back to the viewer.
        let axis = SIMD3(q.x, q.y, q.z)
        let twice = 2 * ScreenGeometry.cross(axis, [0, 0, 1])
        let facing = SIMD3<Float>(0, 0, 1) + q.w * twice + ScreenGeometry.cross(axis, twice)
        #expect(abs((facing + offset / 6)).max() < 1e-4)
    }

    @Test func starsSurroundTheViewer() {
        let mesh = ScreenGeometry.stars(count: 500, radius: 100, sizes: 0.05...0.2, seed: 7)
        #expect(mesh.positions.count == 2000 && mesh.triangles.count == 3000)
        expectConsistentWinding(mesh)
        #expect(mesh.positions.allSatisfy { abs(($0 * $0).sum().squareRoot() - 100) < 0.1 })
        // Roughly as many above the horizon as below.
        #expect((800...1200).contains(mesh.positions.filter { $0.y > 0 }.count))
        #expect(mesh == ScreenGeometry.stars(count: 500, radius: 100, sizes: 0.05...0.2, seed: 7))
    }
}

private func abs(_ vector: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(Swift.abs(vector.x), Swift.abs(vector.y), Swift.abs(vector.z))
}

struct ViewingSettingsTests {
    @Test func seatsStayWithinTheSliders() {
        for seat in Seat.allCases {
            var settings = ViewingSettings(surroundings: .stars, glow: 0.9)
            settings.apply(seat)
            #expect(settings.matches(seat))
            #expect(ViewingSettings.widths.contains(settings.width))
            #expect(ViewingSettings.distances.contains(settings.distance))
            #expect(ViewingSettings.elevations.contains(settings.elevation))
            #expect(settings.surroundings == .stars && settings.glow == 0.9)  // seats only move the screen
        }
    }

    @Test func curvesNeverCloseUp() {
        #expect(ViewingSettings(curve: 0).curveRadius == nil)
        #expect(ViewingSettings(width: 4, distance: 6, curve: 1).curveRadius == 6)
        let extreme = ViewingSettings(width: 20, distance: 1, curve: 1)
        #expect(20 / extreme.curveRadius! < .pi)
    }
}
