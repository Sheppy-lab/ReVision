"""Temporary. Has the theater tell what ARKit said about the viewer until it was believed."""
from pathlib import Path
file = Path("App/Theater/TheaterScene.swift"); text = file.read_text()
old = "            // Until it knows better, ARKit may have the viewer right at the origin, which is on the floor.\n"
assert text.count(old) == 1
file.write_text(text.replace(old, r"""            let said = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime())
            let columns = said?.originFromAnchorTransform.columns
            Script.log("eyes: \(said.map { "\($0.trackingState)" } ?? "nothing"), \(columns.map { "\($0.3), looking \($0.2), up \($0.1)" } ?? "")")
""" + old))
