"""Bake parchment weather plates and reusable cover, thread and map overlays."""

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

from bake_diary_rime import bake_frost_board, frost_paper
from bake_diary_sand import bake_sand_drifts, bake_sand_gusts, bake_sand_gutter, bake_sand_paper
from bake_diary_snow import bake_snow_board, bake_snow_gutter, bake_snow_tabs, snow_paper
from bake_diary_weather import COVER_SIZE, SIZE, coordinates, linear_rgb, save_rgba, smoothstep, srgb


PARCHMENT = (872, 568)
LEAVES = (0, 362, PARCHMENT[0])
GUTTER_SIZE = (64, SIZE[1])  # 32 texels from each half of the parchment atlas
STITCH_POSITIONS = (0.173, 0.468, 0.762)
LUMA = np.array((0.2126, 0.7152, 0.0722))

# Paper tint, luminance floor, donor wash and relief gain.
FINISHES = {
    "rain": ((-22, -19, -14), 0.64, 1.30, 1.65),
    "frost": None,  # The frost coat is authored against the actual outlines.
    "snow": None,  # Deposited powder follows the outlines and exposed lips.
    "sandstorm": None,  # Fine dust is authored directly on the dry stock.
    "miscellaneous": ((-11, -3, -10), 0.86, 1.16, 0.55),
}


def plate(path):
    with Image.open(path) as source:
        if abs(source.width / source.height - PARCHMENT[0] / PARCHMENT[1]) > 0.02:
            raise ValueError(f"{path}: expected both parchment leaves in the dry reference proportions")
        return source.convert("RGB").resize(PARCHMENT, Image.Resampling.LANCZOS)


def blur(image, radius):
    return np.asarray(image.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32)


def weather_delta(dry, donor):
    # Reject the geometry the image model repainted. Smooth color shifts carry
    # the weather cast. Only low-amplitude, local detail comes from the donor.
    wash = np.clip(blur(donor, 3.4) - blur(dry, 3.4), -56, 56)
    relief = (blur(donor, 0.6) - blur(donor, 2.4)) - (blur(dry, 0.6) - blur(dry, 2.4))
    return wash, relief


