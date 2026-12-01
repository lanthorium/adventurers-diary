"""Bake the journal's paper rims from its painted parchment silhouette."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter


# Matches PageStack in UI/Style/Book.lua. Each cell has a one-texel gutter.
CELL_WIDTH, CELL_HEIGHT = 32, 256
COLUMNS, ROWS = 16, 4
COUNTS = 26
RIM_WIDTH, BOOK_HEIGHT = 38, 568
LEAF_INSET = 12


def leaf_edge(leaf, width):
    """Measure the cut, and sample the paper just inside it for the rim."""
    leaf = leaf.resize((width, CELL_HEIGHT - 2), Image.Resampling.LANCZOS)
    pixels = np.asarray(leaf)
    solid = pixels[:, :, 3] >= 192
    first = np.argmax(solid, axis=1)
    first[~solid.any(axis=1)] = width
    inside = np.minimum(first[:, None] + np.arange(4, 18), width - 1)
    stock = np.median(pixels[np.arange(len(pixels))[:, None], inside, :3], axis=1)
    stock = Image.fromarray(stock.astype(np.uint8)[:, None]).filter(ImageFilter.GaussianBlur(2))
    return LEAF_INSET + first[:, None], np.asarray(stock, dtype=float)


def rim(edge, stock, count, side):
    height, width = CELL_HEIGHT - 2, CELL_WIDTH - 2
    x = (np.arange(width) + .5)[None, :] * RIM_WIDTH / width
    y = (np.arange(height) + .5)[:, None] * BOOK_HEIGHT / height
    # The rims taper into the corners and tuck beneath the chipped open leaf.
    end = np.minimum(y, BOOK_HEIGHT - y)
    taper = np.clip((end - 22) / 31, 0, 1)
    taper = taper * taper * (3 - 2 * taper)
    depth = min(2 * count, 10)
    drift = .42 * np.sin(.041 * y + side) + .26 * np.sin(.121 * y + 2 * side)
    outside = edge - (depth + .55 + drift) * taper
    coverage = np.minimum(x - outside, edge + 7 - x)
    coverage = np.minimum(coverage, end - 22)
    alpha = np.clip(.5 + coverage * width / RIM_WIDTH, 0, 1)

    # In a thicker stack the fine layers merge into soft bands at display size.
    pitch = depth / count
    position = np.clip(edge - x, 0, depth)
    ripple = .24 * np.sin(.036 * y + .48 * position + side) + .16 * np.sin(.13 * y)
    band = pitch * max(1, int(np.ceil(2.8 / pitch)))
    phase = (x - outside + ripple) / band
    line = np.maximum(0, np.cos(2 * np.pi * phase)) ** 3
    lighting = .94 - .10 * position / depth - min(.14, .075 + .035 * pitch) * line
    lighting -= .08 * np.exp(-position / 1.8)  # the open leaf's small contact shadow
    fibers = 2.2 * np.sin(.31 * y + 1.9 * x) + 1.4 * np.sin(.77 * y - 3.1 * x)
    rgb = stock * lighting[:, :, None] + fibers[:, :, None]
    return np.clip(np.rint(np.dstack((rgb, alpha * 255))), 0, 255).astype(np.uint8)


def bake(art):
    with Image.open(art / "parchment.tga") as spread:
        fold = spread.width // 2
        left = spread.crop((0, 0, fold, spread.height))
        right = spread.crop((fold, 0, spread.width, spread.height)).transpose(Image.Transpose.FLIP_LEFT_RIGHT)

    atlas = np.zeros((ROWS * CELL_HEIGHT, COLUMNS * CELL_WIDTH, 4), dtype=np.uint8)
    for side, (leaf, width) in enumerate(((left, 362), (right, 510))):
        edge, stock = leaf_edge(leaf, width)
        for count in range(1, COUNTS + 1):
            row, column = divmod(side * COUNTS + count - 1, COLUMNS)
            x, y = column * CELL_WIDTH, row * CELL_HEIGHT
            cell = rim(edge, stock, count, side)
            # Repeat the border texels so bilinear filtering stays within this cell.
            atlas[y:y + CELL_HEIGHT, x:x + CELL_WIDTH] = np.pad(cell, ((1, 1), (1, 1), (0, 0)), mode="edge")
    Image.fromarray(atlas).save(art / "paper-edges.tga", orientation=1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    bake(parser.parse_args().art)
