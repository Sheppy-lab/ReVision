import Foundation

/// How the theater is arranged: where the screen floats and what surrounds it.
public struct ViewingSettings: Codable, Equatable, Sendable {
    public enum Surroundings: String, Codable, CaseIterable, Sendable {
        /// The real room, dimmed as much as the viewer likes.
        case room
        case void, stars, dusk
    }

    /// Screen width in metres.
    public var width: Float
    /// Metres from the viewer's eyes to the middle of the screen.
    public var distance: Float
    /// Degrees above eye level. 90 puts the screen on the ceiling.
    public var elevation: Float
    /// 0 is flat; 1 bends the screen so every part of it is equally far away.
    public var curve: Float
    public var surroundings: Surroundings
    /// How much of the real room is darkened, from 0 to 1.
    public var dimming: Float
    /// Strength of the light the picture casts around the screen, from 0 to 1.
    public var glow: Float

    public static let widths: ClosedRange<Float> = 0.8...20
    public static let distances: ClosedRange<Float> = 1...20
    public static let elevations: ClosedRange<Float> = -20...90

    public init(
        width: Float = 4.5, distance: Float = 4.5, elevation: Float = 0, curve: Float = 0,
        surroundings: Surroundings = .room, dimming: Float = 0.7, glow: Float = 0.5
    ) {
        self.width = width
        self.distance = distance
        self.elevation = elevation
        self.curve = curve
        self.surroundings = surroundings
        self.dimming = dimming
        self.glow = glow
    }

    /// The radius to bend the screen around, or nil when it's flat.
    public var curveRadius: Float? {
        // Capped so that a wide, close screen stops at about 150° around the viewer.
        curve < 0.02 ? nil : max(distance / curve, width / 2.6)
    }

    public mutating func apply(_ seat: Seat) {
        (width, distance, elevation, curve) = seat.arrangement
    }

    public func matches(_ seat: Seat) -> Bool {
        (width, distance, elevation, curve) == seat.arrangement
    }
}

/// Ready-made screen arrangements.
public enum Seat: String, CaseIterable, Sendable {
    case livingRoom, cinema, frontRow, lyingDown, planeSeat

    var arrangement: (width: Float, distance: Float, elevation: Float, curve: Float) {
        switch self {
        case .livingRoom: (2.4, 3, 0, 0)
        case .cinema: (12, 12, 4, 0)
        case .frontRow: (13, 8, 8, 0.6)
        case .lyingDown: (8, 7, 75, 0)
        case .planeSeat: (1.3, 1.6, -4, 0)
        }
    }
}
