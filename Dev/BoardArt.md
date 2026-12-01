# Faction backing board art

The painted board sits behind the open journal leaves. Alliance uses slate-blue
cloth, tobacco leather and squared brass. Horde uses oxblood hide, rawhide ties
and hammered iron. Each decade adds a repair and retains the earlier work.
The two boards use the same nine-slice layout as the original journal.

The approved source archive is `diary-faction-board-textures.zip` in the
`diary-faction-boards` visualization output from 29 November 2026. Its SHA-256 is
`627b90f067ab38b3235bfd99827dee14cb2ba34386c799947b682d771b0a3641`.
It contains the four individually generated 1774 by 887 source paintings and
the fourteen registered stage PNGs. Its `compose_boards.py` can recreate those
PNG stages from the starter and finished painting for each faction.

Extract the archive, then run the packer from the addon's development checkout
with Python 3 and ImageMagick 7 on the command path.

```powershell
python Dev/pack_board_art.py path/to/diary-faction-boards
```

The packer reads the approved PNGs in `alliance` and `horde`. It writes
`Art/Journal/Boards/<faction>-0.blp` for levels 1–9, then `-1.blp` through
`-6.blp` for the later decades. Use `--output` to build to a separate directory
for comparison.

The build resamples the 2:1 art to 2048 by 1024 with Lanczos and builds a
complete opaque DXT1 mip chain down to 1 by 1 using cluster-fit compression.
The packer wraps the DDS data in a BLP2 header, the same format as the
shipping dungeon atlas tiles. The original PNGs retain the full art for
future edits. [ImageMagick's DDS encoder](https://github.com/ImageMagick/ImageMagick/blob/main/coders/dds.c) · [BLP2 format layout](https://github.com/FernandoS27/WhiteoutLib/blob/master/docs/BLP_FILE_FORMAT_SPECIFICATION.md#5-blp2-header)

The journal applies the shared `Art/Journal/board-outline.tga` alpha mask to
all nine slices, including the neutral fallback. Its four curves follow the
painted shoulders in the journal's 928 × 624 layout. Run the weather baker
described in [DiaryWeather.md](DiaryWeather.md) to regenerate the outline.
The same baker clips the cover weather coats and settled droplets to that
silhouette.

Run `python Dev/bake_diary_close.py` to regenerate the diary's close fitting.
It writes `Art/Journal/journal-close.tga` with four 64 × 64 cells for normal,
pressed, disabled, and a translucent hover reflection. Both factions use
the same fitting and the close button's original hit area.
