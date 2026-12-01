"""Bake waterlogged paper, trapped water, and damp leather for immersion."""

import argparse
from pathlib import Path

import numpy as np

from bake_diary_downpour import BOARD, LEAF, alpha_image, noise, water_pixels
from bake_diary_weather import coordinates, edge_fields, linear_rgb, save_rgba, smoothstep, srgb


def contour_sheen(edges, broad, grain):
    head, foot, fore = edges
    # Reflections hug the cutout. Parchment ridges interrupt the line and
    # catch the strongest light at the top and bottom lips.
    skip = smoothstep(.27, .73, .69 * broad + .31 * grain)
    offset = .004 + .008 * broad
    light = np.maximum.reduce(tuple(
        peak * np.exp(-((distance - offset) / width) ** 2)
        for distance, peak, width in ((head, .84, .0038), (foot, .91, .004), (fore, .58, .003))
    )) * skip
    rim = np.minimum.reduce(edges)
    dark = .09 * np.exp(-((rim - .018) / .011) ** 2) * broad
    return dark, light


def trapped_water(x, y, foot, fold, broad, grain, side):
    # These shallow pockets follow low spots in each leaf's lip and crease.
    # Only the inner meniscus of each pocket catches light.
    ripples = .006 * np.sin(28 * x + 3 * side) + .012 * (broad - .5)
    foot_pockets = smoothstep(.43, .84, .35 * broad + .65 * (.5 + .5 * np.sin(22 * x + side)))
    fold_pockets = smoothstep(.46, .83, .44 * broad + .56 * (.5 + .5 * np.sin(20 * y - 2 * side)))
    low = np.exp(-((foot - .015 - ripples) / .017) ** 2) * foot_pockets
    crease = np.exp(-((fold - .009) / (.009 + .008 * broad)) ** 2) * fold_pockets
    glint = smoothstep(.36, .76, .46 * broad + .54 * grain)
    foot_rim = np.exp(-((foot - .019 - ripples) / .0033) ** 2) * foot_pockets
    fold_rim = np.exp(-((fold - .010 - .003 * grain) / .0031) ** 2) * fold_pockets
    return .27 * np.maximum(low, crease), np.maximum(.60 * foot_rim, .38 * fold_rim) * glint


def soaked_leaf(leaf, side):
    alpha = leaf[..., 3]
    x, y = coordinates(LEAF)
    head, foot, left, right = edge_fields(alpha)
    fore, fold = (left, right) if side == 0 else (right, left)
    rng = np.random.default_rng(62570 + side * 541)
    broad = noise(LEAF, rng, 7, 8)
    grain = noise(LEAF, rng, 55, 63)
    islands = noise(LEAF, rng, 13, 17)
    rough = (broad - .5) * .16 + (islands - .5) * .084 + (grain - .5) * .025

    # Saturation changes the color of the original fibers. Broad tide marks
    # rise from the foot and shoulders, with the deepest channel at the fold.
    tide = .17 + .061 * np.sin(x * 7.7 + 2 * side) + .058 * np.cos(x * 13.6 + side)
    tide_mark = 1 - smoothstep(-.024, .069, foot + rough - tide)
    corner = 1 - smoothstep(.014, .277, 1.13 * fore + .48 * foot + .64 * rough)
    crease = 1 - smoothstep(.007, .235, fold + .61 * rough)
    shoulders = 1 - smoothstep(.009, .187, head + .77 * rough)
    banks = np.maximum.reduce((.78 * tide_mark, .95 * crease, .70 * corner, .62 * shoulders))
    mottling = smoothstep(.22, .81, .75 * broad + .25 * islands)
    depth = (.72 * banks + .28 * mottling).clip(0, 1)
    amber = np.array((.87, .78, .66))
    reflectance = .94 - .34 * depth + .034 * (grain - .5)
    paper = srgb(linear_rgb(leaf[..., :3]) * amber * reflectance[..., None]), alpha

    dark, light = contour_sheen((head, foot, fore), islands, grain)
    film = water_pixels(dark, light, alpha, (249, 226, 190))
    dark, light = trapped_water(x, y, foot, fold, broad, grain, side)
    pools = water_pixels(dark, light, alpha, (240, 218, 183))

    return paper, film, pools


def bake_cover(art):
    alpha = np.asarray(alpha_image(art / "board-outline.tga", BOARD).getchannel("A"), dtype=float)
    rng = np.random.default_rng(103714)
    mottle, grain = noise(BOARD, rng, 27, 15), noise(BOARD, rng, 158, 96)
    head, foot, left, right = edge_fields(alpha)
    rim = np.minimum.reduce((1.7 * head, foot, 1.25 * left, 1.25 * right))
    wet = 1 - smoothstep(.007, .16, rim + .085 * (mottle - .5))
    dark = wet * (.12 + .25 * mottle + .07 * grain)
    light = .44 * np.exp(-((foot - .009 - .007 * mottle) / .0048) ** 2)
    light *= smoothstep(.39, .76, .66 * mottle + .34 * grain)
    rgb, opacity = water_pixels(dark, light, alpha, (207, 220, 229))
    save_rgba(art / "weather-soaked-cover.tga", rgb, opacity)


