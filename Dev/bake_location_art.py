"""Bake the diary's place illustrations and calendar stamps."""

import argparse
import re
from pathlib import Path

import numpy as np
from PIL import Image


INK = (74, 45, 32)
HEADER_SIZE = (512, 256)
# The strip is centred vertically. Archive.lua samples exactly this region.
STRIP_SIZE = (512, 170)
STRIP_TOP = (HEADER_SIZE[1] - STRIP_SIZE[1]) // 2
RESTORE_STEM = {
    "un-goro-crater": "ungoro-crater",
    "shen-dralas": "shendralas",
    "outdoor-dalaran": "dalaran",
    "rut-theran-village": "ruttheran-village",
    "rog-mar": "rogmar",
}


def smooth_edge(distance, width):
    parameter = np.clip(distance / width, 0, 1)
    return parameter * parameter * (3 - 2 * parameter)


def feather(alpha, left, right, top, bottom):
    height, width = alpha.shape
    x, y = np.arange(width), np.arange(height)
    fade_x = smooth_edge(x, left) * smooth_edge(width - 1 - x, right)
    fade_y = smooth_edge(y, top) * smooth_edge(height - 1 - y, bottom)
    return Image.fromarray(np.uint8(np.rint(alpha * fade_x * fade_y[:, None] * 255)))


def ink_density(source):
    with Image.open(source) as image:
        if abs(image.width / image.height - 3) > 0.02:
            raise ValueError(f"Expected a wide study at {source}")
        luma = np.asarray(image.convert("L").resize(STRIP_SIZE, Image.Resampling.LANCZOS), dtype=float)
    # The upper-left reserve has unworked stock. Use it as the paper white,
    # then discard its grain and use the same dilution scale for every scene.
    paper = np.percentile(luma[5:24, 19:201], 75)
    return np.clip((paper - luma - 6) / 140, 0, 1)


def write_texture(path, size, alpha, offset):
    # A single RGB ink value even under zero alpha avoids pale fringes when
    # the client filters the texture. Only the alpha carries the drawing.
    texture = Image.new("RGBA", size, (*INK, 0))
    channel = Image.new("L", size)
    channel.paste(alpha, offset)
    texture.putalpha(channel)
    texture.save(path, orientation=-1)


def bake(masters, output, localities=None):
    sources = sorted(masters.glob("e[0-9][0-9]-*.png"))
    if [path.stem.split("-", 1)[0] for path in sources] != [f"e{i:02}" for i in range(1, 66)]:
        raise ValueError("Expected exactly the E01–E65 location masters")
    textures = {}
    for source in sources:
        stem = source.stem.split("-", 1)[1]
        textures[RESTORE_STEM.get(stem, stem)] = source
    if localities is not None:
        extra_sources = sorted(localities.glob("*.png"))
        if not extra_sources:
            raise ValueError(f"Expected locality masters at {localities}")
        for source in extra_sources:
            if source.stem in textures or not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", source.stem):
                raise ValueError(f"Invalid or duplicate locality texture name: {source.name}")
            textures[source.stem] = source
    stamps = output / "Stamps"
    stamps.mkdir(parents=True, exist_ok=True)
    for stem, source in textures.items():
        filename = f"{stem}.tga"
        density = ink_density(source)
        header = feather(density ** 1.08, left=34, right=21, top=28, bottom=19)
        write_texture(output / filename, HEADER_SIZE, header, (0, STRIP_TOP))

        # A stamp shows the major form on the right, where the composition
        # reserves its darkest marks. Keep a bare margin for calendar rotation.
        focus = feather(density[:, -204:] ** 0.72, left=26, right=14, top=14, bottom=18)
        focus = focus.resize((56, 47), Image.Resampling.LANCZOS)
        write_texture(stamps / filename, (64, 64), focus, (4, 8))


if __name__ == "__main__":
    repo = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--masters", type=Path, default=repo / "Dev/ArtSources/illustrations/screenshot-redesigns-2026-12-06/masters")
    parser.add_argument("--localities", type=Path, help="Directory of starting-area and smaller-place masters")
    parser.add_argument("--output", type=Path, default=repo / "Art/Journal/Chapters")
    args = parser.parse_args()
    bake(args.masters, args.output, args.localities)
