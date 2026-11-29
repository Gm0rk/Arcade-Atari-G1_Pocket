#!/usr/bin/env python3
"""
make_images.py - the Pocket's platform pictures (and, if given, the core icon)

The Pocket shows each platform's picture (521 x 165) in the openFPGA list, and the
author's icon (36 x 36) with the core. Both are 16-bit monochrome, the brightness in
the first byte of each pixel (0xFF00 fully on), stored rotated 90 degrees
counter-clockwise, with no header (Analogue: "Graphical Asset Formats").

    make_images.py                               a picture for every platform in dist/games.json:
                                                 from the core's "marquee" picture if it is
                                                 there (dist/pitfight_marquee.png,
                                                 dist/hydra_marquee.png), else a text
                                                 placeholder with the game's name
    make_images.py --marquee atari_g1=pitfight.png   one platform from a given picture
    make_images.py --icon me.png                 dist/icon.bin from a picture
    make_images.py --show dist/platforms/_images/atari_g1.bin   write a .png of a .bin, to check

A marquee is scaled to 521 pixels wide and cut to 165 lines from --top (default: the
middle). Writes dist/platforms/_images/<platform>.bin. Needs Pillow (pip install pillow).

Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
"""
import argparse
import json
import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit('make_images.py needs Pillow: pip install pillow')

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PW, PH = 521, 165
FONTS = ['C:/Windows/Fonts/arialbd.ttf', '/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf',
         '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/Library/Fonts/Arial Bold.ttf',
         '/System/Library/Fonts/Supplemental/Arial Bold.ttf']


def to_bin(im):
    """A Pillow image (any mode, the final size) as the Pocket's .bin bytes."""
    g = im.convert('L').rotate(90, expand=True)     # counter-clockwise
    return bytes(b for v in g.tobytes() for b in (v, 0))


def from_bin(data, w, h):
    px = bytes(data[i] for i in range(0, len(data), 2))
    return Image.frombytes('L', (h, w), px).rotate(-90, expand=True)


def font(size):
    for f in FONTS:
        if os.path.isfile(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def text_picture(name, line2):
    """White text on black: the game's name as large as fits, a smaller line under it."""
    im = Image.new('L', (PW, PH), 0)
    d = ImageDraw.Draw(im)
    size = 96
    while size > 10:
        f = font(size)
        box = d.textbbox((0, 0), name.upper(), font=f)
        if box[2] - box[0] <= PW - 40 and box[3] - box[1] <= 80:
            break
        size -= 2
    box = d.textbbox((0, 0), name.upper(), font=f)
    w, h = box[2] - box[0], box[3] - box[1]
    d.text(((PW - w) // 2 - box[0], 28 - box[1] + (80 - h) // 2), name.upper(), font=f, fill=255)
    f2 = font(20)
    box = d.textbbox((0, 0), line2, font=f2)
    d.text(((PW - (box[2] - box[0])) // 2 - box[0], 128 - box[1]), line2, font=f2, fill=200)
    d.rectangle((6, 6, PW - 7, PH - 7), outline=120, width=2)
    return im


def marquee_picture(path, top=None):
    src = Image.open(path).convert('L')
    h = round(src.height * PW / src.width)
    src = src.resize((PW, h), Image.LANCZOS)
    if h < PH:
        im = Image.new('L', (PW, PH), 0)
        im.paste(src, (0, (PH - h) // 2))
        return im
    y = (h - PH) // 2 if top is None else max(0, min(top, h - PH))
    return src.crop((0, y, PW, y + PH))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--marquee', action='append', default=[], metavar='PLATFORM=PNG')
    ap.add_argument('--top', type=int, help='first line of the scaled marquee to keep (default: the middle)')
    ap.add_argument('--icon', metavar='PNG', help='make dist/icon.bin (36 x 36) from this picture')
    ap.add_argument('--show', metavar='BIN', help='write <BIN>.png from a platform picture or icon, and stop')
    a = ap.parse_args()

    if a.show:
        data = open(a.show, 'rb').read()
        w, h = (PW, PH) if len(data) == PW * PH * 2 else (36, 36)
        from_bin(data, w, h).save(a.show + '.png')
        print('wrote %s.png' % a.show)
        return

    with open(os.path.join(ROOT, 'dist', 'games.json'), encoding='utf-8') as f:
        table = json.load(f)
    given = dict(m.split('=', 1) for m in a.marquee)
    out_dir = os.path.join(ROOT, 'dist', 'platforms', '_images')
    os.makedirs(out_dir, exist_ok=True)
    for core in table['cores']:
        p = core['platform']
        if a.marquee and p not in given:
            continue
        src = given.get(p) or os.path.join(ROOT, core.get('marquee', 'dist/%s_marquee.png' % p))
        if os.path.isfile(src):
            im, how = marquee_picture(src, a.top), os.path.relpath(src, ROOT)
        else:
            im, how = text_picture(core['name'], '%s  %d' % (table['manufacturer'].upper(), core['year'])), 'text'
        with open(os.path.join(out_dir, p + '.bin'), 'wb') as f:
            f.write(to_bin(im))
        print('dist/platforms/_images/%s.bin: %s (%s)' % (p, core['name'], how))
    ph = os.path.join(out_dir, table['placeholder_image'])
    if not os.path.isfile(ph):
        with open(ph, 'wb') as f:
            f.write(to_bin(text_picture('Atari G1', 'ATARI GAMES  1990')))
        print('dist/platforms/_images/%s: the placeholder' % table['placeholder_image'])

    if a.icon:
        im = Image.open(a.icon).convert('L').resize((36, 36), Image.LANCZOS)
        with open(os.path.join(ROOT, 'dist', 'icon.bin'), 'wb') as f:
            f.write(to_bin(im))
        print('dist/icon.bin from %s' % a.icon)


if __name__ == '__main__':
    main()