def drying_regions(stock):
    x, y = coordinates(LEAF)
    margins, deep = [], []
    for side, leaf in enumerate(np.split(stock, 2, axis=1)):
        rng = np.random.default_rng(59171 + 1471 * side)
        head, foot, left, right = edge_fields(leaf[..., 3])
        fore, fold = (left, right) if side == 0 else (right, left)
        rough = (noise(LEAF, rng, 7, 9) - .5) * .112 + (noise(LEAF, rng, 27, 24) - .5) * .041

        # The visible borders are soft, overlapping absorption bands. The
        # last band stays inside the first so the drying front retreats.
        tide = .234 + .052 * np.sin(x * 7.6 + side * 2.3) + .043 * np.cos(x * 12.8 - side)
        low = 1 - smoothstep(tide - .043, tide + .052, foot + rough)
        outer = 1 - smoothstep(.023, .16, fore + .48 * rough)
        upper = 1 - smoothstep(.012, .092, head + .51 * rough)
        crease = 1 - smoothstep(.029, .15, fold + .56 * rough)
        margin = np.maximum.reduce((low, outer, upper, crease))

        last_tide = .096 + .030 * np.sin(x * 9.7 - side * 2.5) + .027 * np.cos(x * 15.7 + side)
        low_pockets = 1 - smoothstep(last_tide - .029, last_tide + .051, foot + .69 * rough)
        crease_width = .062 + .025 * np.cos(y * 10.1 + side) + .022 * np.sin(y * 24.7)
        seam = 1 - smoothstep(.012, crease_width, fold + .39 * rough)
        seam *= .52 + .48 * smoothstep(.31, .76, y + rough)
        margins.append(margin)
        deep.append(np.minimum(margin, np.maximum(low_pockets, seam)))
    return np.concatenate([np.concatenate(row, axis=1) for row in (margins, deep)], axis=0)


def hanging_beads(art):
    x, y = coordinates((64, 64))
    heights = (0, .14, .35, .58, .73, .86, 1)
    # Each bead has its own waist, bulb and lean. The short head lies against
    # the leather lip; the lower end hangs clear of the book.
    shapes = (
        (.14, .84, -.062, (.05, .067, .055, .118, .171, .148, 0)),
        (.14, .69, .049, (.065, .088, .142, .198, .174, .124, 0)),
        (.14, .90, .087, (.071, .055, .050, .087, .122, .131, 0)),
    )
    colors, attached, detached = [], [], []
    for (start, end, lean, widths), neck in zip(shapes, (.50, .33, .54)):
        travel = (y - start) / (end - start)
        t = travel.clip(0, 1)
        width = np.interp(t, heights, widths)
        center = .50 + lean * t**1.4 + .017 * np.sin(t * np.pi)
        across = (x - center) / np.maximum(width, .008)
        reach = smoothstep(0, .075, travel) * (1 - smoothstep(.965, 1, travel))
        body = (1 - smoothstep(.87, 1.07, abs(across))) * reach

        # A dark optical edge and a broken reflection carry the silhouette.
        # Most of the interior stays transparent over any board colour.
        edge = np.exp(-((abs(across) - .77) / .23) ** 2)
        bright = np.exp(-((across + .48 + .17*t) / .16) ** 2 - ((t - .39) / .26) ** 2)
        bounce = np.exp(-((across - .35) / .29) ** 2 - ((t - .83) / .10) ** 2)
        catch = np.maximum(.84 * bright, .72 * bounce)
        tint = np.array((78, 76, 77)) + catch[..., None] * np.array((166, 164, 159))
        tint += (bounce * 21 - bright * 9)[..., None] * np.array((-.53, .10, 1))
        opacity = .14 + .26 * edge + .59 * catch
        colors.append(tint)
        attached.append(body * opacity)
        # Keep the same bulb and catchlight after release, trimming and
        # rounding only the part that was connected to the book.
        shoulder = smoothstep(neck, neck + .22, travel)
        drop = (1 - smoothstep(.83, 1.06, abs(across) / np.maximum(.09, shoulder)))
        detached.append(drop * opacity * reach * smoothstep(neck, neck + .075, travel))
    colors.append(np.zeros_like(colors[0]))
    attached.append(np.zeros_like(attached[0]))
    detached.append(np.zeros_like(detached[0]))
    row = np.concatenate(colors, axis=1)
    alpha = np.concatenate([np.concatenate(cells, axis=1) for cells in (attached, detached)], axis=0)
    save_rgba(art / "weather-soaked-beads.tga", np.concatenate((row, row), axis=0), alpha * 255)


def bake(art):
    stock = np.asarray(alpha_image(art / "parchment.tga", (1024, 512)), dtype=float)
    leaves = [soaked_leaf(leaf, side) for side, leaf in enumerate(np.split(stock, 2, axis=1))]
    for name, pair in zip(("paper", "film", "pools"), zip(*leaves)):
        colors, cutouts = zip(*pair)
        rgb = np.concatenate(colors, axis=1)
        alpha = np.concatenate(cutouts, axis=1)
        save_rgba(art / f"weather-soaked-{name}.tga", rgb, alpha)
        if name == "paper":
            # Use the same grain in each drying pass, with both the stock
            # outline and absorption band already in the alpha channel.
            save_rgba(art / "weather-soaked-drying.tga", np.concatenate((rgb, rgb)),
                      np.concatenate((alpha, alpha)) * drying_regions(stock))
    bake_cover(art)
    hanging_beads(art)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    bake(parser.parse_args().art)
