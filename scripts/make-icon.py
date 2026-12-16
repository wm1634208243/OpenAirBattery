#!/usr/bin/env python3
"""Renders the OpenAirBattery app icon: a dark blue frosted glass tile with the lightning
bolt of the original AirBattery icon (requires Pillow and numpy).

Usage: scripts/make-icon.py [OUTPUT_DIR]
Without an argument the PNGs are written into the app icon asset catalog.
With an argument, a _preview.png on light and dark backgrounds is written too.

The bolt outline in scripts/icon-bolt-mask.png is traced from the AirBattery
icon by lihaoyun6 (AGPL-3.0).
"""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 4                               # supersampling factor, the master is rendered at 4096 px
U = 1024 * S
ASSET = "AirBattery/Assets.xcassets/AppIcon.appiconset"
HERE = os.path.dirname(os.path.abspath(__file__))
FILES = ["icon_16x16.png", "icon_16x16@2x.png", "icon_32x32.png", "icon_32x32@2x.png", "icon_128x128.png",
         "icon_128x128@2x.png", "icon_256x256.png", "icon_256x256@2x.png", "icon_512x512.png", "icon_512x512@2x.png"]
SIZES = [16, 32, 32, 64, 128, 256, 256, 512, 512, 1024]
BODY = (100, 84, 924, 910)          # icon body on a 1024 pt grid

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

def gradient(size, stops):
    """Per-pixel gradient computed at low resolution and upscaled. stops: [(t, (r,g,b,a)), ...]"""
    w = 256
    arr = np.zeros((w, w, 4), dtype=np.uint8)
    ys, xs = np.mgrid[0:w, 0:w]
    t = (xs + ys) / (2 * w - 2)
    for c in range(4):
        chan = np.zeros((w, w))
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            sel = (t >= t0) & (t <= t1)
            f = (t[sel] - t0) / max(t1 - t0, 1e-6)
            chan[sel] = c0[c] + (c1[c] - c0[c]) * f
        arr[..., c] = np.clip(chan, 0, 255)
    return Image.fromarray(arr, "RGBA").resize(size, Image.BICUBIC)

def vertical_alpha(size, top, bottom):
    w = 16
    arr = np.zeros((w, w), dtype=np.uint8)
    for y in range(w):
        arr[y, :] = round(top + (bottom - top) * y / (w - 1))
    return Image.fromarray(arr).resize(size, Image.BICUBIC)

def clipped(layer, mask):
    """Apply mask to a layer's alpha."""
    a = Image.composite(layer.getchannel("A"), Image.new("L", layer.size, 0), mask)
    out = layer.copy(); out.putalpha(a); return out

def body_mask(size, box):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).polygon(squircle(box), fill=255)
    return m

def ring_mask(size, box, width):
    """Band of `width` along the edge of the squircle; drawn as the difference of two filled
    shapes because a stroked outline leaves stair-step artefacts on the diagonal parts."""
    outer = body_mask(size, box)
    inner = body_mask(size, (box[0] + width, box[1] + width, box[2] - width, box[3] - width))
    return Image.fromarray(np.clip(np.asarray(outer).astype(int) - np.asarray(inner).astype(int), 0, 255).astype("uint8"))

