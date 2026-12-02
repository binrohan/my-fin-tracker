#!/usr/bin/env python3
"""Desktop app icons from the phone's launcher icon (a bold ৳ in a thin mint ring).

The ৳ path is the one in android/app/src/main/res/drawable/ic_launcher_foreground.xml
(108 x 108 viewport). Draws a rounded square at 1024 px and scales down; at 32 px and
below the ring is left out and the ৳ drawn bigger, so it stays sharp in the taskbar.

Writes:
  windows/runner/resources/app_icon.ico   16 … 256 px
  linux/runner/app_icon.png               256 px (window icon, installed in data/)
  assets/icon/app_icon.png                512 px

Needs Pillow:  python3 tool/make_desktop_icons.py
"""
import re
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
GREEN = (0x0D, 0x6A, 0x55, 255)
MINT = (0x4E, 0xC2, 0xA0, 255)
WHITE = (255, 255, 255, 255)

TAKA = (
    "M43.37 38Q47.06 38 49.35 40.34Q51.64 42.67 51.64 46.96V48.78H53.36V54.68H51.64L51.69 63"
    "Q51.69 64.52 52.7 65.31Q53.7 66.1 55.28 66.1Q58.23 66.1 59.81 64Q61.38 61.91 61.38 58.81"
    "Q61.38 54.63 57.69 54.63Q56.61 54.63 55.62 54.83V48.82Q57.15 48.48 58.72 48.48"
    "Q63.45 48.48 65.86 51.31Q68.27 54.14 68.27 58.81Q68.27 64.32 64.78 68.16Q61.28 72 55.28 72"
    "Q50.9 72 47.85 69.61Q44.8 67.23 44.8 63V54.68H40.91V48.78H44.8V48.23Q44.8 44.4 41.55 44.4"
    "Q40.17 44.4 39.73 44.45V38.34Q41.75 38 43.37 38Z"
)


def outline(path: str, steps: int = 24) -> list[tuple[float, float]]:
    """Points along an absolute M/L/H/V/Q/Z path (one closed shape)."""
    tokens = re.findall(r"[MLHVQZ]|-?\d*\.?\d+", path)
    pts: list[tuple[float, float]] = []
    x = y = 0.0
    i = 0
    cmd = ""
    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            i += 1
            if cmd == "Z":
                continue
        if cmd in ("M", "L"):
            x, y = float(tokens[i]), float(tokens[i + 1])
            i += 2
            pts.append((x, y))
        elif cmd == "H":
            x = float(tokens[i])
            i += 1
            pts.append((x, y))
        elif cmd == "V":
            y = float(tokens[i])
            i += 1
            pts.append((x, y))
        elif cmd == "Q":
            cx, cy, ex, ey = (float(t) for t in tokens[i : i + 4])
            i += 4
            for s in range(1, steps + 1):
                t = s / steps
                px = (1 - t) ** 2 * x + 2 * (1 - t) * t * cx + t * t * ex
                py = (1 - t) ** 2 * y + 2 * (1 - t) * t * cy + t * t * ey
                pts.append((px, py))
            x, y = ex, ey
    return pts


def draw(size: int, ring: bool) -> Image.Image:
    big = 1024
    k = big / 108
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, big - 1, big - 1], radius=int((24 if ring else 22) * k), fill=GREEN)
    # The mark is drawn 1.25x the phone's (desktop icons have no adaptive mask),
    # 1.75x without the ring at small sizes.
    scale, cy = (1.25, 54.0) if ring else (1.75, 55.0)
    if ring:
        r = 27 * scale * k
        w = (3 if size >= 128 else 4) * scale * k
        c = 54 * k
        d.ellipse([c - r, c - r, c + r, c + r], outline=MINT, width=int(w))
    shape = [((px - 54) * scale + 54, (py - cy) * scale + cy) for px, py in outline(TAKA)]
    d.polygon([(px * k, py * k) for px, py in shape], fill=WHITE)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [draw(s, ring=s > 32) for s in sizes]
    ico = ROOT / "windows/runner/resources/app_icon.ico"
    frames[-1].save(ico, format="ICO", sizes=[(s, s) for s in sizes], append_images=frames[:-1])
    draw(256, ring=True).save(ROOT / "linux/runner/app_icon.png")
    (ROOT / "assets/icon").mkdir(parents=True, exist_ok=True)
    draw(512, ring=True).save(ROOT / "assets/icon/app_icon.png")
    print("wrote", ico, "and the PNGs")


if __name__ == "__main__":
    main()
