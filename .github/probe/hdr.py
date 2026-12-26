"""Temporary. Writes an HDR video that's orange above and dark blue below, for the probe to read colours from."""
import subprocess
import sys

COLORS = [(255, 138, 84), (38, 28, 92)]  # as an ordinary (sRGB) picture would have them


def pq(color):
    """The same colour at the brightness HDR gives ordinary white (203 cd/m²), as 16-bit PQ code values."""
    r, g, b = ((c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for c in (v / 255 for v in color))
    wide = (0.6274 * r + 0.3293 * g + 0.0433 * b, 0.0691 * r + 0.9195 * g + 0.0114 * b, 0.0164 * r + 0.0880 * g + 0.8956 * b)
    codes = []
    for light in wide:
        y = (light * 203 / 10000) ** (2610 / 16384)
        codes.append(round(65535 * ((3424 / 4096 + 2413 / 128 * y) / (1 + 2392 / 128 * y)) ** (2523 / 32)))
    return codes


width, height, frames = 640, 360, 300
rows = [b"".join(code.to_bytes(2, "little") for code in pq(color)) * width for color in COLORS]
picture = rows[0] * (height // 2) + rows[1] * (height // 2)
print([[code >> 8 for code in pq(color)] for color in COLORS], "in 8 bits, if nobody converts them")
tags = ["-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-color_range", "tv"]
command = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb48le", "-s", f"{width}x{height}", "-r", "5", "-i", "-"]
command += ["-vf", "scale=out_color_matrix=bt2020:out_range=tv,format=yuv420p10le", "-c:v", "libx265", "-tag:v", "hvc1", "-preset", "ultrafast"]
command += ["-x265-params", "log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:range=limited:hdr10=1:repeat-headers=1"]
subprocess.run([*command, *tags, sys.argv[1]], input=picture * frames, check=True)
