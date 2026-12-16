#!/usr/bin/env python3
"""Compare a 688×688 reference with the matching 2× production-view fixture.

Pillow is required. The supplied screenshot is not stored in the repository.
Foreground masks isolate shape and placement from host wallpaper and tint.
The resulting IoU measures thresholded geometry, not full-color pixel parity.
"""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFont

REGIONS = [
    ('mac-name', (98, 38, 320, 80)),
    ('airpods-name', (98, 150, 247, 196)),
    ('keyboard-name', (98, 266, 301, 310)),
    ('mouse-name', (98, 380, 365, 423)),
    ('80-percent', (530, 38, 598, 80)),
    ('100-percent', (530, 266, 598, 310)),
    ('mac-icon', (24, 38, 78, 80)),
    ('airpod-icon', (30, 150, 70, 196)),
    ('keyboard-icon', (24, 266, 78, 310)),
    ('mouse-icon', (30, 380, 70, 423)),
    ('left-badge', (248, 154, 277, 190)),
    ('80-fill', (610, 50, 640, 64)),
    ('100-fill', (610, 280, 643, 293)),
]


def foreground(image, reference=False, fill=False):
    threshold = 180 if fill else 125
    pixels = [255 if r > threshold and (not reference or b - r < 60) else 0
              for r, g, b in image.convert('RGB').getdata()]
    mask = Image.new('L', image.size)
    mask.putdata(pixels)
    return mask


def compare(reference, render):
    rows = []
    intersection_total = union_total = 0
    reference_canvas = Image.new('L', reference.size)
    render_canvas = Image.new('L', reference.size)
    for name, box in REGIONS:
        left = foreground(reference.crop(box), reference=True, fill='fill' in name)
        right = foreground(render.crop(box), fill='fill' in name)
        intersection = sum(value != 0 for value in ImageChops.darker(left, right).getdata())
        union = sum(value != 0 for value in ImageChops.lighter(left, right).getdata())
        intersection_total += intersection
        union_total += union
        reference_canvas.paste(left, box[:2])
        render_canvas.paste(right, box[:2])
        left_box, right_box = left.getbbox(), right.getbbox()
        delta = [b - a for a, b in zip(left_box, right_box)] if left_box and right_box else None
        rows.append(dict(region=name, foreground_iou=round(intersection / union, 4) if union else 1,
                         reference_bounds=left_box, render_bounds=right_box, bounds_delta_pixels=delta))
    return dict(foreground_iou=round(intersection_total / union_total, 4) if union_total else 1, regions=rows), reference_canvas, render_canvas


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', type=Path, required=True)
    parser.add_argument('--render', type=Path, required=True)
    parser.add_argument('--before', type=Path)
    parser.add_argument('--output', type=Path, default=Path('build/pixel-alignment/comparison'))
    args = parser.parse_args()
    reference = Image.open(args.reference).convert('RGB')
    render = Image.open(args.render).convert('RGB')
    if reference.size != (688, 688) or render.size != reference.size:
        parser.error('Both images must be 688×688. Scaling would invalidate pixel measurements.')
    args.output.mkdir(parents=True, exist_ok=True)
    metrics, ref_mask, new_mask = compare(reference, render)
    metrics['method'] = 'Fixed-coordinate, thresholded foreground IoU. Wallpaper, tint and materials are excluded.'
    metrics['reference'] = str(args.reference)
    metrics['render'] = str(args.render)
    if args.before:
        before = Image.open(args.before).convert('RGB')
        if before.size != reference.size:
            parser.error('The before image must also be 688×688.')
        metrics['before'], _, _ = compare(reference, before)
    font = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 20)
    canvas = Image.new('RGB', (1392, 736), '#171719')
    canvas.paste(reference, (0, 48))
    canvas.paste(render, (704, 48))
    draw = ImageDraw.Draw(canvas)
    draw.text((16, 13), 'Apple Batteries - supplied screenshot', font=font, fill='#eeeeee')
    draw.text((720, 13), 'OpenAirBattery - standalone render', font=font, fill='#eeeeee')
    canvas.save(args.output / 'side-by-side.png')
    # Shared pixels are white, reference-only pixels magenta, render-only pixels cyan.
    overlay = Image.new('RGB', reference.size)
    overlay.putdata([(255 if a else 0, 255 if b else 0, 255 if a or b else 0)
                     for a, b in zip(ref_mask.getdata(), new_mask.getdata())])
    overlay.save(args.output / 'foreground-overlay.png')
    difference = ImageChops.difference(ref_mask, new_mask)
    difference.save(args.output / 'foreground-difference.png')
    (args.output / 'metrics.json').write_text(json.dumps(metrics, indent=2) + '\n')
    print(json.dumps(metrics, indent=2))


if __name__ == '__main__':
    main()
