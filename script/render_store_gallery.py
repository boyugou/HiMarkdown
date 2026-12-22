"""Compose App Store cards around real Hi Markdown captures.

Run with: uv run --with pillow python script/render_store_gallery.py CAPTURES OUTPUT

CAPTURES holds files such as `en-US-iphone-edit.png`, which script/store_gallery.sh
makes. The headings come from Packaging/Gallery, one file for each language.
"""
import json
from argparse import ArgumentParser
from itertools import pairwise
from pathlib import Path

from PIL import Image, ImageCms, ImageColor, ImageDraw, ImageFilter, ImageFont

GALLERY = Path(__file__).resolve().parent.parent / "Packaging/Gallery"
PALETTES = {
    "sea": ("#f0faf9", "#a8d5cc", "#143b3a"),
    "ink": ("#29283f", "#465273", "#f4f5ff"),
    "sand": ("#f7eee2", "#e6c7a6", "#402d23"),
    "sky": ("#eef3fb", "#b3c8ea", "#1c2f52"),
}
CARDS = (("edit", "sea"), ("outline", "sand"), ("diagrams", "ink"), ("source", "sky"))
# The capture runs off the bottom edge of its card. `status_bar` is the part of
# the capture above the app, which shows the date in the language of the device.
LAYOUTS = {
    "mac": dict(size=(2560, 1600), font=112, heading=100, top=288, inset=130, radius=34, lines=1, status_bar=0),
    "iphone": dict(size=(1206, 2622), font=112, heading=130, top=476, inset=72, radius=92, lines=2, status_bar=0),
    "ipad": dict(size=(2752, 2064), font=146, heading=128, top=552, inset=60, radius=44, lines=2, status_bar=46),
}


def heading_font(language, size):
    if language.startswith("zh"):
        # The system downloads PingFang; the older face is part of every Mac.
        assets = Path("/System/Library/AssetsV2/com_apple_MobileAsset_Font8")
        for font in sorted(assets.glob("*/AssetData/PingFang.ttc")):
            for index in range(64):
                try:
                    face = ImageFont.truetype(str(font), size, index=index)
                except OSError:
                    break
                if face.getname() == ("PingFang SC", "Semibold"):
                    return face
        return ImageFont.truetype("/System/Library/Fonts/Hiragino Sans GB.ttc", size, index=2)
    return ImageFont.truetype("/System/Library/Fonts/Avenir Next.ttc", size)


def on_one_line(heading):
    """Join the lines. Chinese needs a space only beside a Latin word."""
    lines = heading.splitlines()
    text = lines[0]
    for before, after in pairwise(lines):
        text += (" " if before[-1].isascii() or after[0].isascii() else "") + after
    return text


def background(size, start, end):
    width, height = size
    start, end = ImageColor.getrgb(start), ImageColor.getrgb(end)
    gradient = Image.new("RGB", (1, height))
    gradient.putdata([
        tuple(round(a + (b - a) * row / (height - 1)) for a, b in zip(start, end))
        for row in range(height)
    ])
    return gradient.resize((width, height))


def draw_capture(canvas, capture, left, top, width, radius):
    screen = capture.resize((width, round(capture.height * width / capture.width)), Image.Resampling.LANCZOS)
    if top + screen.height < canvas.height:
        raise SystemExit(f"The capture ends {canvas.height - top - screen.height} pixels above the edge of its card.")
    mask = Image.new("L", screen.size)
    corners = (0, 0, screen.width - 1, screen.height + radius)
    ImageDraw.Draw(mask).rounded_rectangle(corners, radius=radius, fill=255)
    shadow = Image.new("L", canvas.size)
    shadow.paste(110, (left, top + 24, left + screen.width, top + screen.height + 24), mask)
    canvas.paste("#162124", (0, 0, canvas.width, canvas.height), shadow.filter(ImageFilter.GaussianBlur(33)))
    canvas.paste(screen, (left, top), mask)
    ImageDraw.Draw(canvas).rounded_rectangle(
        (left, top, left + screen.width - 1, top + screen.height + radius), radius=radius, outline="#778080", width=2
    )


def render_card(capture_file, language, device, heading, palette, target):
    layout = LAYOUTS[device]
    width, _ = layout["size"]
    start, end, text = PALETTES[palette]
    canvas = background(layout["size"], start, end)
    draw = ImageDraw.Draw(canvas)
    font = heading_font(language, layout["font"])
    lines = [on_one_line(heading)] if layout["lines"] == 1 else heading.splitlines()
    if len(lines) > layout["lines"]:
        raise SystemExit(f"{language} {device}: the heading has more than {layout['lines']} lines.")
    for index, line in enumerate(lines):
        if draw.textlength(line, font=font) > width - 2 * layout["inset"]:
            raise SystemExit(f"{language} {device}: the heading is too wide: {line}")
        baseline = layout["heading"] + layout["font"] + index * round(layout["font"] * 1.16)
        draw.text((width // 2, baseline), line, font=font, fill=text, anchor="ms")
    with Image.open(capture_file) as image:
        capture = image.convert("RGB")
    if device == "ipad" and capture.height > capture.width:
        # A simulator in landscape still saves its picture in portrait.
        capture = capture.rotate(90, expand=True)
    capture = capture.crop((0, layout["status_bar"], capture.width, capture.height))
    draw_capture(
        canvas, capture, layout["inset"], layout["top"], width - 2 * layout["inset"], layout["radius"]
    )
    target.parent.mkdir(parents=True, exist_ok=True)
    profile = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    canvas.save(target, quality=90, subsampling=0, optimize=True, icc_profile=profile)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    for description in sorted(GALLERY.glob("*.json")):
        language = description.stem
        headings = json.loads(description.read_text(encoding="utf-8"))["headings"]
        for device in LAYOUTS:
            number = 0
            for card, palette in CARDS:
                capture = args.captures / f"{language}-{device}-{card}.png"
                if card == "source" and device != "mac":
                    continue
                number += 1
                target = args.output / language / device / f"{number:02}-{card}.jpg"
                render_card(capture, language, device, headings[card], palette, target)


if __name__ == "__main__":
    main()
