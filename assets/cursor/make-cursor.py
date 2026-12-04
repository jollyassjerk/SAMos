#!/usr/bin/env python3
"""Generate the SAMos cursor theme (pink anarchy-A pointer).

Source of truth for the pointer artwork is pointer-source.png in this
directory (the user's own image). Renders it at several sizes and packs
them into an XCursor theme under assets/cursor/samos/.
Requires: xcursorgen (pacman -S xorg-xcursorgen), Pillow.

Click point (hotspot) is 0,0 of the image, as requested.
"""
import os
import subprocess
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "pointer-source.png")
OUT = os.path.join(HERE, "samos")
SIZES = [16, 24, 32, 48, 64]
HOTSPOT = (0, 0)

def main():
    os.makedirs(os.path.join(OUT, "cursors"), exist_ok=True)
    src = Image.open(SRC).convert("RGBA")
    pngs = []
    for s in SIZES:
        p = os.path.join(HERE, f"left_ptr_{s}.png")
        src.resize((s, s), Image.Resampling.LANCZOS).save(p)
        pngs.append((s, p))
    with open(os.path.join(HERE, "samos.in"), "w") as f:
        for s, p in pngs:
            f.write(f"{s} {HOTSPOT[0]} {HOTSPOT[1]} {p}\n")
    for name in ("left_ptr", "default", "arrow", "top_left_arrow", "left_ptr_watch"):
        subprocess.check_call(["xcursorgen", os.path.join(HERE, "samos.in"),
                               os.path.join(OUT, "cursors", name)])
    with open(os.path.join(OUT, "index.theme"), "w") as f:
        f.write("[Icon Theme]\nName=Samos Cursor\nComment=Pink anarchy pointer for SAMos\nInherits=Adwaita\n")
    print(f"Theme written to {OUT} (hotspot {HOTSPOT})")

if __name__ == "__main__":
    main()
