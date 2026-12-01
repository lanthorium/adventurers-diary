#!/usr/bin/env python3
"""Package the faction backing board PNGs as the addon's opaque BLP2 textures."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import struct
import subprocess


WIDTH, HEIGHT = 2048, 1024
DDS_HEADER_SIZE = 128
BLP_TABLE_ENTRIES = 16
BLP_PALETTE = bytes(1024)
BLP_HEADER_SIZE = 148 + len(BLP_PALETTE)
DECADES = ("01-09", "10-19", "20-29", "30-39", "40-49", "50-59", "60")
DEFAULT_OUTPUT = Path(__file__).resolve().parents[1] / "Art" / "Journal" / "Boards"


def mip_sizes(width, height):
    sizes = []
    while True:
        sizes.append(((width + 3) // 4) * ((height + 3) // 4) * 8)
        if width == height == 1:
            return sizes
        width, height = max(1, width // 2), max(1, height // 2)


def encode(source):
    # DDS and BLP2 use the same DXT1 payload. Let ImageMagick handle the
    # resampling and block compression, then reframe those bytes for WoW.
    dds = subprocess.run([
        "magick", "-limit", "thread", "2", str(source), "-alpha", "off",
        "-filter", "Lanczos", "-resize", f"{WIDTH}x{HEIGHT}!",
        "-define", "dds:compression=dxt1", "-define", "dds:cluster-fit=true",
        "dds:-",
    ], check=True, stdout=subprocess.PIPE).stdout

    if len(dds) < DDS_HEADER_SIZE or dds[:4] != b"DDS " or dds[84:88] != b"DXT1":
        raise ValueError(f"{source}: expected a classic DXT1 DDS")
    height, width = struct.unpack_from("<II", dds, 12)
    count, = struct.unpack_from("<I", dds, 28)
    sizes = mip_sizes(WIDTH, HEIGHT)
    data = dds[DDS_HEADER_SIZE:]
    if (width, height) != (WIDTH, HEIGHT) or count != len(sizes) or len(data) != sum(sizes):
        raise ValueError(f"{source}: expected {WIDTH}x{HEIGHT} with a complete mip chain")

    offsets = []
    cursor = BLP_HEADER_SIZE
    for size in sizes:
        offsets.append(cursor)
        cursor += size
    padding = [0] * (BLP_TABLE_ENTRIES - count)
    # Version 1, DXT compression, zero alpha bits, DXT1, generated mipmaps.
    header = struct.pack("<4sI4BII", b"BLP2", 1, 2, 0, 0, 1, width, height)
    return header + struct.pack("<32I", *offsets, *padding, *sizes, *padding) + BLP_PALETTE + data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Unpacked design archive with alliance/ and horde/")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()

    boards = {
        f"{faction}-{i}.blp": args.source / faction / f"board-{decade}.png"
        for faction in ("alliance", "horde")
        for i, decade in enumerate(DECADES)
    }
    for source in boards.values():
        if not source.is_file():
            parser.error(f"missing board source: {source}")

    # Finish every encode before writing the destination set.
    with ThreadPoolExecutor(max_workers=4) as workers:
        textures = list(workers.map(encode, boards.values()))
    args.output.mkdir(parents=True, exist_ok=True)
    for name, data in zip(boards, textures):
        (args.output / name).write_bytes(data)
    print(f"Packaged {len(textures)} {WIDTH}x{HEIGHT} boards in {args.output}")


if __name__ == "__main__":
    main()
