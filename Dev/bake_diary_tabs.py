"""Make the journal's two index-tab cells from its leather and paper."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

WIDTH, HEIGHT = 256, 128


def material(art, name, box):
    with Image.open(art / f"{name}.tga") as source:
        return np.asarray(source.convert("RGB").crop(box).resize(
            (WIDTH, HEIGHT), Image.Resampling.LANCZOS), dtype=float)


def tab(stock, paper):
    y, x = np.mgrid[:HEIGHT, :WIDTH]
    # Work at the atlas resolution. The corners tuck in from the irregular
    # cut edge, and the tail runs down behind the open leaf.
    head = 2 if paper else 15
    top = head + np.interp(x, [0, 8, 16, 41, 84, 137, 190, 232, 245, 255],
                           [16, 8, 4, 2, 0, 1, 0, 3, 6, 14])
    top += .7 * np.sin(.21 * x) + .42 * np.sin(.69 * x + 1.2)
    left = 5 + 5 * np.exp(-((y - head) / 15) ** 2) + 1.2 * np.sin(y * .064)
    right = WIDTH - 7 - 5 * np.exp(-((y - head) / 18) ** 2) + 1.3 * np.sin(y * .052)
    depth = np.minimum(np.minimum(x - left, right - x), y - top)
    shade = np.clip((y - 69) / 58, 0, 1) ** 1.5

    lighting = 1 + .06 * np.exp(-((x - 89) / 103) ** 2) - shade * .54
    relief = -35 * np.exp(-((depth - .8) / 1.8) ** 2)
    relief += (18 if paper else 31) * np.exp(-((depth - 4.2) / 2.5) ** 2) * (1 - shade)
    # Shallow dents and broken highlights in the exposed shoulders, leaving
    # the writing field in the middle quiet.
    wear = 2.8 * np.sin(.36 * x + .16 * y) + 2.2 * np.sin(1.72 * x - .23 * y)
    relief += wear * np.exp(-((depth - 3) / 3.7) ** 2)
    face = stock * lighting[:, :, None] + relief[:, :, None]

    # A soft contact shadow falls behind the cutout. The last few texels
    # fade under the lip where the panel meets the page.
    coverage = np.clip(depth + .5, 0, 1)
    shadow = .57 * np.exp(-np.maximum(0, -depth) ** 2 / 7)
    alpha = coverage + shadow * (1 - coverage)
    rgb = (face * coverage[:, :, None] + np.array((19, 12, 8)) *
           (shadow * (1 - coverage))[:, :, None]) / np.maximum(alpha[:, :, None], .01)
    alpha *= np.clip((HEIGHT - y) / 8, 0, 1)
    return np.rint(np.dstack((rgb, alpha * 255))).clip(0, 255).astype(np.uint8)


def bake(art):
    paper = material(art, "parchment", (136, 119, 899, 458))
    paper = paper * (.95, .92, .87)
    hide = material(art, "leather", (677, 238, 1367, 487))
    grain = hide @ (.2126, .7152, .0722)
    grain = np.clip(grain - np.median(grain), -25, 25)
    leather = np.array((134, 112, 87)) + 1.13 * grain[:, :, None]
    cells = np.hstack((tab(leather, False), tab(paper, True)))
    Image.fromarray(cells).save(art / "index-tab.tga", orientation=1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    bake(parser.parse_args().art)
