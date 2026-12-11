"""Packs an .iconset folder into an .icns with PNG data for every size.

iconutil stores the 16 and 32 px sizes in the old ARGB run-length format (ic04/ic05), and that conversion left a stray
strip along the bottom of those two sizes. PNG entries (icp4/icp5 and up) are supported since macOS 10.7.

Usage: python3 pack-icns.py AppIcon.iconset AppIcon.icns
"""
import struct
import sys

ENTRIES = [
    ("icp4", "icon_16x16.png"), ("ic11", "icon_16x16@2x.png"),
    ("icp5", "icon_32x32.png"), ("ic12", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"), ("ic13", "icon_128x128@2x.png"),
    ("ic08", "icon_256x256.png"), ("ic14", "icon_256x256@2x.png"),
    ("ic09", "icon_512x512.png"), ("ic10", "icon_512x512@2x.png"),
]


def main(iconset: str, out: str) -> None:
    body = b""
    for kind, name in ENTRIES:
        with open(f"{iconset}/{name}", "rb") as f:
            png = f.read()
        body += kind.encode("ascii") + struct.pack(">I", len(png) + 8) + png
    with open(out, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
