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

Local builds can load prepared Cartography textures from `Art/Cartography/`. Public packages use client terrain and the available style fallbacks.
