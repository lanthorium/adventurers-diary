"""Bake four feathered fog patches for the diary's air layer."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

from bake_diary_weather import coordinates, save_rgba, smoothstep


CELL = 512, 256
# The patches range from a long, low bank over the binding to shorter
# curls that cross a small area of parchment.
PROFILES = (
    (.49, -.06, .082, .108, 1.25),
    (.49, .27, .085, .132, 3.85),
    (.45, -.32, .055, .103, 6.20),
    (.51, -.36, .099, .146, 2.75),
)


def bake_wisp(index, profile):
    midpoint, slope, bend, breadth, phase = profile
    x, y = coordinates(CELL)
    rng = np.random.default_rng(7638 + index * 121)

    def cloud(columns, rows):
        pixels = Image.fromarray(np.uint8(rng.random((rows, columns)) * 255))
        return np.array(pixels.resize(CELL, Image.Resampling.BICUBIC)) / 255

    broad, curls = cloud(8, 5), cloud(25, 12)
    center = midpoint + slope * (x - .5) + bend * np.sin(x * 7.3 + phase)
    center += .11 * (broad - .5) + .043 * (curls - .5)
    width = breadth * (.70 + .46 * broad + .21 * curls)
    drift = np.exp(-((y - center) / width) ** 2)
    veil = np.exp(-((y - center + .061 - .075 * curls) / (width * 1.72)) ** 2)
    curls = .54 + .46 * smoothstep(.29, .85, .65 * broad + .35 * curls)
    edge = np.minimum.reduce((x, 1 - x, y, 1 - y))
    guard = smoothstep(.031, .165, edge)
    length = smoothstep(.037, .19, x) * (1 - smoothstep(.80, .96, x))
    alpha = (.75 * drift + .22 * veil) * curls * guard * length
    tone = np.array((178, 197, 221)) + np.maximum(drift * .69, veil * .27)[..., None] * np.array((78, 55, 29))
    return tone, alpha * 255


def bake(output):
    cells = [bake_wisp(index, profile) for index, profile in enumerate(PROFILES)]
    alpha = np.block([[cells[0][1], cells[1][1]], [cells[2][1], cells[3][1]]])
    rgb = np.concatenate((np.concatenate((cells[0][0], cells[1][0]), axis=1),
                          np.concatenate((cells[2][0], cells[3][0]), axis=1)), axis=0)
    save_rgba(output, rgb, alpha)
    x, y = coordinates((256, 256))
    guard = smoothstep(.005, .041, np.minimum(x, 1 - x))
    guard *= smoothstep(.005, .061, np.minimum(y, 1 - y))
    save_rgba(output.with_name("weather-fog-guard.tga"), np.full((*guard.shape, 3), 255), guard * 255)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "Art" / "Journal" / "weather-fog-wisps.tga"
    parser.add_argument("--output", type=Path, default=default)
    bake(parser.parse_args().output)
