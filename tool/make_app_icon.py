"""Generate the ORBAT Generator app icons (Android + Windows).

Design: "command tree" — one root node, three branch nodes, one vermilion
accent node, on a near-black tile. Content is rasterised per size so small
Windows frames (16/20/24 px) keep a thicker stroke and a larger mark.

Run from anywhere:

    python app/tool/make_app_icon.py
"""

import io
import struct
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"
RES = APP / "android" / "app" / "src" / "main" / "res"
WIN_ICO = APP / "windows" / "runner" / "resources" / "app_icon.ico"
SRC_PNG = APP / "assets" / "icon" / "app_icon.png"

BLACK = (11, 11, 13, 255)
WHITE = (255, 255, 255, 255)
ACCENT = (232, 69, 44, 255)


def content_for(size: int) -> float:
    if size <= 20:
        return 0.84
    if size <= 24:
        return 0.80
    if size <= 32:
        return 0.75
    if size <= 48:
        return 0.70
    return 0.64


def draw_mark(size: int, *, with_base: bool = True, round_base: bool = False,
              content: float | None = None, monochrome: bool = False) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if with_base:
        if round_base:
            d.ellipse((0, 0, size - 1, size - 1), fill=BLACK)
        else:
            r = max(1, int(round(size * 0.22)))
            d.rounded_rectangle((0, 0, size - 1, size - 1), radius=r, fill=BLACK)

    c = content if content is not None else content_for(size)
    w = size * c
    cx = size / 2
    top = (size - w) / 2 + w * 0.03
    root_y = top + w * 0.11
    bar_y = top + w * 0.43
    child_y = top + w * 0.79
    left = cx - w * 0.33
    right = cx + w * 0.33

    line = max(2 if size <= 40 else 1, int(round(w * 0.10)))
    root_r = max(2 if size <= 40 else 1, int(round(w * 0.115)))
    child_r = max(2 if size <= 40 else 1, int(round(w * 0.105)))

    ink = WHITE
    accent = WHITE if monochrome else ACCENT

    def segment(a, b, color=WHITE):
        d.line([a, b], fill=color, width=line)
        cap = line / 2.0
        for x, y in (a, b):
            d.ellipse((x - cap, y - cap, x + cap, y + cap), fill=color)

    segment((cx, root_y), (cx, bar_y))
    segment((left, bar_y), (right, bar_y))
    for x in (left, cx, right):
        segment((x, bar_y), (x, child_y))

    d.ellipse((cx - root_r, root_y - root_r, cx + root_r, root_y + root_r), fill=ink)
    d.ellipse((left - child_r, child_y - child_r, left + child_r, child_y + child_r), fill=ink)
    d.ellipse((cx - child_r, child_y - child_r, cx + child_r, child_y + child_r), fill=accent)
    d.ellipse((right - child_r, child_y - child_r, right + child_r, child_y + child_r), fill=ink)
    return img


def write_ico(path: Path, frames: dict[int, Image.Image]) -> None:
    """Write a PNG-compressed multi-frame .ico (Windows Vista and later)."""
    sizes = sorted(frames)
    payloads = []
    for s in sizes:
        buf = io.BytesIO()
        frames[s].save(buf, format="PNG")
        payloads.append((s, buf.getvalue()))

    header = struct.pack("<HHH", 0, 1, len(payloads))
    offset = 6 + 16 * len(payloads)
    entries = b""
    blobs = b""
    for s, data in payloads:
        dim = 0 if s >= 256 else s
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        blobs += data
        offset += len(data)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + entries + blobs)


def main() -> None:
    SRC_PNG.parent.mkdir(parents=True, exist_ok=True)
    draw_mark(1024, with_base=False, content=0.64).save(SRC_PNG, "PNG")

    frames = {s: draw_mark(s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)}
    write_ico(WIN_ICO, frames)

    densities = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
    for name, scale in densities.items():
        folder = RES / f"mipmap-{name}"
        legacy = int(round(48 * scale))
        adaptive = int(round(108 * scale))
        draw_mark(legacy).save(folder / "ic_launcher.png", "PNG")
        draw_mark(legacy, round_base=True).save(folder / "ic_launcher_round.png", "PNG")
        draw_mark(adaptive, with_base=False, content=0.62).save(
            folder / "ic_launcher_foreground.png", "PNG")
        Image.new("RGBA", (adaptive, adaptive), BLACK).save(
            folder / "ic_launcher_background.png", "PNG")
        draw_mark(adaptive, with_base=False, content=0.62, monochrome=True).save(
            folder / "ic_launcher_monochrome.png", "PNG")

    print("icons written")


if __name__ == "__main__":
    main()