def render(px):
    k = px / 1024
    img = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    body = [v * k for v in BODY]
    mask = body_mask((px, px), body)

    # drop shadow under the glass tile
    sh = Image.new("L", (px, px), 0); sh.paste(mask, (0, int(18 * k)))
    sh = sh.filter(ImageFilter.GaussianBlur(26 * k))
    shadow = Image.new("RGBA", (px, px), (0, 0, 0, 0)); shadow.putalpha(sh.point(lambda v: int(v * 0.36)))
    img.alpha_composite(shadow)

    # frosted green glass: light at the top, saturated towards the bottom, never fully opaque
    tint = gradient((px, px), [(0.0, (86, 126, 205, 215)), (0.5, (36, 86, 176, 225)), (1.0, (10, 48, 128, 238))])
    img.alpha_composite(clipped(tint, mask))

    # soft light falling in from the upper left
    glow = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((60 * k, -140 * k, 760 * k, 560 * k), fill=(255, 255, 255, 60))
    img.alpha_composite(clipped(glow.filter(ImageFilter.GaussianBlur(70 * k)), mask))

    # rim: bright edge on top, shaded edge and a thin dark outline at the bottom
    rim = ring_mask((px, px), body, max(1, int(6 * k)))
    hi = Image.new("RGBA", (px, px), (255, 255, 255, 0))
    hi.putalpha(Image.composite(vertical_alpha((px, px), 235, 30), Image.new("L", (px, px), 0), rim))
    img.alpha_composite(hi)

    wide = ring_mask((px, px), (body[0] + 8 * k, body[1] + 8 * k, body[2] - 8 * k, body[3] - 8 * k), max(1, int(18 * k)))
    shade = Image.new("RGBA", (px, px), (0, 18, 48, 0))
    shade.putalpha(Image.composite(vertical_alpha((px, px), 0, 80), Image.new("L", (px, px), 0), wide.filter(ImageFilter.GaussianBlur(5 * k))))
    img.alpha_composite(shade)

    outline = ring_mask((px, px), body, max(1, int(2 * k)))
    line = Image.new("RGBA", (px, px), (0, 14, 40, 0))
    line.putalpha(Image.composite(vertical_alpha((px, px), 0, 70), Image.new("L", (px, px), 0), outline))
    img.alpha_composite(line)

    # specular glint on the upper left edge
    glint = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    ImageDraw.Draw(glint).ellipse((-60 * k, -150 * k, 520 * k, 330 * k), fill=(255, 255, 255, 190))
    ring = ring_mask((px, px), body, int(46 * k))
    glint = clipped(glint.filter(ImageFilter.GaussianBlur(22 * k)), ring)
    img.alpha_composite(glint)

    # lightning bolt, same size and position as in the original icon
    bolt_src = Image.open(os.path.join(HERE, "icon-bolt-mask.png")).convert("L")
    scale = 824 / 844 * k
    bw = round(bolt_src.size[0] * scale)
    bolt = bolt_src.resize((bw, bw), Image.LANCZOS)
    bx, by = round(512 * k - bw / 2), round(498 * k - bw / 2)
    bolt_mask = Image.new("L", (px, px), 0); bolt_mask.paste(bolt, (bx, by))

    bsh = Image.new("L", (px, px), 0); bsh.paste(bolt_mask, (int(6 * k), int(16 * k)))
    bshadow = Image.new("RGBA", (px, px), (0, 18, 48, 0))
    bshadow.putalpha(bsh.filter(ImageFilter.GaussianBlur(16 * k)).point(lambda v: int(v * 0.45)))
    img.alpha_composite(bshadow)

    fill = gradient((px, px), [(0.0, (253, 254, 255, 250)), (1.0, (212, 231, 252, 250))])
    img.alpha_composite(clipped(fill, bolt_mask))

    gloss = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    ImageDraw.Draw(gloss).rectangle((0, by, px, by + bw * 0.42), fill=(255, 255, 255, 150))
    img.alpha_composite(clipped(gloss.filter(ImageFilter.GaussianBlur(18 * k)), bolt_mask))

    return img

def main():
    out = sys.argv[1] if len(sys.argv) > 1 else ASSET
    os.makedirs(out, exist_ok=True)
    master = render(U)
    for name, size in zip(FILES, SIZES):
        master.resize((size, size), Image.LANCZOS).save(os.path.join(out, name))
    if len(sys.argv) > 1:
        canvas = Image.new("RGBA", (1040, 520), (0, 0, 0, 0))
        light = Image.new("RGBA", (520, 520), (236, 238, 242, 255)); dark = Image.new("RGBA", (520, 520), (28, 30, 36, 255))
        icon = master.resize((512, 512), Image.LANCZOS)
        light.alpha_composite(icon, (4, 4)); dark.alpha_composite(icon, (4, 4))
        canvas.paste(light, (0, 0)); canvas.paste(dark, (520, 0)); canvas.save(os.path.join(out, "_preview.png"))
    print("icons written to", out)

if __name__ == "__main__":
    main()
