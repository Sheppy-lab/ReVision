import Foundation
import MediaAccessibility
import ReVisionCore

/// Choices that carry over from one launch to the next.
@Observable
final class Preferences {
    var viewing: ViewingSettings { didSet { save(viewing, as: "viewing") } }
    var quality: VideoQuality { didSet { save(quality, as: "quality") } }
    var savesCaptions: Bool { didSet { save(savesCaptions, as: "savesCaptions") } }
    var showsCaptions: Bool { didSet { save(showsCaptions, as: "showsCaptions") } }
    var skipping: Set<SkipSegment.Category> { didSet { save(skipping, as: "skipping") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        func load<Value: Decodable>(_ key: String, default value: Value) -> Value {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } ?? value
        }
        self.defaults = defaults
        viewing = load("viewing", default: ViewingSettings())
        quality = load("quality", default: .p1080)
        savesCaptions = load("savesCaptions", default: true)
        showsCaptions = load("showsCaptions", default: MACaptionAppearanceGetDisplayType(.user) == .alwaysOn)
        skipping = load("skipping", default: [.sponsor])
    }

    private func save(_ value: some Encodable, as key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
