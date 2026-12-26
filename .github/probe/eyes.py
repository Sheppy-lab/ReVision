"""Temporary. Has the theater tell what ARKit says about the viewer in the first seconds."""
from pathlib import Path
file = Path("App/Theater/TheaterScene.swift"); text = file.read_text()
start = text.index("    func faceViewer() async {"); end = text.index("    // MARK: Following the picture")
file.write_text(text[:start] + '''    func faceViewer() async {
        let began = CACurrentMediaTime()
        func log(_ text: String) { Script.log("eyes: \\(String(format: "%.3f", CACurrentMediaTime() - began)) s: \\(text)") }
        log("asked for, tracking \\(tracking.state)")
        if tracking.state != .running {
            do { try await session.run([tracking]) } catch { log("can't run: \\(error)") }
        }
        log("runs, tracking \\(tracking.state)")
        var isPlaced = false
        var last = ""
        for _ in 0..<400 where !Task.isCancelled {
            var now = "tracking \\(tracking.state), nothing"
            if let device = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) {
                let (_, up, backward, position) = device.originFromAnchorTransform.columns
                now = "tracking \\(tracking.state), \\(device.trackingState), isTracked \\(device.isTracked), at "
                    + [position.x, position.y, position.z].map { String(format: "%.2f", $0) }.joined(separator: " ")
                    + ", up " + [up.x, up.y, up.z].map { String(format: "%.1f", $0) }.joined(separator: " ")
                    + ", back " + [backward.x, backward.y, backward.z].map { String(format: "%.1f", $0) }.joined(separator: " ")
                if device.isTracked, !isPlaced {
                    isPlaced = true
                    eyes = [position.x, position.y, position.z]
                    heading = ScreenGeometry.heading(looking: -[backward.x, backward.y, backward.z], up: [up.x, up.y, up.z])
                    place()
                    log("PLACED with this:")
                }
            }
            if now != last { log(now) }
            last = now
            try? await Task.sleep(for: .milliseconds(20))
        }
        log("over")
    }

''' + text[end:])
