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

    var body: some View { Text("Which style?").task { await run() } }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    /// meanwhile N: the style changes N ms after the space was asked to close. closing N: the space closes N ms after a change.
    /// twice N: it changes back N ms later. after N: it changes N ms after the space has opened.
    private static let cases: [(way: String, before: Look, after: Look, delay: Int)] = {
        var all: [(way: String, before: Look, after: Look, delay: Int)] = []
        for delay in [200, 50, 400] {
            all += [("meanwhile", .mixed, .full, delay), ("meanwhile", .full, .mixed, delay), ("meanwhile", .mixed, .progressive, delay), ("meanwhile", .progressive, .mixed, delay)]
        }
        for delay in [2500, 2000, 1500, 1000, 600, 300] {
            all += [("closing", .mixed, .full, delay), ("closing", .full, .mixed, delay), ("closing", .mixed, .progressive, delay), ("closing", .progressive, .mixed, delay)]
        }
        for delay in [3000, 2000, 1500] {
            all += [("twice", .mixed, .progressive, delay), ("twice", .progressive, .mixed, delay), ("twice", .full, .progressive, delay), ("twice", .progressive, .full, delay)]
        }
        for delay in [2000, 1000, 500] { all += [("after", .mixed, .full, delay), ("after", .mixed, .progressive, delay)] }
        return all + all.filter { $0.way != "twice" }.reversed()
    }()

    private func run() async {
        let first = Int(ProcessInfo.processInfo.arguments.last ?? "") ?? 0
        Watchdog.start()
        await pause(2000)
        for (number, one) in Self.cases.enumerated().dropFirst(first) {
            Probe.log("CASE \(number) \(one.way) \(one.delay): \(one.before) to \(one.after)")
            Watchdog.stillHere()
            await visit(one.way, one.before, one.after, one.delay, name: "\(number)-\(one.way)-\(one.delay)-\(one.before)-\(one.after)")
        }
        Probe.log("all done")
        Watchdog.leave()
    }

    private func open(as look: Look) async {
        probe.look = look
        await pause(100)
        let result = await openSpace(id: "space")
        if case .opened = result { Probe.log("    open") } else { Probe.log("    didn't open: \(result)") }
    }

    private var hasSpace: Bool { UIApplication.shared.connectedScenes.contains { $0.session.role.rawValue.contains("Immersive") } }

    /// Asks up to three times for the space to close, and tells how that went.
    private func close() async -> String {
        var report: [String] = []
        for attempt in 1...3 {
            Watchdog.stillHere()
            let began = Date.now
            var returned: Double?, gone: Double?
            Task {
                await closeSpace()
                returned = Date.now.timeIntervalSince(began)
            }
            while Date.now.timeIntervalSince(began) < 8, returned == nil || gone == nil {
                if gone == nil, !hasSpace { gone = Date.now.timeIntervalSince(began) }
                await pause(20)
            }
            func text(_ time: Double?) -> String { time.map { String(format: "after %.2f s", $0) } ?? "NEVER" }
            report.append("\(attempt == 1 ? "" : "try \(attempt): ")gone \(text(gone)), returned \(text(returned))")
            if gone != nil { break }
        }
        return report.joined(separator: "; ")
    }

    private func visit(_ way: String, _ before: Look, _ after: Look, _ delay: Int, name: String) async {
        await open(as: before)
        if way != "after" { await pause(3000) } else { await pause(delay) }
        if way != "meanwhile" { probe.look = after }
        var seen = ""
        if way == "meanwhile" {
            Task {
                await pause(delay)
                probe.look = after
            }
        } else if way != "closing" {
            if way == "twice" {
                await pause(delay)
                probe.look = before
            }
            await pause(3000)
            seen = "should be \(way == "twice" ? before : after): \(await sight(name)); "
        } else {
            await pause(delay)
        }
        let closing = await close()
        await pause(2000)
        // Is the room back? If not, does it take longer, or does another visit help?
        var room = await sight(name + "-closed")
        if room.contains("picture 00000000") {
            await pause(8000)
            room += "; 8 s later: \(await sight(name + "-closed-later"))"
            if room.hasSuffix("no scene"), room.components(separatedBy: "picture 00000000").count > 2 {
                await open(as: .mixed)
                await pause(3000)
                let again = await close()
                await pause(2000)
                room += "; after another visit (\(again)): \(await sight(name + "-closed-again"))"
            }
        }
        Watchdog.stillHere()
        Probe.log("RESULT \(number(of: name)) \(way) \(delay): \(before) to \(after): \(seen)\(closing); then \(room)")
        if hasSpace {
            print("STYLE HUNG")
            Watchdog.leave()
        }
    }

    private func number(of name: String) -> Substring { name.prefix { $0 != "-" } }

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
