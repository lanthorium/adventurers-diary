"""Reshape the original sewn parchment atlas, retaining its painted fibers."""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


# Insets measured in texels of the 2048 x 1024 original spread. Each profile
# follows one edge of the whole atlas, with the fold at x = 0.5.
LEFT = ((0, 25), (.07, 16), (.17, 4), (.28, 8), (.42, 13),
        (.55, 5), (.67, 2), (.79, 11), (.90, 14), (1, 29))
RIGHT = ((0, 21), (.09, 10), (.23, 13), (.36, 5), (.47, 2),
         (.62, 11), (.76, 12), (.87, 4), (.95, 12), (1, 25))
HEAD = ((0, 19), (.06, 12), (.16, 3), (.26, 10), (.37, 6), (.45, 0),
        (.55, 0), (.65, 7), (.74, 4), (.86, 2), (.95, 12), (1, 18))
FOOT = ((0, 24), (.08, 10), (.18, 7), (.28, 13), (.44, 0),
        (.58, 0), (.70, 9), (.81, 3), (.91, 7), (1, 22))


def ease(t):
    t = min(1, max(0, t))
    return t * t * (3 - 2 * t)


def profile(at, points):
    for (left, start), (right, end) in zip(points, points[1:]):
        if at <= right:
            return start + (end - start) * ease((at - left) / (right - left))
    return points[-1][1]


def shape(source):
    width, height = source.size
    if (width, height) != (2048, 1024):
        raise ValueError("expected the original 2048 x 1024 stitched spread")

    def sample(x, y):
        u, v = x / width, y / height
        left = (1 - ease((x - 16) / 88)) * profile(v, LEFT)
        right = (1 - ease((width - x - 16) / 88)) * profile(v, RIGHT)
        head = (1 - ease((y - 8) / 64)) * profile(u, HEAD)
        foot = (1 - ease((height - y - 8) / 64)) * profile(u, FOOT)
        return x - left + right, y - head + foot

    # The inverse mesh is the identity outside the narrow edge bands.
    # It leaves the reading field and sewn gutter at their original texels.
    step = 16
    grid = [[sample(x, y) for x in range(0, width + 1, step)]
            for y in range(0, height + 1, step)]
    mesh = []
    changed = Image.new("1", source.size)
    mask = ImageDraw.Draw(changed)
    for j in range(height // step):
        for i in range(width // step):
            x, y = i * step, j * step
            right, bottom = x + step, y + step
            corners = grid[j][i] + grid[j + 1][i] + grid[j + 1][i + 1] + grid[j][i + 1]
            if corners != (x, y, x, bottom, right, bottom, right, y):
                mesh.append(((x, y, right, bottom), corners))
                mask.rectangle((x, y, right - 1, bottom - 1), fill=1)
    original = source.convert("RGBA")
    warped = original.transform(source.size, Image.Transform.MESH, mesh, Image.Resampling.BICUBIC)
    return Image.composite(warped, original, changed)


def contact_shadow(spread):
    # At design size the two leaves have different widths. Bake the blur
    # in panel units so it falls away by the same amount on each edge.
    leaf_widths, height = (362, 510), 568
    padding = 16  # UI/Style/Cover.lua
    alpha = spread.getchannel("A")
    half = alpha.width // 2
    padded = Image.new("L", (sum(leaf_widths) + 2 * padding, height + 2 * padding))
    x = padding + 1
    for side, width in enumerate(leaf_widths):
        leaf = alpha.crop((side * half, 0, (side + 1) * half, alpha.height))
        padded.paste(leaf.resize((width, height), Image.Resampling.LANCZOS), (x, padding + 2))
        x += width

    shadow = Image.new("RGBA", (512, 256))
    shadow.putalpha(padded.filter(ImageFilter.GaussianBlur(3.5)).resize(shadow.size, Image.Resampling.LANCZOS))
    return shadow


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="original unwarped parchment.tga")
    parser.add_argument("output", type=Path, help="destination parchment.tga")
    parser.add_argument("--contact-shadow", type=Path, help="destination for the soft paper shadow texture")
    args = parser.parse_args()
    paths = [args.source, args.output]
    if args.contact_shadow:
        paths.append(args.contact_shadow)
    if len({path.resolve() for path in paths}) != len(paths):
        parser.error("the source, parchment, and shadow paths must be distinct")
    with Image.open(args.source) as original:
        spread = shape(original)
        spread.save(args.output, orientation=1)
    if args.contact_shadow:
        contact_shadow(spread).save(args.contact_shadow, orientation=1)
