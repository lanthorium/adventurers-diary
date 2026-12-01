"""Bake heavy-rain parchment, surface water, and board runoff."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

from bake_diary_weather import coordinates, edge_fields, linear_rgb, save_rgba, smoothstep, srgb


LEAF = (512, 512)
BOARD = (1024, 512)
RUNOFF = (256, 512)

# Tracks run from the head toward the foot, across different parts of the
# two leaves. Each entry is start x/y, end x/y, and a bend seed.
TRACKS = (
    ((.045, .03, .040, .56, 0.7), (.085, .59, .080, .82, 3.2),
     (.32, .54, .26, .74, 2.1), (.66, .025, .62, .14, 1.2), (.23, .009, .23, .07, 2.5),
     (.78, .015, .75, .19, 6.3), (.91, .22, .56, .985, 4.7),
     (.83, .66, .80, .82, 2.8), (.49, .85, .42, .989, 5.2)),
    ((.075, .04, .060, .26, 1.9), (.19, .47, .12, .73, 2.4),
     (.35, .05, .32, .22, 5.1), (.42, .48, .37, .8, 4.1), (.49, .009, .48, .085, 4.4),
     (.69, .025, .65, .28, 2.8), (.80, .07, .75, .42, 7.2),
     (.91, .04, .73, .989, 0.9), (.954, .32, .93, .52, 3.3)),
)
# Baked in leaf order for JournalAtmosphere.lua. All paths leave diffuse
# marks in the fibers, but only these carry moving water.
FLOWING = ((0, 1, 6), (0, 6, 7))


def alpha_image(path, size):
    with Image.open(path) as image:
        return image.convert("RGBA").resize(size, Image.Resampling.LANCZOS)


def noise(size, rng, width, height):
    pixels = Image.fromarray(np.uint8(rng.random((height, width)) * 255))
    return np.asarray(pixels.resize(size, Image.Resampling.BICUBIC)) / 255


def bead(x, y, cx, cy, rx, ry):
    u, v = (x - cx) / rx, (y - cy) / ry
    r = np.hypot(u, v)
    fill = 1 - smoothstep(.72, 1.16, r)
    rim = np.exp(-((r - .82) / .22) ** 2)
    light = .52 * rim * smoothstep(.15, .95, -.78 * u - .57 * v)
    dark = .09 * fill + .19 * rim * smoothstep(.0, .97, .8 * u + .64 * v)
    return dark, light


def track(x, y, shape):
    x0, y0, x1, y1, phase = shape
    t = (y - y0) / (y1 - y0)
    along = t.clip(0, 1)
    bend = (np.sin(along * 13 + phase) * .008 + np.sin(along * 34 - phase) * .0035)
    long = y1 - y0 > .60
    if long:
        bend += .024 * np.sin(along * 15 + phase) + .006 * np.sin(along * 61 + phase)
    center = x0 + (x1 - x0) * along + bend * np.sin(np.pi * along)
    across = x - center
    reach = smoothstep(-.025, .045, t) * (1 - smoothstep(.965, 1.0, t))
    swell = (.5 + .5 * np.sin(along * 26 + phase)) ** 3
    width = .0025 + .0036 * swell + .0022 * along**5
    if long:
        width += .003 * np.exp(-((along - .67) / .08) ** 2)
    break_up = (.47 + .36 * np.sin(t * 40 + phase) + .17 * np.sin(t * 87 - phase)).clip(.07, 1)
    dark = .28 * reach * np.exp(-(across / (width * 1.32)) ** 2)
    light = .64 * reach * break_up * np.exp(-((across + width * .49) / (width * .72)) ** 2)
    soaked = np.exp(-((across - .004 * np.sin(y * 90)) / (.017 + .023 * swell)) ** 2) * reach
    return dark, light, soaked


def lip_water(edges, noise_fields):
    dark = np.zeros_like(edges[0])
    light = np.zeros_like(dark)
    broad, fine = noise_fields
    for side, distance in enumerate(edges):
        horizontal = side < 2
        swell = smoothstep(.30, .80, broad if horizontal else broad[::-1])
        inner = (.005 + .009 * swell) if horizontal else (.003 + .005 * swell)
        width = .0021 + .0029 * swell
        broken = smoothstep(.48, .82, .67 * broad + .33 * fine)
        reflection = np.exp(-((distance - inner) / width) ** 2) * broken
        light = np.maximum(light, (.67 if horizontal else .45) * reflection)
        damp_lip = .24 * swell * np.exp(-((distance - inner * 1.7) / (width * 3.2)) ** 2)
        dark = np.maximum(dark, damp_lip)
    return dark, light


def water_pixels(dark, light, alpha, reflections):
    shadow = dark * (1 - light)
    opacity = light + shadow
    rgb = (np.array(reflections) * light[..., None] + np.array((69, 49, 36)) * shadow[..., None])
    rgb /= np.maximum(opacity[..., None], 1e-6)
    return rgb, opacity * alpha


def leaves(art):
    pixels = np.asarray(alpha_image(art / "parchment.tga", (1024, 512)), dtype=float)
    paper, water, runoff = [], [], []
    flow_x, flow_y = coordinates(RUNOFF)
    for side, leaf in enumerate(np.split(pixels, 2, axis=1)):
        alpha = leaf[..., 3]
        x, y = coordinates(LEAF)
        edges = edge_fields(alpha)
        rng = np.random.default_rng(5531 + side)
        broad, fine = noise(LEAF, rng, 15, 12), noise(LEAF, rng, 67, 72)
        cloud = noise(LEAF, rng, 6, 8)
        # Each leaf has three exposed lips. Water in the gutter is a
        # separate layer, so the centre stays a single fold.
        dark, light = lip_water((*edges[:2], edges[2 + side]), (broad, fine))
        channels = np.zeros_like(x)
        for shape in TRACKS[side]:
            _, _, seepage = track(x, y, shape)
            channels = np.maximum(channels, seepage)
        outline = np.asarray(Image.fromarray(alpha.astype(np.uint8)).resize(RUNOFF, Image.Resampling.BOX))
        # A standalone, full-UV mask clips the small animated drop atlas.
        save_rgba(art / f"weather-rain-leaf-{('left', 'right')[side]}.tga",
                  np.full((*outline.shape, 3), 255), outline)
        for index in FLOWING[side]:
            trough, catchlight, _ = track(flow_x, flow_y, TRACKS[side][index])
            runoff.append(water_pixels(trough, catchlight, outline, (247, 221, 185)))
        for index in range(22):
            px, size = rng.uniform(.022, .978), rng.uniform(.002, .0045)
            py = rng.uniform(.025, .11)
            if index % 3 == 0:
                py = 1 - py
            shade, shine = bead(x, y, px, py, size, size * 1.35)
            dark, light = np.maximum(dark, shade), np.maximum(light, shine)
        water.append(water_pixels(dark, light, alpha, (248, 224, 185)))

        # Amber fibers at the head and foot, diffuse seepage along the
        # runoff, and a paler reading field in the centre of each leaf.
        ragged = (cloud - .5) * .11 + (broad - .5) * .055 + (fine - .5) * .017
        head = 1 - smoothstep(.008, .12 + cloud * .105, edges[0] + ragged)
        foot = 1 - smoothstep(.018, .15 + cloud * .15, edges[1] + ragged)
        side_wet = 1 - smoothstep(.008, .13 + broad * .052, np.minimum(*edges[2:]) + ragged)
        depth = np.maximum.reduce((.86 * head, .82 * foot, .69 * side_wet))
        mottling = smoothstep(.21, .83, .67 * cloud + .33 * broad)
        depth = (.64 * depth + .25 * mottling + .11 * channels).clip(0, 1)
        reflectance = .96 - .32 * depth + .024 * (fine - .5)
        reading_field = 1 - smoothstep(.22, .62, depth)
        amber = np.array((.74, .66, .53)) + reading_field[..., None] * np.array((.055, .065, .090))
        color = linear_rgb(leaf[..., :3]) * amber * reflectance[..., None]
        paper.append((srgb(color), alpha * (.77 + .17 * depth)))
    for name, coats in (("paper", paper), ("water", water)):
        rgb, opacity = zip(*coats)
        save_rgba(art / f"weather-downpour-{name}.tga", np.concatenate(rgb, axis=1), np.concatenate(opacity, axis=1))
    bake_runoff(art, runoff)


def bake_runoff(art, cells):
    atlas_rgb = np.zeros((1024, 1024, 3))
    atlas_alpha = np.zeros((1024, 1024))
    x, y = coordinates(RUNOFF)
    guard = smoothstep(.002, .014, np.minimum.reduce((x, 1 - x, y, 1 - y)))
    for index, (rgb, opacity) in enumerate(cells):
        left, top = (index % 4) * RUNOFF[0], (index // 4) * RUNOFF[1]
        region = np.s_[top:top + RUNOFF[1], left:left + RUNOFF[0]]
        atlas_rgb[region] = rgb
        atlas_alpha[region] = opacity * guard
    save_rgba(art / "weather-downpour-runoff.tga", atlas_rgb, atlas_alpha)

    x, y = coordinates((64, 256))
    # The leading ridge is narrow and the film behind it feathers out over
    # most of the packet. The entire mask moves without changing its size.
    shoulder = .41 * smoothstep(.015, .69, y)
    crest = .60 * np.exp(-((y - .73) / .122) ** 2)
    alpha = (shoulder + crest) * (1 - smoothstep(.70, .985, y))
    alpha *= smoothstep(.012, .045, np.minimum(x, 1 - x))
    save_rgba(art / "weather-downpour-wave.tga", np.full((*alpha.shape, 3), 255), alpha * 255)


def cover(art):
    alpha = np.asarray(alpha_image(art / "board-outline.tga", BOARD).getchannel("A"), dtype=float)
    x, y = coordinates(BOARD)
    rng = np.random.default_rng(1770)
    broad, detail = noise(BOARD, rng, 37, 26), noise(BOARD, rng, 118, 94)
    edges = edge_fields(alpha)
    dark, light = lip_water(edges, (broad, detail))
    # This uses the common outline so all faction/level boards catch the
    # same water. Larger droplets sit at the head, foot and outer corners.
    for side in range(2):
        for _ in range(14):
            px, py, size = rng.uniform(.018, .982), rng.uniform(.016, .057), rng.uniform(.0014, .0047)
            shade, shine = bead(x, y, px, py if side == 0 else 1 - py, size, size * 2.0)
            dark, light = np.maximum(dark, shade), np.maximum(light, shine)
    edge = np.minimum.reduce(edges)
    rim_damp = .29 * (1 - smoothstep(.017, .108, edge + .043 * (broad - .5)))
    dark = np.maximum(dark, rim_damp * (.38 + .62 * broad))
    light *= .63 * (1 - smoothstep(.03, .061, edge))
    rgb, opacity = water_pixels(dark, light, alpha, (191, 207, 220))
    save_rgba(art / "weather-downpour-cover.tga", rgb, opacity)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    destination = parser.parse_args().art
    leaves(destination)
    cover(destination)
