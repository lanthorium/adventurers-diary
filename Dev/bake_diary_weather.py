"""Bake Social Diary weather coats for the backing board and sewn parchment."""

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE = (1024, 512)
COVER_SIZE = (512, 256)
REVEAL_SIZE = (256, 256)
# Paper RGB offset, leather reflection RGB, and leather reflection opacity.
# The parchment is baked from the dry atlas. The translucent cover reflection
# sits over either faction's leather and lets its weave and fittings show.
MATERIALS = {
    "rain": ((-45, -52, -49), (80, 100, 122), .36),
    "frost": ((-34, 1, 52), (110, 135, 163), .29),
    "snow": ((-31, 19, 92), (151, 181, 212), .37),
    "sandstorm": ((25, -4, -52), (161, 103, 50), .36),
    "miscellaneous": ((-38, 4, 9), (108, 122, 112), .24),
}


def smoothstep(start, end, value):
    t = np.clip((value - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def read_texture(path, mode, size):
    with Image.open(path) as source:
        return np.asarray(source.convert(mode).resize(size, Image.Resampling.LANCZOS), dtype=float)


def linear_rgb(rgb):
    rgb = np.clip(rgb, 0, 255) / 255
    return np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)


def srgb(linear):
    return 255 * np.where(linear <= .0031308, 12.92 * linear, 1.055 * linear ** (1 / 2.4) - .055)


def coordinates(size):
    width, height = size
    y, x = np.mgrid[0:height, 0:width]
    return (x + .5) / width, (y + .5) / height


def edge_fields(alpha):
    """Distances from each pixel to the four sides of an opaque outline."""
    height, width = alpha.shape
    x, y = coordinates((width, height))
    solid = alpha > 128
    return (
        y - np.argmax(solid, axis=0) / height,
        (1 - np.argmax(solid[::-1], axis=0) / height) - y,
        x - np.argmax(solid, axis=1)[:, None] / width,
        (1 - np.argmax(solid[:, ::-1], axis=1)[:, None] / width) - x,
    )


def save_rgba(path, rgb, alpha, size=None, outline=None):
    pixels = np.dstack((rgb, alpha))
    image = Image.fromarray(np.rint(pixels).clip(0, 255).astype(np.uint8))
    if size:
        image = image.resize(size, Image.Resampling.LANCZOS)
    if outline is not None:
        image.putalpha(ImageChops.multiply(image.getchannel("A"), outline))
    image.save(path, orientation=1)


def save_mask(asset_dir, name, alpha):
    rgb = np.full((*alpha.shape, 3), 255)
    save_rgba(asset_dir / f"weather-{name}.tga", rgb, alpha * 255)


def bake_board_outline(asset_dir):
    # Trace the rounded leather shoulders in the journal's 928 × 624 grid.
    # Store the same silhouette for every faction, repair and neutral fallback.
    width, height = 928, 624
    supersample = 4
    mask = Image.new("L", (SIZE[0] * supersample, SIZE[1] * supersample))
    corners = ((20, 19), (16, 18), (18, 20), (20, 22))
    points = []
    for (rx, ry), (far_x, far_y), start in zip(
        corners, ((False, False), (True, False), (True, True), (False, True)), (180, 270, 0, 90)
    ):
        cx, cy = width - rx if far_x else rx, height - ry if far_y else ry
        for degrees in range(start, start + 91, 5):
            angle = math.radians(degrees)
            x = (cx + rx * math.cos(angle)) / width * mask.width
            y = (cy + ry * math.sin(angle)) / height * mask.height
            points.append((x, y))
    ImageDraw.Draw(mask).polygon(points, fill=255)
    mask = mask.resize(SIZE, Image.Resampling.BOX)
    art = Image.new("RGBA", SIZE, "white")
    art.putalpha(mask)
    art.save(asset_dir / "board-outline.tga", orientation=1)
    # Keep the lower-resolution cover weather texels just inside the edge;
    # bilinear sampling can otherwise show a fringe beyond the board.
    return mask.resize(COVER_SIZE, Image.Resampling.BOX).point(lambda alpha: 255 if alpha == 255 else 0)


def bake_reveals(asset_dir):
    x, y = coordinates(REVEAL_SIZE)
    damp = .63 + .11 * np.sin(15 * x + 9 * y) + .12 * np.sin(8 * y - 11 * x)
    save_mask(asset_dir, "reveal-rain", damp)

    snowline = .41 + .11 * np.sin(9 * x + 1.8) + .045 * np.sin(25 * x + 2.3)
    snow = .12 + .88 * (1 - smoothstep(snowline - .18, snowline + .21, y))
    save_mask(asset_dir, "reveal-snow", snow)

    # The reach samples the margins from all sides. A separate fixed mask
    # preserves each fern's anchor while the exposed part grows.
    outer = np.minimum(1.23 * np.minimum(x, 1 - x), np.minimum(y, 1 - y))
    frost = 1 - smoothstep(.028, .31, outer)
    save_mask(asset_dir, "reveal-frost", frost)

    front = .45 + .11 * np.sin(9 * y + .8) + .055 * np.sin(25 * y + 4 * x)
    furrows = .60 + .40 * (.5 + .5 * np.sin(105 * y + 6 * np.sin(10 * x) + 11 * x)) ** 1.8
    drift = 1 - smoothstep(front - .16, front + .22, x)
    sand = (.09 + .91 * drift) * furrows * (.58 + .42 * smoothstep(.25, .95, y))
    save_mask(asset_dir, "reveal-sandstorm", sand)

    # Three shallow lobes blend as the center expands. This is a general
    # cast for conditions that carry no specific material.
    clouds = (.58 * np.exp(-((x - .34) / .25) ** 2 - ((y - .45) / .21) ** 2)
              + .48 * np.exp(-((x - .67) / .29) ** 2 - ((y - .59) / .24) ** 2)
              + .36 * np.exp(-((x - .57) / .25) ** 2 - ((y - .26) / .22) ** 2))
    haze = .10 + .90 * np.clip(clouds, 0, 1)
    save_mask(asset_dir, "reveal-miscellaneous", haze)


def bake_frost_ferns(asset_dir):
    size = (512, 256)
    u, v = coordinates(size)
    edge = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v))
    crystals = .55 + .45 * np.random.default_rng(41).random(edge.shape)
    variations = .74 + .17 * np.sin(20 * u + 14 * v) + .09 * np.sin(72 * u - 38 * v)
    rime = .58 * (1 - smoothstep(.025, .145, edge)) * variations * crystals
    pattern = Image.fromarray(np.rint(255 * rime).astype(np.uint8))
    draw = ImageDraw.Draw(pattern)
    # Each fern grows from its own point on the rim, with a bent stem and
    # alternating slender offshoots. Coordinates refer to the full panel.
    roots = ((20, 15, 34, 72), (34, 21, 63, 34), (10, 88, 8, 40),
             (490, 16, 147, 78), (479, 23, 99, 48), (500, 85, 166, 40),
             (25, 227, -38, 56), (10, 176, -10, 49), (176, 247, -72, 38),
             (487, 232, -145, 72), (473, 244, -118, 36), (389, 13, 76, 32))
    for i, (x, y, bearing, length) in enumerate(roots):
        angle = math.radians(bearing)
        dx, dy = math.cos(angle), math.sin(angle)
        bend = length * (.16 if i % 2 == 0 else -.12)

        def stem(t):
            curve = bend * math.sin(t * 2.5)
            return x + dx * length * t - dy * curve, y + dy * length * t + dx * curve

        draw.line([stem(n / 20) for n in range(21)], fill=226, width=2)
        for n in range(2, 9):
            t = n / 10
            for side in (-1, 1):
                start = stem(t + (0.035 if side == 1 else 0))
                branch = angle + side * (.91 + .17 * math.sin(n + i))
                reach = length * (.50 - .43 * t)
                end = start[0] + math.cos(branch) * reach, start[1] + math.sin(branch) * reach
                draw.line((start, end), fill=215, width=2 if t < .5 else 1)
                fork = ((start[0] + end[0]) / 2, (start[1] + end[1]) / 2)
                tip = fork[0] + dx * reach * .41, fork[1] + dy * reach * .41
                draw.line((fork, tip), fill=167, width=1)
    save_mask(asset_dir, "frost-ferns", np.asarray(pattern.filter(ImageFilter.GaussianBlur(.36))) / 255)


