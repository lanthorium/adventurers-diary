# Diary place studies

The normal Diary reader uses two original warm-ink place studies, stored as transparent 512 × 128 TGA textures under `Art/Journal/Studies/`. The page uses recorded landmark identities to select a study. The subjects are chart-style interpretations. The drawing leaves viewpoint, weather, local activity and the player’s sightline open.

| Study | Reference for the subject | Drawing brief |
| --- | --- | --- |
| Westfall Lighthouse | The Classic [Westfall map and area catalogue](https://classic.warcraftdb.com/data/zone/1436) identifies the landmark. The [Classic player map capture](https://github.com/Questie/Questie/issues/1025) identifies its coastal position. | A lighthouse emblem with a rocky footing and a few short water marks. Use broad brown pen contours, selective hatching and bare paper. |
| Red Rocks | The [Forever Mulgore area data](https://classicwowforever.com/zones/mulgore/) identifies Red Rocks. The [original-era atlas index](https://ptgmedia.pearsoncmg.com/imprint_downloads/brady/connected/wowatlas/RegionalIndices_hr.pdf#page=51) locates it on a hill. | A low, layered outcrop and sparse grass in warm brown ink. Leave settlement, burial objects and site geometry unspecified. |

Both originals were made individually with the built-in ImageGen tool from the brief above. The transparent masters are in the local archive at `Dev/ArtSources/illustrations/place-studies/`. The build cropped the empty margins, converted the paper values to transparent brown ink, reduced the drawing to a 460 × 112 box, then centred it on a 512 × 128 transparent canvas. No source pixels were copied into the shipped files.

## Contextual place studies

An outing without a landmark drawing or dated return can show one panoramic illustration from the Date archive. A settled stop or an atlas observation can select the illustration for a supported shared-map destination. A recorded landing or road endpoint can support the regional illustration. The location and dated place study caption sit over the faded artwork in the relevant passage. The [archive artwork register](ArtSources.md) covers the original masters and export process.

## Dungeons

Dungeon floor artwork continues to use the addon's pinned Dungeon Crawler Forever data and art. The base print is a reference chart. Its overlaid marks use the recorded visit and supported encounter sites. The dated sequence works without a floor texture or a verified entrance position.
