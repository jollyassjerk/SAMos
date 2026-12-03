#!/usr/bin/env python3
"""Generate the SAMos cursor theme (hot-pink anarchy-A pointer).

Renders the pointer at several sizes with PIL, then packs them into an
XCursor theme under assets/cursor/samos/. Requires xcursorgen on PATH.
"""
import math
import os
import subprocess
import sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "samos")
SIZES = [16, 24, 32, 48, 64]
PINK = (255, 105, 180, 255)      # hot pink
DARK = (16, 8, 12, 255)          # near-black outline

def draw(S):
    SS = 4                      # supersample factor
    S4 = S * SS
    img = Image.new("RGBA", (S4, S4), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    cx = cy = S4 / 2
    R = S4 * 0.36                     # circle radius
    w_out, w_in = S4 * 0.105, S4 * 0.062   # outline / fill stroke widths

    apex = (S4 * 0.5, S4 * 0.16)
    foot_l = (S4 * 0.235, S4 * 0.80)
    foot_r = (S4 * 0.765, S4 * 0.80)
    bar_l, bar_r = S4 * 0.30, S4 * 0.70
    bar_y = S4 * 0.575

    # Draw pass: dark outline pass, then pink pass on top.
    def stroke(w, color):
        # circle
        d.ellipse([cx - R, cy - R, cx + R, cy + R], outline=color, width=int(w))
        # A legs
        d.line([foot_l, apex, foot_r], fill=color, width=int(w), joint="curve")
        # crossbar
        d.line([(bar_l, bar_y), (bar_r, bar_y)], fill=color, width=int(w))

    stroke(w_out, DARK)
    stroke(w_in, PINK)

    img = img.resize((S, S), Image.Resampling.LANCZOS)
    return img

def main():
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(os.path.join(OUT, "cursors"), exist_ok=True)
    pngs = []
    for s in SIZES:
        p = os.path.join(HERE, f"left_ptr_{s}.png")
        draw(s).save(p)
        pngs.append((s, p))
    hot = {s: (int(s * 0.5), int(s * 0.15)) for s, _ in pngs}
    with open(os.path.join(HERE, "samos.in"), "w") as f:
        for s, p in pngs:
            hx, hy = hot[s]
            f.write(f"{s} {hx} {hy} {p}\n")
    for name in ("left_ptr", "default", "arrow", "top_left_arrow", "left_ptr_watch"):
        subprocess.check_call(["xcursorgen", os.path.join(HERE, "samos.in"),
                               os.path.join(OUT, "cursors", name)])
    with open(os.path.join(OUT, "index.theme"), "w") as f:
        f.write("[Icon Theme]\nName=Samos Cursor\nComment=Hot pink anarchy pointer for SAMos\nInherits=Adwaita\n")
    print(f"Theme written to {OUT}")

if __name__ == "__main__":
    main()
