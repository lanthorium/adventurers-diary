"""Bake soft snowbanks for the board, paper lips, index tabs and stitches."""

import numpy as np
from PIL import Image

from bake_diary_weather import SIZE, coordinates, edge_fields, save_rgba, smoothstep


def snow_grain(size, rng):
    width, height = size

    def field(nx, ny):
        pixels = Image.fromarray(np.uint8(rng.random((ny, nx)) * 255))
        return np.asarray(pixels.resize(size, Image.Resampling.BICUBIC)) / 255

    return field(max(6, width // 24), max(4, height // 29)), field(max(8, width // 4), max(5, height // 4))


def snow_color(light):
    return np.array((124, 159, 197)) + light.clip(0, 1)[..., None] * np.array((129, 93, 54))


def settled_lips(alpha, sides, rng, *, board=False):
    height, width = alpha.shape
    size = width, height
    x, y = coordinates(size)
    broad, crumb = snow_grain(size, rng)
    edges = edge_fields(alpha)
    deepest = np.zeros_like(broad)
    depth_light = np.zeros_like(broad)
    foot = 1 - smoothstep(.035, .16, np.minimum(x, 1 - x))
    for side in sides:
        horizontal = side < 2
        distance = edges[side] * (height if horizontal else width)
        end = np.minimum(x, 1 - x) if board else (x if sides[-1] == 2 else 1 - x)
        corner = 1 - smoothstep(.03, .20, end if horizontal else np.minimum(y, 1 - y))
        lumps = smoothstep(.24, .83, .70 * broad + .30 * crumb)
        if horizontal:
            depth = (2.5 if board else 1.0) + (11 if board else 7) * lumps
            depth *= .75 + .73 * corner
            if side == 1:
                depth += (10 if board else 5) * corner * (.25 + .75 * broad)
            elif not board:
                # The lifted fore corner and the low end near the fold
                # catch wider patches than the otherwise narrow head lip.
                curl = np.exp(-((end - .065) / .064) ** 2)
                fold = np.exp(-((end - .94) / .044) ** 2)
                depth += (10 * curl + 5 * fold) * (.43 + .57 * crumb)
        else:
            depth = 1.3 + (3.7 if board else 2.4) * lumps
            depth += (14 if board else 9) * corner * (.32 + .68 * broad)
            # Powder catches on the horizontal binding ties.
            if board:
                ties = np.maximum(np.exp(-((y - .323) / .018) ** 2), np.exp(-((y - .67) / .017) ** 2))
                depth += ties * (6 + 7 * broad)
        bank = (1 - smoothstep(np.maximum(0, depth - 2.2), depth + 2.3, distance + 2.7 * (crumb - .50)))
        islands = (.32 + .68 * smoothstep(.18, .72, broad)) * (.81 + .19 * crumb)
        if horizontal:
            islands = np.maximum(islands, .78 * corner * (.53 + .47 * crumb))
        if board and side == 1:
            pockets = np.maximum(corner, smoothstep(.27, .77, broad))
            islands *= .38 + .62 * pockets
        strongest = bank * islands
        shade = .94 - .37 * smoothstep(.08, 1.22, distance / np.maximum(1.0, depth)) + (crumb - .44) * .37
        # Below the crests the pockets of powder are more blue than white.
        depth_light = np.where(strongest > deepest, shade, depth_light)
        deepest = np.maximum(deepest, strongest)
    distance = np.minimum.reduce([edges[i] * (height if i < 2 else width) for i in sides])
    scatter = (1 - smoothstep(1, 39, distance)) * smoothstep(.49, .91, crumb) * (.19 + broad * .38)
    if not board:
        scatter = np.maximum(scatter, .16 * smoothstep(.60, .95, crumb) * (.36 + .64 * broad))
        # A few loose clusters stay visible away from the lips.
        for index in range(19):
            px, py = rng.uniform(.025, .973), rng.uniform(.04, .96)
            if index < 11:
                px = px * .25 if sides[-1] == 2 else .75 + px * .25
            width_px = rng.uniform(1.6, 4.2)
            d = np.hypot((x - px) * width, (y - py) * height / rng.uniform(.7, 1.5))
            flake = (1 - smoothstep(width_px * .34, width_px + 1, d + 1.7 * (crumb - .42)))
            scatter = np.maximum(scatter, flake * (.29 + .57 * crumb))
    else:
        scatter *= .53 + .47 * np.maximum(foot, 1 - smoothstep(.035, .13, np.minimum(y, 1 - y)))
    lift = np.maximum(deepest, scatter)
    light = np.where(scatter > deepest, .70 + .30 * crumb, depth_light)
    return snow_color(light), lift.clip(0, 1) * alpha


def bake_snow_board(output):
    with Image.open(output / "board-outline.tga") as image:
        alpha = np.asarray(image.getchannel("A").resize(SIZE, Image.Resampling.LANCZOS), dtype=float)
    rgb, opacity = settled_lips(alpha, (0, 1, 2, 3), np.random.default_rng(3059), board=True)
    x, y = coordinates(SIZE)
    # Keep packed snow around the shoulders. Across the tab span, leave
    # gaps in the top ridge and let the individual crowns cover the tabs.
    drifts = ((.105, .035), (.224, .034), (.382, .043), (.557, .027),
              (.688, .042), (.826, .033), (.935, .021))
    ridge = np.maximum.reduce([np.exp(-((x - center) / reach) ** 2) for center, reach in drifts])
    ridge = (.10 + .82 * ridge) * (1 - smoothstep(.005, .014, y))
    across_tabs = smoothstep(.028, .077, np.minimum(x, 1 - x))
    head = (1 - smoothstep(.067, .105, y)) * across_tabs
    opacity *= 1 - head * (1 - ridge)
    save_rgba(output / "weather-cover-finish-snow.tga", rgb, opacity)


def snow_paper(paper):
    result = []
    for index, leaf in enumerate(np.split(paper, 2, axis=1)):
        snow, opacity = settled_lips(leaf[..., 3], (0, 1, 2 + index), np.random.default_rng(7023 + index * 6))
        quiet = leaf[..., :3] * .97 + np.array((230, 236, 249)) * .03
        # Composite against the intact paper so every sprinkle feels settled.
        blend = np.clip(opacity[..., None] / np.maximum(1, leaf[..., 3:4]), 0, 1)
        result.append(quiet * (1 - blend) + snow * blend)
    return np.concatenate(result, axis=1)


def bake_snow_tabs(output):
    size = 256, 32
    x, y = coordinates(size)
    # (center, spread, height) for the principal drift and its shoulders.
    drifts = (
        ((.30, .208, .99), (.59, .208, .59), (.76, .115, .27)),
        ((.26, .144, .36), (.52, .209, .92), (.74, .146, .59)),
        ((.19, .109, .26), (.41, .177, .86), (.68, .207, .74)),
        ((.29, .164, .66), (.48, .176, .83), (.78, .121, .43)),
        ((.23, .14, .49), (.50, .20, .58), (.69, .185, .96)),
        ((.30, .158, .63), (.56, .215, .93), (.77, .135, .60)),
    )
    cells, masks = [], []
    for index, shape in enumerate(drifts):
        broad, crumb = snow_grain(size, np.random.default_rng(517 + index * 19))
        mound = np.maximum.reduce([height * np.exp(-((x - center) / reach) ** 2)
                                   for center, reach, height in shape])
        coverage = smoothstep(.082, .53, mound + .11 * (broad - .5))
        seat = .56 + .09 * (broad - .5) + .043 * (crumb - .5)
        crown = seat - .43 * mound + .078 * (crumb - .5)
        alpha = coverage * smoothstep(crown - .042, crown + .065, y)
        alpha *= smoothstep(.02, .10, np.minimum(x, 1 - x))
        alpha *= smoothstep(.012, .074, y) * (1 - smoothstep(seat - .022, seat + .12, y))
        # Feather into the stock crest and end before the label area.
        alpha *= 1 - smoothstep(.61, .69, y)
        lit = .98 - .46 * smoothstep(crown + .05, seat + .095, y) + (crumb - .49) * .33
        cells.append(snow_color(lit))
        masks.append(alpha * 255)
    cells.extend(np.zeros_like(cells[0]) for _ in range(2))
    masks.extend(np.zeros_like(masks[0]) for _ in range(2))
    rgb = np.concatenate((np.concatenate(cells[:4], axis=1), np.concatenate(cells[4:], axis=1)))
    alpha = np.concatenate((np.concatenate(masks[:4], axis=1), np.concatenate(masks[4:], axis=1)))
    save_rgba(output / "weather-snow-tabs.tga", rgb, alpha)


def bake_snow_gutter(output, stitches):
    size = 64, 512
    x, y = coordinates(size)
    broad, crumb = snow_grain(size, np.random.default_rng(971))
    across = (x - .5) * size[0]
    full = np.zeros_like(x)
    color = np.zeros_like(x)
    for index, anchor in enumerate(stitches):
        offset = (1.9, -2.3, 2.9)[index]
        rx = (14.2, 16.0, 14.9)[index]
        u = (across - offset) / rx
        # Low drifts can bridge the seam and still leave the lower cord visible.
        v = (y - anchor + .0105) * size[1] / (5.0 + 1.7 * broad)
        radius = np.hypot(u, v + (.15, -.11, .09)[index] * u)
        cap = 1 - smoothstep(.26, 1.15, radius + (crumb - .49) * .42)
        full = np.maximum(full, cap * (.73 + .27 * crumb))
        color = np.where(cap > .004, .86 - .29 * smoothstep(-.4, .98, v) + .28 * crumb, color)
    seam = (1 - smoothstep(1.3, 8.5, np.abs(across + 2 * (broad - .5)))) * smoothstep(.62, .94, crumb)
    foot = (1 - smoothstep(.25, 1.15, np.hypot((across - 2) / 12, (y - .947) / .020))) * (.18 + .43 * crumb)
    scattered = np.maximum(seam * .18, foot)
    color = np.where(scattered > full, .61 + .37 * crumb, color)
    length = smoothstep(.035, .084, y) * (1 - smoothstep(.947, .975, y))
    full = np.maximum(full, scattered) * length
    early = full * (.52 + .26 * (1 - smoothstep(6.0, 20.0, np.abs(across))))
    rgb = snow_color(color)
    save_rgba(output / "weather-gutter-snow.tga", np.concatenate((rgb, rgb), axis=1),
              np.concatenate((early, full), axis=1) * 255)
