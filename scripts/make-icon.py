#!/usr/bin/env python3
"""Renders the OpenAirBattery app icon (requires Pillow).

Usage: scripts/make-icon.py [OUTPUT_DIR]
Without an argument the PNGs are written into the app icon asset catalog.
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageFilter

S = 4                 # supersampling factor, the master is rendered at 4096 px
U = 1024 * S          # canvas size in pixels
ASSET = "AirBattery/Assets.xcassets/AppIcon.appiconset"
SIZES = [16, 32, 32, 64, 128, 256, 256, 512, 512, 1024]

def squircle(box, n=5.0, steps=2400):
    """Points of a superellipse approximating the macOS icon shape."""
    x0, y0, x1, y1 = box
    a, b = (x1 - x0) / 2, (y1 - y0) / 2
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        pts.append((cx + a * math.copysign(abs(c) ** (2 / n), c),
                    cy + b * math.copysign(abs(s) ** (2 / n), s)))
    return pts

def gradient(size, c0, c1, diagonal=True):
    """Small per-pixel gradient, upscaled smoothly."""
    w = 256
    img = Image.new("RGB", (w, w))
    px = img.load()
    for y in range(w):
        for x in range(w):
            t = ((x + y) / (2 * w - 2)) if diagonal else (y / (w - 1))
            px[x, y] = tuple(round(c0[i] + (c1[i] - c0[i]) * t) for i in range(3))
    return img.resize(size, Image.BICUBIC)

def vertical_alpha(size, top, bottom):
    w = 16
    img = Image.new("L", (w, w))
    px = img.load()
    for y in range(w):
        v = round(top + (bottom - top) * y / (w - 1))
        for x in range(w): px[x, y] = v
    return img.resize(size, Image.BICUBIC)

def render(px):
    """Render the icon at px*px and return an RGBA image."""
    k = px / 1024          # all coordinates below are given on a 1024 pt grid
    img = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    body = (100 * k, 86 * k, 924 * k, 910 * k)

    # drop shadow under the icon body
    mask = Image.new("L", (px, px), 0)
    ImageDraw.Draw(mask).polygon(squircle(body), fill=255)
    shadow = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    s_mask = Image.new("L", (px, px), 0)
    s_mask.paste(mask, (0, int(18 * k)))
    s_mask = s_mask.filter(ImageFilter.GaussianBlur(26 * k))
    shadow.putalpha(s_mask.point(lambda v: v * 0.38))
    img.alpha_composite(shadow)

    # deep blue -> teal gradient body
    grad = gradient((px, px), (24, 52, 128), (14, 168, 186)).convert("RGBA")
    img.paste(grad, (0, 0), mask)

    # glass lighting: soft highlight at the top, slight vignette at the bottom
    light = Image.new("RGBA", (px, px), (255, 255, 255, 0))
    light.putalpha(Image.composite(vertical_alpha((px, px), 110, 0), Image.new("L", (px, px), 0), mask))
    img.alpha_composite(light)
    dark = Image.new("RGBA", (px, px), (0, 0, 20, 0))
    dark.putalpha(Image.composite(vertical_alpha((px, px), 0, 70), Image.new("L", (px, px), 0), mask))
    img.alpha_composite(dark)

    # rim light along the upper edge
    rim = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    rim_mask = Image.new("L", (px, px), 0)
    d = ImageDraw.Draw(rim_mask)
    d.polygon(squircle(body), outline=255, width=max(1, int(5 * k)))
    rim.putalpha(Image.composite(vertical_alpha((px, px), 150, 20), Image.new("L", (px, px), 0), rim_mask))
    img.alpha_composite(rim)

    # battery glyph
    small = px <= 64 * 1
    bw, bh = 560 * k, 268 * k
    stroke = (86 if px <= 64 else 60 if px <= 128 else 34) * k
    radius = 76 * k
    x0 = (512 - 28) * k - bw / 2
    y0 = 498 * k - bh / 2
    x1, y1 = x0 + bw, y0 + bh
    g = ImageDraw.Draw(img)
    g.rounded_rectangle((x0, y0, x1, y1), radius=radius, outline=(255, 255, 255, 255), width=int(stroke))
    nub_w, nub_h = 36 * k, (150 if small else 116) * k
    g.rounded_rectangle((x1 - stroke * 0.4, 498 * k - nub_h / 2, x1 - stroke * 0.4 + nub_w, 498 * k + nub_h / 2),
                        radius=16 * k, fill=(255, 255, 255, 255))
    inset = stroke * 1.45
    fx0, fy0, fx1, fy1 = x0 + inset, y0 + inset, x1 - inset, y1 - inset
    fill_w = (fx1 - fx0) * 0.78
    fill_mask = Image.new("L", (px, px), 0)
    ImageDraw.Draw(fill_mask).rounded_rectangle((fx0, fy0, fx0 + fill_w, fy1), radius=radius - inset, fill=255)
    fill = gradient((px, px), (92, 226, 150), (34, 197, 94)).convert("RGBA")
    img.paste(fill, (0, 0), fill_mask)
    return img

def main():
    out = sys.argv[1] if len(sys.argv) > 1 else ASSET
    os.makedirs(out, exist_ok=True)
    master = render(U)
    files = ["icon_16x16.png", "icon_16x16@2x.png", "icon_32x32.png", "icon_32x32@2x.png", "icon_128x128.png",
             "icon_128x128@2x.png", "icon_256x256.png", "icon_256x256@2x.png", "icon_512x512.png", "icon_512x512@2x.png"]
    for name, size in zip(files, SIZES):
        master.resize((size, size), Image.LANCZOS).save(os.path.join(out, name))
    master.resize((512, 512), Image.LANCZOS).save(os.path.join(out, "_preview.png"))
    print("icons written to", out)

if __name__ == "__main__":
    main()