def bake_spot_masks(asset_dir):
    x, y = coordinates((64, 64))
    x, y = 2 * x - 1, 2 * y - 1
    angle = np.arctan2(y, x)
    distance = np.hypot(x, y)
    wet_rim = .83 + .04 * np.sin(3 * angle + 1.6) + .025 * np.sin(5 * angle)
    wet = (1 - smoothstep(wet_rim - .28, wet_rim, distance)) * (1 - .14 * distance)
    grains = np.random.default_rng(12).random(distance.shape)
    powder_rim = .85 + .075 * np.sin(4 * angle + .7) + .037 * np.sin(7 * angle)
    powder = (1 - smoothstep(powder_rim - .26, powder_rim, distance)) * (.56 + .44 * grains)
    save_mask(asset_dir, "spot-wet", wet)
    save_mask(asset_dir, "spot-powder", powder)


def bake(asset_dir, sources):
    paper = read_texture(asset_dir / "parchment.tga", "RGBA", SIZE)
    clear = read_texture(sources / "clear.png", "RGB", SIZE)
    x, y = coordinates(SIZE)
    edge_x, edge_y = np.minimum(x, 1 - x), np.minimum(y, 1 - y)

    head_and_tail = 1 - smoothstep(.02, .155, edge_y)
    fore_edges = 1 - smoothstep(.015, .091, edge_x)
    rim = np.maximum(head_and_tail, fore_edges)
    fold = .75 + .25 * smoothstep(.010, .042, np.abs(x - .5))
    # Carry the lighting through the reading field and keep the original
    # alpha cutout. The tight fold takes up a little less reflected light.
    paper_alpha = (.78 + .12 * rim) * fold * paper[:, :, 3]
    # Preserve ink contrast over the reading field, including the small
    # brown marginal labels. The ragged cut edge can still darken a little.
    least_light = .92 + .08 * (smoothstep(.006, .031, edge_x) * smoothstep(.006, .037, edge_y))
    luminance = np.array((.2126, .7152, .0722))
    paper_light = (linear_rgb(paper[:, :, :3]) @ luminance) * least_light

    corner_distance = np.hypot(np.maximum(.017 - edge_x, 0), np.maximum(.023 - edge_y, 0))
    board_shape = 1 - smoothstep(.020, .027, corner_distance)
    outline = bake_board_outline(asset_dir)
    for name, (tone, reflection, opacity) in MATERIALS.items():
        candidate = read_texture(sources / f"{name}.png", "RGB", SIZE)
        donor = candidate - clear
        center = donor[110:400, 125:900]
        donor = np.clip(donor - np.median(center, axis=(0, 1)), -45, 45)
        material = linear_rgb(paper[:, :, :3] + np.array(tone) + .65 * donor)
        material_light = material @ luminance
        # Wet fibers darken locally. A luminance floor keeps ink readable
        # inside the spot, even where nearby wet masks overlap.
        minimum = paper_light * (.76 if name == "rain" else 1)
        lift = np.maximum(0, minimum - material_light) / np.maximum(.001, 1 - material_light)
        material += (1 - material) * lift[:, :, None]
        if name == "frost":
            material += (1 - material) * .52
        save_rgba(asset_dir / f"weather-{name}.tga", srgb(material), paper_alpha)

        board_color = np.array(reflection) + .43 * donor
        board_alpha = (opacity * (.82 + .18 * rim) + .0007 * (donor @ luminance)) * board_shape
        save_rgba(asset_dir / f"weather-cover-{name}.tga", board_color, board_alpha * 255, COVER_SIZE, outline)

    bake_reveals(asset_dir)
    bake_frost_ferns(asset_dir)
    bake_spot_masks(asset_dir)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path, help="directory holding the six material PNGs")
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    args = parser.parse_args()
    bake(args.art, args.sources)
