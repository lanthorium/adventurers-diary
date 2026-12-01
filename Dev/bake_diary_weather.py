"""Bake the shared backing-board outline and settled weather spot masks."""

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE = (1024, 512)
COVER_SIZE = (512, 256)


def smoothstep(start, end, value):
    t = np.clip((value - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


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


def save_rgba(path, rgb, alpha, *, outline=None):
    pixels = np.dstack((rgb, alpha))
    image = Image.fromarray(np.rint(pixels).clip(0, 255).astype(np.uint8))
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


def frost_ferns():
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
    return pattern.filter(ImageFilter.GaussianBlur(.36))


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


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    args = parser.parse_args()
    args.art.mkdir(parents=True, exist_ok=True)
    bake_board_outline(args.art)
    bake_spot_masks(args.art)
