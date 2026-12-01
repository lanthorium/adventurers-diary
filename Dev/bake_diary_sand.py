"""Bake windblown grains and settled mineral dust for the diary."""

import numpy as np
from PIL import Image

from bake_diary_weather import coordinates, edge_fields, save_rgba, smoothstep


def dust_grains(size, rng):
    width, height = size

    def texture(columns, rows):
        image = Image.fromarray(np.uint8(rng.random((rows, columns)) * 255))
        return np.asarray(image.resize(size, Image.Resampling.BICUBIC)) / 255

    wind = texture(max(4, width // 37), max(5, height // 49))
    fine = texture(max(7, width * 3 // 4), max(7, height * 3 // 4))
    grit = smoothstep(.51, .92, fine * .78 + .22 * wind)
    return wind, grit, fine


def bake_sand_paper(output, paper):
    leaves = []
    for side, leaf in enumerate(np.split(paper, 2, axis=1)):
        h, w = leaf.shape[:2]
        x, y = coordinates((w, h))
        wind, grit, fine = dust_grains((w, h), np.random.default_rng(8201 + side * 229))
        head, foot, left, right = edge_fields(leaf[..., 3])
        fore = left if side == 0 else right
        curve = (wind - .5) * .019
        rim = 1 - smoothstep(.006, .104, np.minimum(fore, foot) + curve)
        rim = np.maximum(rim, .37 * (1 - smoothstep(.001, .055, head + curve)))
        # Wind leaves broad soft wakes and shallow patches toward the foot.
        # Grain contrast supplies the material without drawing raised ridges.
        low_x = .22 if side == 0 else .78
        low_y = .83 if side == 0 else .91
        wake = np.exp(-((x - low_x + .28 * (y - .75)) / .27) ** 2 - ((y - low_y) / .21) ** 2)
        pockets = np.maximum(.91 * rim, wake * (.49 + .46 * wind))
        corner = .10 if side == 0 else .90
        bank = np.exp(-((x - corner + .27 * (y - .95)) / .165) ** 2 - ((y - .95) / .052) ** 2)
        pockets = np.maximum(pockets, bank * (.61 + .39 * wind))
        dust = np.array((144, 113, 81)) + (.30 + .70 * fine)[..., None] * np.array((68, 60, 48))
        dust += (pockets * (.18 + .82 * grit))[..., None] * np.array((17, 17, 14))
        opacity = (.15 + .46 * pockets + .075 * wind + .15 * grit).clip(0, .86)[..., None]
        leaves.append(leaf[..., :3] * (1 - opacity) + dust * opacity)
    save_rgba(output / "weather-finish-sandstorm.tga", np.concatenate(leaves, axis=1), paper[..., 3] * .95)


def bake_sand_drifts(output, paper, stitches):
    colors, alphas = [], []
    for side, leaf in enumerate(np.split(paper, 2, axis=1)):
        h, w = leaf.shape[:2]
        x, y = coordinates((w, h))
        wind, grit, fine = dust_grains((w, h), np.random.default_rng(80417 + 38 * side))
        head, foot, left, right = edge_fields(leaf[..., 3])
        fore, fold = (left, right) if side == 0 else (right, left)
        ragged = .022 * (wind - .5) + .005 * (fine - .5)
        lip = 1 - smoothstep(.008, .034 + .039 * wind, foot + ragged)
        flank = 1 - smoothstep(.002, .037 + .025 * wind, fore + ragged)
        shoulder = 1 - smoothstep(.003, .027, head + ragged)
        surface = np.maximum.reduce((lip * (.43 + .65 * wind), flank * (.23 + .28 * y), .24 * shoulder))
        # Small sheltered pockets taper out of the stitch depressions.
        # Their length and reach differ so no two piles make the same stripe.
        for index, anchor in enumerate(stitches):
            reach = (.063, .095, .081)[index] * (.78 + .48 * wind)
            bulge = np.exp(-((fold - .022 + ragged) / reach) ** 2
                           - ((y - anchor - .031 - .017 * side) / (.040 + .025 * wind)) ** 2)
            surface = np.maximum(surface, bulge * (.55 + .31 * side))
        toe = np.exp(-((fold - .057 + ragged) / .134) ** 2 - ((foot - .014 + ragged) / .052) ** 2)
        mass = np.maximum(surface, toe * .91) * (.76 + .31 * wind)
        lit = (.57 + .27 * grit + .12 * wind - .17 * mass).clip(0, 1)
        rgb = np.array((129, 99, 67)) + lit[..., None] * np.array((112, 101, 85))

        # Feather each deposit into widely spaced grains, leaving the center
        # fold for its independently timed gutter layer.
        alpha = .84 * smoothstep(.16, .64, mass + (fine - .5) * .16)
        fringe = .37 * smoothstep(.045, .43, mass) * grit
        seam = 1 - x if side == 0 else x
        alpha = np.maximum(alpha, fringe) * smoothstep(0, .020, seam)
        colors.append(rgb)
        alphas.append(alpha * leaf[..., 3])
    save_rgba(output / "weather-sand-drifts.tga", np.concatenate(colors, axis=1), np.concatenate(alphas, axis=1))


def bake_sand_gutter(output, stitches, paper):
    size = 64, 512
    x, y = coordinates(size)
    across = (x - .5) * size[0]
    wind, grit, fine = dust_grains(size, np.random.default_rng(1453))
    seam = np.abs(across - 1.8 * (wind - .5))
    pockets = np.zeros_like(seam)
    for index, anchor in enumerate(stitches):
        # Looser grains fall just past the raised thread, which projects
        # into the dust. Keep the strongest little bank at the foot.
        offset = (4.0, 2.1, 4.8)[index]
        drift = np.exp(-((across - offset) / (9.0 + wind * 5.0)) ** 2
                       - ((y - anchor - .018) / (.022 + wind * .015)) ** 2)
        pockets = np.maximum(pockets, drift * (.67 + .33 * wind))
    foot = np.exp(-((across - 4) / (10 + 5 * wind)) ** 2 - ((y - .956) / .030) ** 2)
    bank = np.maximum(pockets, foot)
    channel = (1 - smoothstep(1.2, 10.6, seam)) * (.26 + .48 * wind)
    weight = np.maximum(bank, channel)
    stitch_distance = np.minimum.reduce([np.abs(y - anchor) for anchor in stitches])
    thread = (1 - smoothstep(.002, .011, stitch_distance)) * (1 - smoothstep(8, 17, np.abs(across)))
    middle = paper.shape[1] // 2
    cutout = paper[:, middle - 32:middle + 32, 3] / 255
    ends = smoothstep(.012, .075, np.minimum(y, 1 - y))
    full = weight * (.38 + .47 * weight + .26 * grit + .15 * fine) * (1 - .62 * thread)
    full = np.clip(full, 0, 1) * cutout * ends
    early = full * (1 - smoothstep(3.2, 10.5, seam))
    rgb = np.array((140, 106, 75)) + (.29 + .71 * fine)[..., None] * np.array((78, 66, 52))
    save_rgba(output / "weather-gutter-sandstorm.tga", np.concatenate((rgb, rgb), axis=1),
              np.concatenate((early, full), axis=1) * 255)


def bake_sand_gusts(output):
    size = 256, 128
    x, y = coordinates(size)
    colors, alphas = [], []
    for index in range(3):
        wind, grit, fine = dust_grains(size, np.random.default_rng(4621 + index * 227))
        center = .50 - .19 * (x - .5) + .067 * np.sin(x * 7.9 + index * 2.4)
        length = smoothstep(.015, .31, x) * (1 - smoothstep(.70, .985, x))
        cloud = np.exp(-((y - center) / (.18 + .09 * wind)) ** 2) * length
        streaks = np.zeros_like(cloud)
        for offset, width, peak in ((-.17, .016, .45), (-.056, .020, .58), (.08, .025, .57), (.19, .016, .40)):
            track = center + offset + .023 * np.sin(x * 17 + 15 * offset + index)
            broken = smoothstep(.36, .74, .60 * wind + .40 * fine)
            line = peak * np.exp(-((y - track) / width) ** 2) * broken * length
            streaks = np.maximum(streaks, line)
        boundary = smoothstep(.016, .05, np.minimum.reduce((x, 1 - x, y, 1 - y)))
        alpha = np.maximum((.19 + .76 * grit) * cloud, streaks) * boundary
        rgb = np.array((116, 88, 59)) + (.30 + .70 * fine)[..., None] * np.array((108, 94, 77))
        colors.append(rgb)
        alphas.append(alpha * 255)
    colors.append(np.zeros_like(colors[0]))
    alphas.append(np.zeros_like(alphas[0]))
    rgb = np.concatenate((np.concatenate(colors[:2], axis=1), np.concatenate(colors[2:], axis=1)))
    alpha = np.concatenate((np.concatenate(alphas[:2], axis=1), np.concatenate(alphas[2:], axis=1)))
    save_rgba(output / "weather-sand-gusts.tga", rgb, alpha)
