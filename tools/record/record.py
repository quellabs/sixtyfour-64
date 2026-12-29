"""Records a clip of the built system in VICE, as an animated GIF or PNG.

    python tools\\record\\record.py sokoban           build\\sokoban.gif, 25 fps
    python tools\\record\\record.py sokoban --png     build\\sokoban.png, 50 fps

Needs Pillow (pip install pillow) and VICE, found as run.ps1 does, and what
build.ps1 made. A clip is a file in clips: play(vice) does it, with what
Vice (vice.py) offers, and WITHOUT names files to delete from the copy of
the disk first.
"""
import sys

sys.dont_write_bytecode = True

import argparse
import importlib
from collections import Counter
from pathlib import Path

from PIL import Image

from vice import BUILD, ClipError, Vice

FRAME_MS = 20                   # PAL: 50 a second
BORDER = 8                      # kept round the screen
LAST_MS = 1500                  # the last picture stays longer


def screen_box(picture):
    """Where the screen is, by the menu bar: 320 pixels of one colour at
    its top, that the border does not have."""
    (width, height), pixels = picture
    border = pixels[width * (height // 2)]
    for y in range(height // 4):
        row = pixels[y * width:(y + 1) * width]
        color, count = Counter(row).most_common(1)[0]
        if color != border and count >= 300:
            x = row.index(color)
            box = (x - BORDER, y - BORDER, x + 320 + BORDER, y + 200 + BORDER)
            if box[0] >= 0 and box[1] >= 0 and box[2] <= width and box[3] <= height:
                return box
    return None


def save(frames, palette, path, step, scale):
    # The desktop's border has the bar's colour; an application's does not.
    box = next(filter(None, map(screen_box, reversed(frames))), None)
    if not box:
        raise ClipError('no picture shows where the screen is')
    images, times, last = [], [], None
    for size, pixels in frames[::step]:
        if pixels == last:
            times[-1] += step * FRAME_MS
            continue
        last = pixels
        image = Image.frombytes('P', size, pixels).crop(box)
        image = image.resize((image.width * scale, image.height * scale), Image.NEAREST)
        image.putpalette(palette)
        images.append(image)
        times.append(step * FRAME_MS)
    times[-1] += LAST_MS
    images[0].save(path, save_all=True, append_images=images[1:],
                   duration=times, loop=0)
    print(f'{path}: {sum(times) / 1000:.1f} s, {images[0].width} by '
          f'{images[0].height}, {path.stat().st_size // 1024} KB')


def main():
    clips = sorted(p.stem for p in (Path(__file__).parent / 'clips').glob('*.py'))
    parser = argparse.ArgumentParser(description='Records a clip of the built system in VICE.')
    parser.add_argument('clip', choices=clips)
    parser.add_argument('--png', action='store_true',
                        help='an animated PNG with every frame, 50 a second')
    parser.add_argument('--scale', type=int, default=2, help='times its size (2)')
    parser.add_argument('-o', '--output', type=Path, help='the file (build\\<clip>.gif)')
    options = parser.parse_args()
    if options.scale < 1:
        parser.error('--scale is 1 or more')
    kind = '.png' if options.png else '.gif'
    path = options.output or BUILD / (options.clip + kind)
    if path.suffix.lower() != kind:
        parser.error(f'the file is a {kind}')

    clip = importlib.import_module('clips.' + options.clip)
    try:
        with Vice(getattr(clip, 'WITHOUT', ())) as vice:
            clip.play(vice)
            palette = vice.palette()
        save(vice.frames, palette, path, 1 if options.png else 2, options.scale)
    except (ClipError, OSError) as error:
        sys.exit(f'record: {error}')


if __name__ == '__main__':
    main()
