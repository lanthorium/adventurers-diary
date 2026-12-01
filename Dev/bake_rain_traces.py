"""Bake short water paths over rough parchment into a transparent flipbook."""

import argparse
from pathlib import Path

import numpy as np

from bake_diary_weather import coordinates, save_rgba, smoothstep


CELL, FRAMES = 64, 16
# Each path has its own contact point, vertical run, lateral drift, bow and
# head radii. Most drops pin in the grain. A few follow a longer crease.
PATHS = (
    (0.47, 0.43, 0.034, -0.012, 0.006, 0.068, 0.057),
    (0.54, 0.43, 0.057, 0.018, -0.008, 0.057, 0.058),
    (0.49, 0.38, 0.104, -0.041, 0.012, 0.079, 0.059),
    (0.53, 0.38, 0.135, 0.042, -0.012, 0.070, 0.062),
    (0.59, 0.28, 0.286, -0.156, 0.012, 0.064, 0.076),
    (0.46, 0.40, 0.075, 0.011, 0.008, 0.063, 0.080),
    (0.49, 0.32, 0.193, 0.036, -0.020, 0.077, 0.074),
    (0.59, 0.26, 0.390, -0.185, 0.027, 0.067, 0.086),
)
SHADOW = np.array((87, 61, 40))
LIGHT = np.array((255, 249, 228))


def paint(frame, index, path):
    start_x, start_y, run, slope, bow, rx, ry = path
    x, y = coordinates((CELL, CELL))

    def center(along):
        return start_x + slope * along + bow * np.sin(np.pi * along)

    head_x, head_y = center(frame), start_y + run * frame
    nx, ny = (x - head_x) / rx, (y - head_y) / ry
    radius = np.hypot(nx, ny)
    body = 1 - smoothstep(0.78, 1.08, radius)
    rim = np.exp(-((radius - 0.81) / 0.18) ** 2)
    direction = (0.72 * nx + 0.40 * ny) / np.maximum(radius, 0.1)
    edge_shadow = rim * smoothstep(-0.1, 0.82, direction)
    catchlight = rim * smoothstep(0.22, 0.92, -direction)
    dark = 0.12 * body + 0.26 * edge_shadow
    pin = np.exp(-((nx + 0.36) / 0.39) ** 2 - ((ny + 0.49) / 0.31) ** 2)
    light = np.maximum(0.78 * catchlight, 0.88 * pin)

    if run >= 0.10:
        # Runoff leaves a tapered film behind the moving head. Paper fibers
        # interrupt the reflection along one edge of the translucent track.
        along = (y - start_y) / run
        track = x - center(np.clip(along, 0, 1))
        reach = smoothstep(-0.015, 0.08, along) * (1 - smoothstep(frame - 0.012, frame + 0.025, along))
        behind = np.clip(frame - along, 0, 1)
        width = 0.014 + 0.013 * smoothstep(0, 0.34, along) - 0.009 * behind
        trail = np.exp(-((track + width * 0.12) / width) ** 2) * reach
        broken = 0.48 + 0.32 * np.sin(along * 23 + index) + 0.20 * np.sin(along * 57 - index * 2)
        glint = np.exp(-((track + width * 0.79) / 0.020) ** 2) * reach * broken.clip(0, 1)
        dark = np.maximum(dark, 0.26 * trail)
        light = np.maximum(light, 0.66 * glint)

    shadow_opacity = dark * (1 - light)
    alpha = light + shadow_opacity
    # Store straight alpha so the refractive highlights can composite over
    # both dry and already damp fibers without a colored background.
    color = (LIGHT * light[..., None] + SHADOW * shadow_opacity[..., None]) / np.maximum(alpha[..., None], 1e-6)
    return color, alpha * 255


def damp_shape(index, path):
    start_x, start_y, run, slope, bow, _, _ = path
    x, y = coordinates((CELL, CELL))
    along = np.clip((y - start_y) / run, 0, 1)
    center = start_x + slope * along + bow * np.sin(np.pi * along)
    # The soft footprint extends along the runoff into the fibers at its
    # endpoint. A pinned drop instead wets a small, ragged, nearly round area.
    spread = 0.18 if run < 0.10 else 0.13
    distance = np.hypot((x - center) / spread, (y - start_y - run * along) / 0.16)
    paper = 0.13 + 0.07 * np.sin(y * 77 + x * 25 + index) + 0.05 * np.sin(x * 129 - y * 39)
    return (1 - smoothstep(0.19, 1.25, distance + paper)) * 255


def bake(output, damp_output):
    rgb = np.empty((CELL * len(PATHS), CELL * FRAMES, 3))
    alpha = np.empty(rgb.shape[:2])
    for index, path in enumerate(PATHS):
        rows = slice(index * CELL, (index + 1) * CELL)
        for frame in range(FRAMES):
            columns = slice(frame * CELL, (frame + 1) * CELL)
            rgb[rows, columns], alpha[rows, columns] = paint(frame / (FRAMES - 1), index, path)
    save_rgba(output, rgb, alpha)
    damp = np.concatenate([damp_shape(index, path) for index, path in enumerate(PATHS)])
    save_rgba(damp_output, np.full((*damp.shape, 3), 255), damp)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "Art" / "Journal" / "weather-rain-traces.tga"
    parser.add_argument("--output", type=Path, default=default)
    output = parser.parse_args().output
    bake(output, output.with_name("weather-spot-wet-paths.tga"))