def leaf_delta(delta, *, feather=False):
    leaves = []
    for left, right in zip(LEAVES, LEAVES[1:]):
        # Extrapolate the material effect at the book seams and curled corners.
        # This keeps seams, repairs, and hardware tied to the original textures.
        top, outer, seam = 18, 15, 13
        interior = delta[top:-top, left + outer:right - seam]
        mode = "edge"
        if feather:
            # Specular details cannot be stretched across the blank padding
            # at a fold or paper edge. Give them an unobtrusive cutout.
            height, width = interior.shape[:2]
            y, x = np.mgrid[:height, :width]
            distance = np.minimum(np.minimum(x, width - 1 - x), np.minimum(y, height - 1 - y))
            interior = interior * smoothstep(0, 9, distance)[:, :, None].astype(np.float32)
            mode = "constant"
        field = np.pad(interior, ((top, top), (outer, seam), (0, 0)), mode=mode)
        leaf = [
            np.asarray(Image.fromarray(field[:, :, channel]).resize((SIZE[0] // 2, SIZE[1]), Image.Resampling.BILINEAR))
            for channel in range(field.shape[2])
        ]
        leaves.append(np.stack(leaf, axis=-1))
    return np.concatenate(leaves, axis=1)


def stage_masks(name, sheet=False):
    x, y = coordinates((256, 256))
    edge = np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y))
    spine = np.abs(x - 390 / 928)
    if sheet:
        spine = np.minimum(np.abs(y - 0.5), np.minimum(np.abs(x - 1 / 3), np.abs(x - 2 / 3)))
    crevice = 1 - smoothstep(0.006, 0.095, spine)
    noise = (np.sin(x * 41 + y * 19) + np.sin(x * 17 - y * 33)) * 0.035
    if name == "rain":
        pools = (0.67 * np.exp(-((x - 0.24) / 0.24) ** 2 - ((y - 0.79) / 0.32) ** 2)
                 + 0.53 * np.exp(-((x - 0.78) / 0.28) ** 2 - ((y - 0.41) / 0.25) ** 2))
        arrival = np.maximum(crevice * 0.88, pools + 0.15 * y) + noise
    elif name == "frost":
        veins = 0.05 + 0.05 * np.sin(x * 80 + 4 * np.sin(y * 21) + y * 55)
        arrival = np.maximum(1 - smoothstep(0.015, 0.34, edge), 0.85 * crevice) + veins + noise
    elif name == "snow":
        arrival = np.maximum(0.86 - y + 0.1 * np.sin(x * 8 + 1.3), 0.79 * crevice) + noise
    elif name == "sandstorm":
        wind = 0.88 - 0.69 * x + 0.09 * np.sin(y * 16 + x * 8) + 0.11 * y
        arrival = np.maximum(wind, 0.78 * crevice + 0.14 * y) + noise
    else:
        arrival = 0.50 + 0.25 * np.sin(x * 8 + 0.5) * np.cos(y * 5 - 0.2) + noise

    early = smoothstep(0.48, 0.80, arrival)
    developed = smoothstep(0.14, 0.62, arrival)
    return early, np.maximum(early, developed)


def resize_field(values, size=COVER_SIZE):
    image = Image.fromarray(values.astype(np.float32))
    return np.asarray(image.resize(size, Image.Resampling.BILINEAR))


def bake_stages(output, name, ferns):
    early, developed = stage_masks(name)
    if name == "frost":
        # The leaves inherit the authored fern branches during the frost onset.
        early = np.maximum(early * 0.44, np.asarray(ferns) / 255)
        developed = np.maximum(early, developed)
    mask = np.concatenate((early, developed), axis=1)
    white = np.full((*mask.shape, 3), 255)
    save_rgba(output / f"weather-reveal-stages-{name}.tga", white, mask * 255)


def authored_overlay(name, *, sheet=False):
    """A translucent material laid over the original art."""
    x, y = coordinates(COVER_SIZE)
    rng = np.random.default_rng(114 if sheet else 63)

    def noise(width, height):
        values = Image.fromarray(np.uint8(rng.random((height, width)) * 255))
        return np.asarray(values.resize(COVER_SIZE, Image.Resampling.BICUBIC)) / 255

    mottles, clusters, grit = noise(13, 9), noise(86, 56), noise(360, 185)
    ledge = 1 - smoothstep(0.01, 0.13 + 0.035 * mottles, np.minimum(y, 1 - y))
    lip = 1 - smoothstep(0.008, 0.075 + 0.025 * mottles, np.minimum(x, 1 - x))
    if sheet:
        fold = np.minimum(np.abs(x - 1 / 3), np.abs(x - 2 / 3))
        lip = np.maximum(lip, 0.6 * (1 - smoothstep(0.004, 0.055, fold)))
    rim = np.maximum(ledge, lip)
    specks = smoothstep(0.63, 0.96, grit) * (0.3 + 0.7 * clusters)
    if name == "rain":
        # A dark, broken sheen with pinpricks at the brighter wet ridges.
        streak = noise(26, 112)
        shine = smoothstep(0.65, 0.94, streak) * smoothstep(0.42, 0.78, clusters)
        shine *= 0.35 + 0.65 * rim
        base, highlight = (35, 32, 28), (186, 195, 189)
        detail = 0.69 * shine + 0.25 * specks
        alpha = 0.15 + 0.25 * mottles + 0.23 * shine
    elif name == "frost":
        crystal = rim * clusters
        base, highlight = (137, 160, 169), (222, 232, 232)
        detail = np.maximum(crystal, specks * 0.7)
        alpha = 0.10 + 0.21 * rim + 0.17 * specks + 0.50 * crystal
    elif name == "snow":
        drift = rim * smoothstep(0.17, 0.86, 0.53 * mottles + 0.47 * clusters)
        base, highlight = (177, 184, 180), (243, 241, 226)
        detail = np.clip(drift * 0.78 + specks * 0.84, 0, 1)
        alpha = 0.04 + 0.56 * drift + 0.46 * specks
    elif name == "sandstorm":
        ripple = 0.5 + 0.5 * np.sin(120 * y + 3 * mottles + 5 * x)
        drift = np.maximum(lip * (1 - 0.75 * x), ledge * (0.3 + 0.7 * y))
        base, highlight = (135, 103, 66), (217, 176, 117)
        detail = np.clip(specks + 0.65 * ripple * clusters, 0, 1)
        alpha = 0.07 + 0.36 * drift * clusters + 0.50 * specks
    else:
        base, highlight = (94, 101, 89), (175, 181, 161)
        detail = mottles
        alpha = 0.09 + 0.21 * mottles

    if sheet:
        # The renderer reduces opacity again over printed terrain. Let the
        # blank outer margins and folds retain more of the deposited texture.
        alpha *= 1 + 0.48 * rim
    else:
        # Index stock shares the board's coordinates and sits under its coat.
        # Keep the weather finer along the head where the labels are small.
        alpha *= 0.68 + 0.32 * smoothstep(0.052, 0.085, y)
    rgb = np.array(base) + detail[:, :, None] * (np.array(highlight) - base)
    return rgb, np.clip(alpha, 0, 0.90)


def bake_sheet(output, name, rgb, alpha):
    # The folded sheet samples its own effect atlas. The cropped texture
    # alpha follows each bent facet without a second, unbent mask frame.
    cells = Image.new("RGBA", (COVER_SIZE[0] * 2, COVER_SIZE[1] * 2))
    masks = (*stage_masks(name, sheet=True), np.ones((256, 256)))
    for index, coverage in enumerate(masks):
        opacity = resize_field(coverage) * alpha * 255
        cell = Image.fromarray(np.rint(np.dstack((rgb, opacity))).clip(0, 255).astype(np.uint8))
        cells.paste(cell, ((index % 2) * COVER_SIZE[0], (index // 2) * COVER_SIZE[1]))
    cells.save(output / f"weather-sheet-{name}.tga", orientation=1)


def bake_overlays(output):
    with Image.open(output / "board-outline.tga") as image:
        # Keep sampling one texel inside the antialiased book-edge cut.
        outline = image.getchannel("A").resize(COVER_SIZE, Image.Resampling.BOX)
        outline = outline.point(lambda alpha: 255 if alpha == 255 else 0)
    with Image.open(output / "weather-frost-ferns.tga") as image:
        ferns = image.getchannel("A")

    stage_ferns = ferns.resize((256, 256), Image.Resampling.LANCZOS)
    board = {}
    for name in FINISHES:
        if name == "frost":
            bake_frost_board(output)
        elif name == "snow":
            bake_snow_board(output)
        else:
            rgb, alpha = authored_overlay(name)
            if FINISHES[name] is not None:
                board[name] = rgb, alpha
            save_rgba(output / f"weather-cover-finish-{name}.tga", rgb, alpha * 255, outline=outline)
        bake_stages(output, name, stage_ferns)
        bake_sheet(output, name, *authored_overlay(name, sheet=True))
    bake_sand_gutter(output, STITCH_POSITIONS, load_parchment(output))
    bake_sand_gusts(output)
    bake_rain_gutter(output)
    bake_snow_gutter(output, STITCH_POSITIONS)
    bake_snow_tabs(output)
    return board


def bake_rain_gutter(output):
    width, _ = GUTTER_SIZE
    x, y = coordinates(GUTTER_SIZE)
    x = (x - 0.5) * width
    rng = np.random.Generator(np.random.PCG64(154))
    # Preserve the established rain seed after moving the dust recipe out.
    rng.bit_generator.advance(40 * 330)

    def texture(columns, rows):
        field = Image.fromarray(np.uint8(rng.random((rows, columns)) * 255))
        return np.asarray(field.resize(GUTTER_SIZE, Image.Resampling.BICUBIC)) / 255

    breaks = texture(5, 21)
    bend = 3.2 * (texture(1, 18) - 0.5)
    gap = np.abs(x - bend)
    # Keep the cord itself legible. Deposits are allowed to bank immediately
    # beside it and through the rest of the gap between the stitches.
    thread = 1 - smoothstep(6, 16, np.abs(x))
    stitch_y = np.minimum.reduce([np.abs(y - anchor) for anchor in STITCH_POSITIONS])
    beside = 1 - 0.8 * thread * (1 - smoothstep(0.006, 0.016, stitch_y))
    # Water follows the crease, widening at irregular low points. Short
    # broken rims sit inside the wet fibers so the pools taper into paper.
    depth = np.maximum.reduce([
        0.55 * np.exp(-((y - 0.116) / 0.038) ** 2),
        0.79 * np.exp(-((y - 0.277) / 0.074) ** 2),
        0.80 * np.exp(-((y - 0.543) / 0.057) ** 2),
        np.exp(-((y - 0.895) / 0.091) ** 2),
    ])
    meniscus = 2.0 + 12.0 * depth * (0.70 + 0.30 * breaks)
    pools = (1 - smoothstep(meniscus - 2.8, meniscus + 3.8, gap)) * smoothstep(0.12, 0.65, depth)
    thread_flow = (1 - smoothstep(1, 5, gap)) * (0.38 + 0.62 * breaks)
    reflections = 0.56 * breaks + 0.44 * texture(9, 87)
    inner_rim = meniscus - 2.1 + 1.7 * (breaks - 0.5)
    highlight = 1 - smoothstep(0.12, 2.7, np.abs(x - bend - inner_rim))
    highlight *= smoothstep(0.37, 0.68, depth) * smoothstep(0.48, 0.76, reflections)
    glints = (1 - smoothstep(0.1, 1.8, np.abs(x - bend - 2.3))) * smoothstep(0.65, 0.81, reflections)
    highlight = np.maximum(highlight, glints * 0.33)
    alpha = 0.21 * thread_flow + 0.44 * pools + 0.25 * highlight
    base, tip = (105, 83, 60), (227, 205, 166)
    shading = np.clip(pools * (0.12 + 0.20 * breaks) + 0.68 * highlight, 0, 1)
    rgb = np.array(base) + shading[:, :, None] * (np.array(tip) - base)
    # The atlas takes exactly 32 texels from each inner leaf edge. Bake
    # their cutout so the two runtime strips can meet without a second mask.
    center, half = SIZE[0] // 2, width // 2
    cutout = load_parchment(output)[:, center - half:center + half, 3] / 255
    tip_fade = smoothstep(0.015, 0.075, np.minimum(y, 1 - y))
    full_alpha = np.clip(alpha * beside * cutout * tip_fade, 0, 1)
    # Both cells use the same artwork. The early cell shows the more
    # sheltered part of the fold so the details do not slide as it fills.
    early_alpha = full_alpha * (1 - smoothstep(2, 7, gap))
    save_rgba(output / "weather-gutter-rain.tga",
              np.concatenate((rgb, rgb), axis=1), np.concatenate((early_alpha, full_alpha), axis=1) * 255)


def load_parchment(output):
    with Image.open(output / "parchment.tga") as image:
        return np.asarray(image.convert("RGBA").resize(SIZE, Image.Resampling.LANCZOS), dtype=np.float32)


def bake_paper(output, sources, board):
    paper = load_parchment(output)
    dry = plate(sources / "dry.png")
    dry_color = linear_rgb(paper[:, :, :3])
    dry_light = dry_color @ LUMA
    x, y = coordinates(SIZE)
    # The cord is painted into the stock. Preserve its dry color, then lay the
    # authored finish over the three stitch positions in the parchment atlas.
    stitch_x = 1 - smoothstep(0.010, 0.023, np.abs(x - 0.5))
    stitch_y = np.minimum.reduce([np.abs(y - anchor) for anchor in STITCH_POSITIONS])
    stitching = (stitch_x * (1 - smoothstep(0.007, 0.017, stitch_y)))[:, :, None]
    spine = int(COVER_SIZE[0] * (390 / 928))
    strip = slice(spine - 10, spine + 10)
    for name, grade in FINISHES.items():
        if name == "frost":
            save_rgba(output / "weather-finish-frost.tga", frost_paper(paper), paper[:, :, 3] * 0.95)
            continue
        if name == "snow":
            save_rgba(output / "weather-finish-snow.tga", snow_paper(paper), paper[:, :, 3] * 0.95)
            continue
        if name == "sandstorm":
            bake_sand_paper(output, paper)
            bake_sand_drifts(output, paper, STITCH_POSITIONS)
            continue
        tint, minimum, wash_gain, relief_gain = grade
        wash, relief = weather_delta(dry, plate(sources / f"{name}.png"))
        if name == "rain":
            # Absorption mostly changes the value of the existing
            # paper. Retain a small amount of the donor's color variation.
            wash = wash * 0.25 + (wash @ LUMA)[:, :, None] * 0.75
        local_delta = leaf_delta(wash * wash_gain)
        local_delta += leaf_delta(np.clip(relief, -16, 16) * relief_gain, feather=True)
        color = linear_rgb(paper[:, :, :3] + local_delta + tint)
        light = color @ LUMA
        lift = np.clip((dry_light * minimum - light) / np.maximum(1 - light, 0.001), 0, 1)
        color += (1 - color) * lift[:, :, None]
        trim, opacity = board[name]
        # Resample the overlay along the actual (asymmetric) book spine. This
        # is independent of the generated paper and stays in the leaf atlas.
        thread_rgb = np.stack([resize_field(channel[:, strip], SIZE) for channel in trim.transpose(2, 0, 1)], axis=-1)
        thread_alpha = resize_field(opacity[:, strip], SIZE)[:, :, None]
        thread = dry_color + (linear_rgb(thread_rgb) - dry_color) * thread_alpha
        color += (thread - color) * stitching
        save_rgba(output / f"weather-finish-{name}.tga", srgb(color), paper[:, :, 3] * 0.95)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", nargs="?", type=Path,
                        help="directory with dry.png and five parchment PNGs, omit to rebuild overlays only")
    parser.add_argument("--art", type=Path, default=Path(__file__).resolve().parents[1] / "Art" / "Journal")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--sand-only", action="store_true", help="rebuild the sand film, gutter, drifts, and gusts")
    mode.add_argument("--rain-gutter-only", action="store_true", help="rebuild the rain gutter from parchment.tga")
    args = parser.parse_args()
    if args.sources and (args.sand_only or args.rain_gutter_only):
        parser.error("the selected bake uses parchment.tga directly and takes no donor directory")
    if args.sand_only:
        paper = load_parchment(args.art)
        bake_sand_paper(args.art, paper)
        bake_sand_drifts(args.art, paper, STITCH_POSITIONS)
        bake_sand_gutter(args.art, STITCH_POSITIONS, paper)
        bake_sand_gusts(args.art)
    elif args.rain_gutter_only:
        bake_rain_gutter(args.art)
    else:
        board = bake_overlays(args.art)
        if args.sources:
            bake_paper(args.art, args.sources, board)
