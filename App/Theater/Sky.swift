import RealityKit
import ReVisionCore
import UIKit

/// The places a video can be watched in. All of them are drawn in code, so they take no space.
enum Sky {
    /// What's see-through is drawn in this group's order: the shade over the room, then the stars, then the screen's glow.
    static let light = ModelSortGroup(depthPass: nil)

    static func entity(for surroundings: ViewingSettings.Surroundings) -> Entity? {
        switch surroundings {
        case .room, .void:
            return nil  // the room itself, or nothing at all
        case .stars:
            return stars(brightness: 1)
        case .dusk:
            let sky = Entity()
            sky.addChild(stars(brightness: 0.35))
            sky.addChild(dome(duskColors))
            return sky
        }
    }

    // MARK: Shade

    /// A black, see-through ball around everything, which dims the room. The system has an effect for that, but it can
    /// get stuck when the room makes way for something else, and then it's the picture that's dimmed.
    static func shade() -> ModelEntity {
        let ball = ModelEntity(mesh: .generateSphere(radius: 110), materials: [shade(dimming: 0)])  // behind any sky
        ball.scale.x = -1  // turns the sphere inside out
        ball.components.set(ModelSortGroupComponent(group: light, order: -1))
        return ball
    }

    static func shade(dimming: Float) -> any RealityKit.Material {
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: .black)
        material.blending = .transparent(opacity: .init(floatLiteral: dimming))
        material.writesDepth = false
        return material
    }

    // MARK: Stars

    private static func stars(brightness: CGFloat) -> Entity {
        let sky = Entity()
        // Many faint stars and a few bright ones. The bright ones get a little colour, as real ones do.
        let kinds: [(count: Int, sizes: ClosedRange<Float>, color: UIColor)] = [
            (2600, 0.08...0.16, UIColor(white: 0.55, alpha: 1)),
            (700, 0.14...0.26, UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)),
            (120, 0.24...0.5, UIColor(red: 1, green: 0.95, blue: 0.86, alpha: 1)),
        ]
        guard let dot = try? TextureResource(image: softDot(), options: .init(semantic: .color)) else { return sky }
        for (index, kind) in kinds.enumerated() {
            let data = ScreenGeometry.stars(count: kind.count, radius: 90, sizes: kind.sizes, seed: UInt64(index + 1))
            guard let mesh = try? MeshResource.make(from: data) else { continue }
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: kind.color, texture: .init(dot))
            material.blending = .transparent(opacity: .init(floatLiteral: Float(brightness)))
            let layer = ModelEntity(mesh: mesh, materials: [material])
            layer.components.set(ModelSortGroupComponent(group: light, order: 0))
            sky.addChild(layer)
        }
        return sky
    }

    /// A white dot that fades out towards its edge.
    private static func softDot() -> CGImage {
        let size = 32
        return draw(width: size, height: size) { x, y in
            let distance = hypot(Float(x) + 0.5 - Float(size) / 2, Float(y) + 0.5 - Float(size) / 2) / (Float(size) / 2)
            let opacity = pow(max(0, 1 - distance), 1.5)
            return SIMD4(opacity, opacity, opacity, opacity)
        }
    }

    // MARK: Dusk

    /// Colours by height, from straight down (0) to straight up (1). The horizon is at 0.5.
    private static let duskColors: [(height: Float, color: SIMD3<Float>)] = [
        (0, [0.01, 0.01, 0.02]),
        (0.485, [0.025, 0.02, 0.035]),
        (0.5, [0.42, 0.2, 0.13]),
        (0.52, [0.36, 0.17, 0.16]),
        (0.57, [0.18, 0.1, 0.18]),
        (0.68, [0.06, 0.05, 0.13]),
        (1, [0.01, 0.012, 0.04]),
    ]

    private static func dome(_ colors: [(height: Float, color: SIMD3<Float>)]) -> Entity {
        let image = draw(width: 256, height: 1024) { _, y in
            let height = 1 - (Float(y) + 0.5) / 1024
            let upper = colors.firstIndex { $0.height >= height } ?? colors.count - 1
            let (below, above) = (colors[max(upper - 1, 0)], colors[upper])
            let span = max(above.height - below.height, 0.0001)
            let color = below.color + (above.color - below.color) * min(max((height - below.height) / span, 0), 1)
            // A little noise hides the steps between such dark, close colours.
            return SIMD4(color + Float.random(in: -0.5...0.5) / 255, 1)
        }
        guard let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { return Entity() }
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(texture: .init(texture))
        let dome = ModelEntity(mesh: .generateSphere(radius: 100), materials: [material])
        dome.scale.x = -1  // turns the sphere inside out
        return dome
    }

    // MARK: Drawing

    /// Makes a picture by asking for each pixel's premultiplied colour, from 0 to 1, top row first.
    private static func draw(width: Int, height: Int, pixel: (Int, Int) -> SIMD4<Float>) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let color = pixel(x, y).clamped(lowerBound: .zero, upperBound: .one) * 255
                for channel in 0..<4 { bytes.append(UInt8(color[channel].rounded())) }
            }
        }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
