"""Author cold-weather glaze and branching rime on the existing book outlines."""

import math

import numpy as np
from PIL import Image, ImageDraw

from bake_diary_weather import SIZE, coordinates, edge_fields, save_rgba, smoothstep


def frost_fields(alpha, edges, sides, rng):
    height, width = alpha.shape
    size = (width, height)
    short = min(size)
    distance = np.minimum.reduce([edges[side] * ((height if side < 2 else width) / short) for side in sides])

    def mottles(nx, ny):
        image = Image.fromarray(np.uint8(rng.random((ny, nx)) * 255))
        return np.asarray(image.resize(size, Image.Resampling.BICUBIC)) / 255

    broad, fine, grain = mottles(19, 16), mottles(width // 5, height // 5), rng.random(alpha.shape)
    lip = 1 - smoothstep(.002, .045 + broad * .044, distance)
    granular = smoothstep(.46, .87, .52 * fine + .48 * grain)
    return lip, granular


def frost_ferns(alpha, edges, sides, rng, *, fore_edge=None):
    height, width = alpha.shape
    short = min(width, height)
    scale = 3
    image = Image.new("L", (width * scale, height * scale))
    draw = ImageDraw.Draw(image)

    def line(a, b, thickness, value):
        points = [(round(x * scale), round(y * scale)) for x, y in (a, b)]
        draw.line(points, fill=round(value), width=max(1, round(thickness * scale)))

    def fern(x, y, direction, length, value):
        dx, dy = math.cos(direction), math.sin(direction)
        bend = rng.uniform(-.32, .32)

        def stem(t):
            curl = length * bend * t * t
            return (x + dx * length * t - dy * curl, y + dy * length * t + dx * curl)

        for part in range(12):
            t = part / 12
            line(stem(t), stem((part + 1) / 12), (.88 + length * .016) * (1 - .61 * t), value * (1 - .36 * t))
        count = 3 if length < 20 else 6
        for part in range(count):
            t = (part + 1) / (count + 1)
            for hand in (-1, 1):
                if rng.random() < .13:
                    continue
                root = stem(t + .027 * hand)
                angle = direction + hand * rng.uniform(.68, 1.24) + bend * t
                reach = length * (.58 - .46 * t) * rng.uniform(.59, 1.05)
                bx, by = math.cos(angle) * reach, math.sin(angle) * reach
                end = root[0] + bx, root[1] + by
                line(root, end, .54 + length * .009 * (1 - t), value * rng.uniform(.57, .88))
                if reach >= 5:
                    for along in (.37, .70):
                        start = root[0] + along * bx, root[1] + along * by
                        tip = start[0] + dx * reach * (1 - along) * .74, start[1] + dy * reach * (1 - along) * .74
                        line(start, tip, .46, value * .69)

    for side in sides:
        horizontal = side < 2
        span = width if horizontal else height
        count = int(span / 8)
        for i in range(count):
            position = .013 + .974 * (i + rng.uniform(.10, .90)) / count
            at = min(span - 1, round(position * span))
            end = min(position, 1 - position)
            if horizontal and fore_edge is not None:
                end = position if fore_edge == 2 else 1 - position
            corner = 1 - smoothstep(.025, .19, end)
            length = short * rng.uniform(.005, .027) * (1 + 2.25 * corner)
            if rng.random() < .09 + .34 * corner:
                length += short * rng.uniform(.016, .047) * (1 + .90 * corner)
            if side == 0:
                x, y, direction = at, 1.5 - edges[0][0, at] * height, math.pi / 2
            elif side == 1:
                x, y, direction = at, height - 2 + edges[1][-1, at] * height, -math.pi / 2
            elif side == 2:
                x, y, direction = 1.5 - edges[2][at, 0] * width, at, 0
            else:
                x, y, direction = width - 2 + edges[3][at, -1] * width, at, math.pi
            # At corners the crystals lean in and follow the curve of the
            # exposed lip. Sparse, shorter needles fill the space between.
            direction += rng.uniform(-.63, .63)
            fern(x, y, direction, length, rng.uniform(170, 254))
            if corner > .4 and i % 3 == 0:
                fern(x, y, direction + rng.uniform(-.92, .92), length * .77, rng.uniform(174, 248))
    return np.asarray(image.resize((width, height), Image.Resampling.LANCZOS)) / 255


def frost_paper(paper):
    leaves = []
    for index, leaf in enumerate(np.split(paper, 2, axis=1)):
        rng = np.random.default_rng((2711, 4233)[index])
        alpha = leaf[..., 3]
        edges = edge_fields(alpha)
        exterior = (0, 1, 2 + index)
        lip, grain = frost_fields(alpha, edges, exterior, rng)
        fern = frost_ferns(alpha, edges, exterior, rng, fore_edge=2 + index)
        # The thin glaze lets the warm parchment and grain show through.
        # Ice accumulates most heavily on the exposed lips and paper curls.
        haze = (.032 + .104 * grain + .25 * lip)[..., None]
        paper_rgb = leaf[..., :3] * (1 - haze) + np.array((188, 207, 224)) * haze
        crystal = np.maximum(fern * .89, lip * grain * .36)[..., None]
        leaves.append(paper_rgb * (1 - crystal) + np.array((233, 244, 253)) * crystal)
    return np.concatenate(leaves, axis=1)


def bake_frost_board(output):
    with Image.open(output / "board-outline.tga") as image:
        alpha = np.asarray(image.getchannel("A").resize(SIZE, Image.Resampling.LANCZOS), dtype=float)
    rng = np.random.default_rng(4055)
    edges = edge_fields(alpha)
    sides = (0, 1, 2, 3)
    lip, grain = frost_fields(alpha, edges, sides, rng)
    fern = frost_ferns(alpha, edges, sides, rng)
    x, y = coordinates(SIZE)
    corners = 1 - smoothstep(.015, .16, np.hypot(np.minimum(x, 1 - x) * 1.43, np.minimum(y, 1 - y)))
    distance = np.minimum.reduce([edges[0], edges[1], edges[2] * 2, edges[3] * 2])
    overhang = 1 - smoothstep(.014 + .025 * corners, .033 + .11 * corners, distance)
    ice = np.maximum(fern, lip * grain * (.48 + .38 * corners))
    color = np.array((120, 148, 182)) + ice[..., None] * np.array((113, 97, 73))
    opacity = np.clip(lip * (.11 + .18 * corners) + .83 * ice, 0, 1) * overhang
    save_rgba(output / "weather-cover-finish-frost.tga", color, opacity * alpha)
