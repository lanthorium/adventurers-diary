"""Bake the diary's worn brass close button and its interaction states."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

from bake_diary_downpour import noise
from bake_diary_weather import coordinates, smoothstep


SIZE = (128, 128)


def rounded_square(x, y, reach, radius):
    dx, dy = abs(x) - reach + radius, abs(y) - reach + radius
    return np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - radius


def cross_distance(x, y):
    down = ((x + y) * .5).clip(-.32, .32)
    up = ((x - y) * .5).clip(-.32, .32)
    return np.minimum(np.hypot(x - down, y - down), np.hypot(x - up, y + up))


def mix(base, tint, amount):
    return base + (np.array(tint) - base) * amount[..., None]


def plate(x, y, wear, grain, *, pushed=False, disabled=False):
    guard = 1 - smoothstep(.916, .982, np.maximum(abs(x), abs(y)))
    y = y - (.065 if pushed else 0)
    outline = rounded_square(x, y, .83, .23)
    body = 1 - smoothstep(-.018, .018, outline)
    relief = (.53 - .30 * (x + .85 * y) + .21 * (wear - .5)).clip(0, 1)
    rim = mix(np.array((86, 51, 26)), (224, 172, 91), relief)
    dark_edge = smoothstep(-.082, -.008, outline)
    rim = mix(rim, (53, 35, 22), dark_edge * .84)
    face = 1 - smoothstep(-.022, .025, rounded_square(x, y, .63, .18))
    face_light = (.45 - .21 * (x + y) + .21 * (wear - .5) + .17 * (grain - .5)).clip(0, 1)
    metal = mix(np.array((48, 34, 24)), (122, 85, 49), face_light)
    color = mix(rim, metal, face)

    # A thin dark cut makes the pale, worn stamp legible even at 24 UI pixels.
    stamp = cross_distance(x, y)
    recess = 1 - smoothstep(.105, .159, cross_distance(x - .010, y - .025))
    color = mix(color, (35, 24, 17), recess * .98)
    glyph = 1 - smoothstep(.078, .116, stamp)
    stroke_light = (.73 - .36 * y - .17 * x + .21 * (grain - .5)).clip(0, 1)
    brass = mix(np.array((169, 119, 60)), (255, 224, 164), stroke_light)
    color = mix(color, brass, glyph)

    shadow = .66 * (1 - smoothstep(-.01, .111, rounded_square(x - .023, y - .075, .84, .25)))
    shadow *= (1 - body) * guard
    alpha = body + shadow
    color = (color * body[..., None] + np.array((25, 16, 11)) * shadow[..., None]) / np.maximum(alpha[..., None], 1e-6)
    if pushed:
        color *= np.array((.83, .83, .86))
    if disabled:
        color = mix(color, (67, 58, 48), np.full_like(alpha, .52))
    return color, alpha


def cell(rgb, alpha):
    rgba = np.dstack((rgb, alpha * 255)).clip(0, 255).round().astype(np.uint8)
    tile = Image.new("RGBA", (64, 64))
    tile.paste(Image.fromarray(rgba).resize((62, 62), Image.Resampling.LANCZOS), (1, 1))
    return tile


def bake(out):
    x, y = (2 * axis - 1 for axis in coordinates(SIZE))
    rng = np.random.default_rng(10843)
    wear, grain = noise(SIZE, rng, 11, 12), noise(SIZE, rng, 53, 55)
    states = [cell(*plate(x, y, wear, grain, **state)) for state in ({}, {"pushed": True}, {"disabled": True})]
    outline = rounded_square(x, y, .83, .23)
    rim = np.exp(-((outline + .091) / .062) ** 2)
    glow = 1 - smoothstep(.10, .72, np.hypot(x + .24, y + .42))
    light = .31 * rim * (1 - smoothstep(-.68, .47, y + .32 * x)) + .15 * glow
    states.append(cell(np.broadcast_to((255, 209, 137), (*x.shape, 3)), light))
    atlas = Image.new("RGBA", (256, 64))
    for index, tile in enumerate(states):
        atlas.paste(tile, (64 * index, 0))
    atlas.save(out, orientation=1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "Art" / "Journal" / "journal-close.tga"
    parser.add_argument("--output", type=Path, default=default)
    bake(parser.parse_args().output)
