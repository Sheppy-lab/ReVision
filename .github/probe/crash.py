"""Tells what crash reports say: why it happened, and where."""
import json, pathlib, sys

for path in map(pathlib.Path, sys.argv[1:]):
    head, _, body = path.read_text(errors="replace").partition("\n")
    print("=== REPORT", path.name)
    try:
        report = json.loads(body)
    except ValueError:
        print(body[:3000])
        continue
    for key in ("captureTime", "exception", "termination", "asi", "ktriageinfo", "vmregioninfo"):
        if key in report:
            print(f"{key}: {json.dumps(report[key], ensure_ascii=False)[:1500]}")
    images = report.get("usedImages", [])

    def show(frames, most=45):
        for frame in frames[:most]:
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
            print(f"    {image}  {frame.get('symbol', hex(frame.get('imageOffset', 0)))} + {frame.get('symbolLocation', '')}"
                  f"  {frame.get('sourceFile', '')}:{frame.get('sourceLine', '')}"[:260])

    if "lastExceptionBacktrace" in report:
        print("  the exception came from")
        show(report["lastExceptionBacktrace"])
    for number, thread in enumerate(report.get("threads", [])):
        if thread.get("triggered") or number == report.get("faultingThread"):
            print(f"  thread {number} {thread.get('name', '')} {thread.get('queue', '')}")
            show(thread.get("frames", []))
