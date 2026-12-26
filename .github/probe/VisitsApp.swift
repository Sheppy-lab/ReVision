// Temporary. Takes the place of ReVisionApp.swift: does every visit open in its own style, whatever the one before had? In several
// ways of telling visionOS. .github/screenshots.py takes the pictures.
import RealityKit
import SwiftUI
import UIKit

enum Look: String {
    case mixed, full, progressive

    static let partly = ProgressiveImmersionStyle.progressive(0.2...1, initialAmount: 0.4)

    var style: any ImmersionStyle {
        switch self {
        case .mixed: return .mixed
        case .full: return .full
        case .progressive: return Self.partly
        }
    }
}

@Observable
final class Probe {
    static let shared = Probe()
    /// all: as ReVision does. early: the same, but three seconds before. binding: SwiftUI can write to it. only: no other style is
    /// allowed. spaces: a space of its own for the progressive style.
    static let way = ProcessInfo.processInfo.arguments.last ?? "all"
    var look = Look.mixed
    @ObservationIgnored var amount = "?"
    @ObservationIgnored var amounts: [String] = []

    /// For the binding.
    var style: any ImmersionStyle {
        get { look.style }
        set { Self.log("    SwiftUI writes \(type(of: newValue))") }
    }

    private static let start = Date.now

    static func log(_ text: String) {
        print("STYLE", String(format: "%7.2f", Date.now.timeIntervalSince(start)), text)
    }
}

@main
struct VisitsApp: App {
    @Bindable private var probe = Probe.shared

    var body: some SwiftUI.Scene {
        WindowGroup(id: "main") { Control() }
            .defaultSize(width: 500, height: 200)

        // One way in each app, so that one that doesn't work can't spoil the others.
        #if BINDING
        ImmersiveSpace(id: "all") { Inside() }
            .immersionStyle(selection: $probe.style, in: .mixed, .full, Look.partly)
        #elseif ONLY
        ImmersiveSpace(id: "all") { Inside() }
            .immersionStyle(selection: .constant(told().style), in: probe.look.style)
        #elseif SPACES
        ImmersiveSpace(id: "all") { Inside() }
            .immersionStyle(selection: .constant((told() == .full ? Look.full : Look.mixed).style), in: .mixed, .full)
        ImmersiveSpace(id: "around") { Inside() }
            .immersionStyle(selection: .constant(Look.partly), in: Look.partly)
        #else
        ImmersiveSpace(id: "all") { Inside() }
            .immersionStyle(selection: .constant(told().style), in: .mixed, .full, Look.partly)
        #endif
    }

    private func told() -> Look {
        Probe.log("    the scenes are told \(probe.look)")
        return probe.look
    }
}

struct Inside: View {
    var body: some View {
        RealityView { content in
            let ball = ModelEntity(mesh: .generateSphere(radius: 0.1), materials: [UnlitMaterial(color: .green)])
            ball.position = [0, 2.2, -2]
            content.add(ball)
        }
        .onImmersionChange(initial: true) { _, now in
            let probe = Probe.shared
            probe.amount = now.amount.map { String(format: "%.2f", $0) } ?? "none"
            probe.amounts.append(probe.amount)
            Probe.log("    immersion \(probe.amount)")
        }
    }
}

struct Control: View {
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissImmersiveSpace) private var closeSpace
    private let probe = Probe.shared

    var body: some View { Text("Which style?").task { await run() } }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private static let visits: [[Look]] = [
        [.mixed], [.progressive], [.mixed], [.mixed], [.progressive], [.full], [.full], [.progressive], [.full, .mixed], [.progressive],
        [.mixed, .full, .mixed], [.progressive, .mixed], [.mixed], [.progressive, .full], [.mixed],
    ]

    private func run() async {
        Watchdog.start()
        await pause(3000)
        for (number, looks) in Self.visits.enumerated() {
            Watchdog.stillHere()
            Probe.log("VISIT \(number)")
            probe.look = looks[0]
            await pause(Probe.way == "early" ? 3000 : 100)
            probe.amounts = []
            let id = Probe.way == "spaces" && looks[0] == .progressive ? "around" : "all"
            let result = await openSpace(id: id)
            if case .opened = result { Probe.log("    open") } else { Probe.log("    didn't open: \(result)") }
            await pause(4000)
            await tell(number, looks[0], "opens")
            for look in looks.dropFirst() {
                probe.amounts = []
                probe.look = look
                await pause(4000)
                await tell(number, look, "changes")
            }
            await close()
            await pause(1500)
        }
        Probe.log("all done")
        Watchdog.leave()
    }

    private func tell(_ number: Int, _ look: Look, _ what: String) async {
        let picture = await sight("\(Probe.way)-\(number)-\(what)-\(look)")
        Probe.log("RESULT \(Probe.way) \(number) \(what) \(look): \(probe.amounts.joined(separator: " ")), \(picture)")
    }

    private var hasSpace: Bool { UIApplication.shared.connectedScenes.contains { $0.session.role.rawValue.contains("Immersive") } }

    private func close() async {
        for _ in 1...3 where hasSpace {
            Watchdog.stillHere()
            Task { await closeSpace() }
            for _ in 0..<80 where hasSpace { await pause(100) }
        }
        if hasSpace { Probe.log("RESULT \(Probe.way) doesn't close") }
    }

    /// What the Mac sees, as three rows of eight fields from 0 for black to 9 for white, and what visionOS says about the scene.
    private func sight(_ name: String) async -> String {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        let bytes = [UInt8]((try? await URLSession.shared.data(for: request))?.0 ?? Data())
        guard bytes.count == 36 * 64 * 3 else { return "amount \(probe.amount), no picture (\(bytes.count) bytes)\(settings)" }
        var rows: [String] = []
        for top in stride(from: 0, to: 36, by: 12) {
            var row = ""
            for left in stride(from: 0, to: 64, by: 8) {
                var sum = 0
                for y in top..<top + 12 {
                    for x in left..<left + 8 {
                        for color in 0..<3 { sum += Int(bytes[(y * 64 + x) * 3 + color]) }
                    }
                }
                row += String(sum / (12 * 8 * 3) * 9 / 255)
            }
            rows.append(row)
        }
        return "amount \(probe.amount), picture \(rows.joined(separator: "/"))\(settings)"
    }

    private var settings: String {
        let scenes = UIApplication.shared.connectedScenes
        guard let scene = scenes.first(where: { $0.session.role.rawValue.contains("Immersive") }) else { return ", no scene" }
        let inner = Selector(("_FBSScene"))
        guard scene.responds(to: inner), let object = scene.perform(inner)?.takeUnretainedValue() as? NSObject else { return "" }
        var found: [String] = []
        for key in ["settings", "clientSettings"] where object.responds(to: Selector((key))) {
            guard let value = object.perform(Selector((key)))?.takeUnretainedValue() else { continue }
            let lines = "\(value)".split(whereSeparator: { $0 == "\n" || $0 == ";" })
            found += lines.filter { $0.localizedCaseInsensitiveContains("immers") }.map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return found.isEmpty ? "" : ", scene [\(found.joined(separator: " | ").prefix(300))]"
    }
}

/// Ends the app when nothing has happened for a while.
nonisolated enum Watchdog {
    nonisolated(unsafe) private static var last = Date.now

    static func stillHere() { last = Date.now }

    static func start() {
        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval: 1)
                guard Date.now.timeIntervalSince(last) > 90 else { continue }
                print("STYLE HUNG")
                leave()
            }
        }
    }

    static func leave() -> Never {
        fflush(nil)
        _exit(0)
    }
}
