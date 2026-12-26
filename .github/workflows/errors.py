"""Turns the errors in an xcodebuild log into annotations on the commit."""

import sys

wanted = ("error:", "✘", "Test Case", "** ")
lines = [line.strip() for line in open(sys.argv[1], errors="replace") if any(mark in line for mark in wanted) and "passed" not in line]
text = "\n".join(dict.fromkeys(lines)) or "".join(open(sys.argv[1], errors="replace").readlines()[-60:])
for start in range(0, min(len(text), 36000), 3600):
    print("::error title=xcodebuild::" + text[start : start + 3600].replace("%", "%25").replace("\r", "").replace("\n", "%0A"))
