#!/usr/bin/env python3
"""Draws the app icon: a phone in front of a window. Needs Pillow. Run it only to change the icon."""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 2048  # drawn large, then scaled down


def gradient(top, bottom):
    column = Image.new("RGB", (1, S))
    for y in range(S):
        t = y / S
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return column.resize((S, S)).convert("RGBA")


def rounded(box, radius):
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius, fill=255)
    return mask


def draw():
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    pad = round(S * 0.098)
    body = rounded((pad, pad, S - pad, S - pad), round(S * 0.18))
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow.putalpha(body.point(lambda v: v * 90 // 255))
    out.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(S * 0.012)), (0, round(S * 0.010)))
    out.paste(gradient((38, 58, 104), (18, 27, 50)), (0, 0), body)

    d = ImageDraw.Draw(out)
    # The Mac window behind.
    x0, y0, x1, y1 = (round(S * v) for v in (0.335, 0.285, 0.775, 0.640))
    d.rounded_rectangle((x0, y0, x1, y1), round(S * 0.040), fill=(127, 176, 255))
    d.rounded_rectangle((x0 + S * 0.020, y0 + S * 0.078, x1 - S * 0.020, y1 - S * 0.020), round(S * 0.022), fill=(27, 41, 76))
    for i in range(3):
        cx, cy, r = x0 + S * (0.255 + i * 0.045), y0 + S * 0.039, S * 0.0125
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(27, 41, 76))
    # The phone in front, with a gap around it so that it stays distinct at small sizes.
    px0, py0, px1, py1 = (round(S * v) for v in (0.235, 0.345, 0.485, 0.755))
    g = round(S * 0.022)
    gap = rounded((px0 - g, py0 - g, px1 + g, py1 + g), round(S * 0.066))
    out.paste(gradient((38, 58, 104), (18, 27, 50)), (0, 0), gap)
    d.rounded_rectangle((px0, py0, px1, py1), round(S * 0.048), fill=(255, 200, 87))
    d.rounded_rectangle((px0 + S * 0.080, py1 - S * 0.042, px1 - S * 0.080, py1 - S * 0.027), round(S * 0.008), fill=(23, 35, 63))
    return out


if __name__ == "__main__":
    icon = draw()
    folder = sys.argv[1] if len(sys.argv) > 1 else "Resources"
    icon.resize((1024, 1024), Image.LANCZOS).save(f"{folder}/AppIcon.icns")
    if len(sys.argv) > 2:
        sheet = Image.new("RGBA", (760, 300), (236, 238, 242, 255))
        x = 20
        for n in (256, 128, 64, 32, 16):
            sheet.alpha_composite(icon.resize((n, n), Image.LANCZOS), (x, 20))
            x += n + 30
        sheet.save(sys.argv[2])
