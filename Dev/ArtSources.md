# Adventurers Diary artwork sources

The addon ships textures under `Art/`, fonts and licences under `Fonts/`, and imported dungeon maps under `Vendor/DungeonCrawlerForever/`. Terrain and icons from the game are referenced by file ID or client texture path.

For local rebuilds, keep editable masters under `Dev/ArtSources/`.

| Directory | Source files |
| --- | --- |
| `book/` | Parchment, leather, spine, bookmark, map edge and photo mounts |
| `map-icons/` | Painted map-pin sheets |
| `boards/` | Faction board paintings and `diary-faction-board-textures.zip` |
| `weather/` | Weather source archives, `material-originals/` and `parchment-originals/` |
| `creature-habitats/` | Source landscapes for the five habitat textures |
| `illustrations/` | Drawing masters, reference captures and art direction research |

See [book and weather rebuilds](DiaryWeather.md) and [faction-board rebuilds](BoardArt.md) for crops, dimensions and commands. The local development archive holds the original source files and their provenance.

Use the [illustration style guide](IllustrationStyle.md) for diary drawings and illustrations.

Run `python Dev/bake_location_art.py` with Pillow and NumPy to rebuild the Date archive’s location art from the E01–E65 PNG masters in `illustrations/screenshot-redesigns-2026-12-06/masters/` under the local art archive. The archive’s `sources.json` records the screenshot, viewpoint, and drawing hand for each study. The baker writes 32-bit TGAs to `Art/Journal/Chapters/` and its `Stamps/` directory. Only the ink is in the texture. The Date archive supplies the paper. Each header uses the centre 512 × 170 strip and each stamp is cropped to the location’s main form.

For the complete set of 78 destinations, add `--localities Dev/ArtSources/illustrations/locality-studies-2026-12-06/masters`. That archive holds the six starting areas and seven smaller destinations from the research roster that needed their own illustrations. Their filenames match the shared-map artwork in `UI/Style/Art.lua`.

Local builds can load prepared Cartography textures from `Art/Cartography/`. Public packages use client terrain and the available style fallbacks.
