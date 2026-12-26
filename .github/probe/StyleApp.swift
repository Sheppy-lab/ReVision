// Temporary. Takes the place of ReVisionApp.swift: in which style does a space open if the style changes shortly before,
// meanwhile or shortly after? .github/screenshots.py takes the pictures.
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
    var look = Look.mixed
    var choices = 0
    @ObservationIgnored var amount = "?"
    @ObservationIgnored var opened: Bool?
    @ObservationIgnored let usesBinding = ProcessInfo.processInfo.arguments.contains("binding")

    private static let start = Date.now

    static func log(_ text: String) {
        print("STYLE", String(format: "%7.2f", Date.now.timeIntervalSince(start)), text)
    }
}

@main
struct StyleApp: App {
    private let probe = Probe.shared

    var body: some SwiftUI.Scene {
        WindowGroup(id: "main") { Control() }
            .defaultSize(width: 500, height: 200)

        ImmersiveSpace(id: "space") { Inside() }
            .immersionStyle(selection: selection, in: .mixed, .full, Look.partly)
    }

    private var selection: Binding<any ImmersionStyle> {
        let look = probe.look
        Probe.log("    the scene is told \(look)")
        guard probe.usesBinding else { return .constant(look.style) }
        return Binding<any ImmersionStyle> {
            Probe.log("    the binding is read: \(Probe.shared.look)")
            return Probe.shared.look.style
        } set: { _ in
        }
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
            Probe.shared.amount = now.amount.map { String(format: "%.2f", $0) } ?? "none"
            Probe.log("    immersion \(Probe.shared.amount)")
        }
    }
}

struct Control: View {
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissImmersiveSpace) private var closeSpace
    private let probe = Probe.shared

    var body: some View {
        Text("Which style?")
            .onChange(of: probe.choices) { Task { await ask() } }
            .task { await run() }
    }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private func ask() async {
        Probe.log("    asks for the space")
        let result = await openSpace(id: "space")
        let isOpen = if case .opened = result { true } else { false }
        Probe.log("    open: \(isOpen)")
        probe.opened = isOpen
    }

    private func run() async {
        let ways =
            probe.usesBinding
            ? ["same", "onchange", "during 100", "after 0"]
            : ["same", "onchange", "wait 20", "wait 100", "wait 400", "during 100", "during 400", "after 0", "after 300"]
        let changes: [(Look, Look)] = [(.mixed, .full), (.full, .mixed), (.mixed, .progressive), (.progressive, .mixed)]
        await pause(3000)
        for way in ways {
            for (before, after) in changes { await visit(way, before, after) }
        }
        Probe.log("done")
    }

    private func visit(_ way: String, _ before: Look, _ after: Look) async {
        Probe.log("--- \(way): \(before) to \(after)")
        probe.look = before
        await pause(1500)
        (probe.opened, probe.amount) = (nil, "?")
        let parts = way.split(separator: " ")
        let delay = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        Probe.log("    now")
        switch parts[0] {
        case "onchange":
            probe.look = after
            probe.choices += 1
        case "during":
            Task { await ask() }
            await pause(delay)
            probe.look = after
        case "after":
            await ask()
            if delay > 0 { await pause(delay) }
            probe.look = after
        default:  // same, wait
            probe.look = after
            if delay > 0 { await pause(delay) }
            await ask()
        }
        while probe.opened == nil { await pause(50) }
        await pause(2000)
        let name = "\(way) \(before.rawValue) \(after.rawValue)"
        let first = await sight(name + " 1")
        // Does it help to change it once more?
        probe.look = before
        await pause(100)
        probe.look = after
        await pause(2000)
        let second = await sight(name + " 2")
        Probe.log("RESULT \(way): \(before) to \(after): \(first); once more: \(second)")
        await closeSpace()
        await pause(1000)
    }

    /// What the Mac sees, as three rows of eight fields from 0 for black to 9 for white, and what visionOS says about the scene.
    private func sight(_ name: String) async -> String {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8734/")!.appending(path: name))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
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
