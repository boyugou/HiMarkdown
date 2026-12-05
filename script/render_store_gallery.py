"""Compose App Store cards around real Hi Markdown captures.

Run with: uv run --with pillow python script/render_store_gallery.py INPUT OUTPUT
"""
from argparse import ArgumentParser
from pathlib import Path

from PIL import Image, ImageCms, ImageColor, ImageDraw, ImageFilter, ImageFont, ImageOps

HEADING_FONT = "/System/Library/Fonts/Avenir Next.ttc"
PALETTES = {
    "sea": ("#f0faf9", "#a8d5cc", "#143b3a"),
    "ink": ("#29283f", "#465273", "#f4f5ff"),
    "sand": ("#f7eee2", "#e6c7a6", "#402d23"),
}
CARDS = (
    ("mac", "01-edit", "Edit the formatted page", "mac-table-editing.png", "sea"),
    ("mac", "02-outline", "Find your place in a long draft", "mac-outline.jpg", "ink"),
    ("mac", "03-source", "See the Markdown source", "mac-source.jpg", "sand"),
    ("iphone", "01-edit", "Edit right on\nthe page", "iphone-edit.png", "sea"),
    ("iphone", "02-outline", "Jump to\nany heading", "iphone-outline.jpg", "ink"),
    ("ipad", "01-edit", "Edit the\nformatted page", "ipad-edit.png", "sea"),
    ("ipad", "02-diagrams", "See your\ndiagrams inline", "ipad-diagrams.png", "ink"),
)
SIZES = {"mac": (2560, 1600), "iphone": (1206, 2622), "ipad": (2064, 2752)}


def background(size, start, end):
    width, height = size
    start = ImageColor.getrgb(start)
    end = ImageColor.getrgb(end)
    gradient = Image.new("RGB", (1, height))
    gradient.putdata([
        tuple(round(a + (b - a) * row / (height - 1)) for a, b in zip(start, end))
        for row in range(height)
    ])
    return gradient.resize((width, height))


def draw_capture(canvas, capture, frame, radius):
    screen = ImageOps.contain(capture.convert("RGB"), (frame[2], frame[3]), Image.Resampling.LANCZOS)
    x = frame[0] + (frame[2] - screen.width) // 2
    y = frame[1] + (frame[3] - screen.height) // 2
    mask = Image.new("L", screen.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, screen.width - 1, screen.height - 1), radius=radius, fill=255)

    shadow = Image.new("L", canvas.size)
    shadow.paste(110, (x, y + 24, x + screen.width, y + screen.height + 24), mask)
    canvas.paste("#162124", (0, 0, canvas.width, canvas.height), shadow.filter(ImageFilter.GaussianBlur(33)))
    canvas.paste(screen, (x, y), mask)
    ImageDraw.Draw(canvas).rounded_rectangle(
        (x, y, x + screen.width - 1, y + screen.height - 1), radius=radius, outline="#778080", width=2
    )


def render_card(device, key, heading, source, palette, inputs, output):
    width, height = SIZES[device]
    start, end, text = PALETTES[palette]
    canvas = background((width, height), start, end)
    draw = ImageDraw.Draw(canvas)
    font_size = {"mac": 115, "iphone": 104, "ipad": 144}[device]
    font = ImageFont.truetype(HEADING_FONT, font_size)
    heading_top = 89 if device == "mac" else 112
    for index, line in enumerate(heading.splitlines()):
        draw.text((width // 2, heading_top + index * font_size), line, font=font, fill=text, anchor="mt")
    source_path = inputs / source
    with Image.open(source_path) as capture:
        # The large editor capture ends on the next heading. Keep the complete
        # table and its toolbar together in the opening card.
        if key == "01-edit" and device == "mac":
            capture = capture.crop((0, 0, capture.width, round(capture.height * .87)))
        top = {"mac": 295, "iphone": 395, "ipad": 510}[device]
        inset = {"mac": 100, "iphone": 60, "ipad": 93}[device]
        frame = (inset, top, width - 2 * inset, height - top - inset)
        draw_capture(canvas, capture, frame, 34 if device == "mac" else 58)
    folder = output / device
    folder.mkdir(parents=True, exist_ok=True)
    profile = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    canvas.save(folder / f"{key}.jpg", quality=94, subsampling=0, optimize=True, icc_profile=profile)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--device", choices=SIZES)
    args = parser.parse_args()
    for card in CARDS:
        if args.device is None or card[0] == args.device:
            render_card(*card, args.inputs, args.output)


if __name__ == "__main__":
    main()
