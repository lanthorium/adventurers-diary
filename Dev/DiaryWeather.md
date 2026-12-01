# Social Diary book and weather art

The open book uses the same leather, sewn rag-paper leaves, thread, dog-ear,
spine and cloth bookmark in every climate. Weather deposits are separate
textures over the parchment and the faction backing board, beneath the controls, ink and illustrations.
Both leaves sample the same spread, with its center exactly at the binding.
The outer edges curve asymmetrically and narrow into the corners. The painted
fibers, thread, and dog-ear come from the original spread.

## Rebuild the existing book

The worn book was built in the 26 November 2026 session
`01a21838-f1d5-7b00-bbf1-70c7f4bd3db5`. Its generation notes
`social-diary-sewn-book-prompts.md` and `social-diary-nine-patch-4k-detail.png`
(the latter is a preview) are in that session's visualizations directory.
The unshaped parchment source is `Art/Journal/parchment.tga` at `515fb56`.
Use the shipped, shaped parchment as the input for any new weather coats.

The table records the original outputs under that session's
`generated_images` directory. Exact historical builds also remain available
from Git, including parchment, spine, bookmark and the former tab plaque
at `6139223`.

| TGA | Generated PNG UUID after `exec-` | Source crop | Output dimensions and channels |
| --- | --- | --- | --- |
| `parchment` | `4ef32472-0d65-46f0-aa3d-4545a458e2f9` | Entire alpha-cutout spread | 2048 × 1024 RGBA |
| `leather` | `19bda387-1863-4039-a566-19137617ad71` | Entire board | 2048 × 1024 RGB |
| `plaque` | `d6abc01d-6dd6-40d0-bdb6-411c063cecd2` | `2172x376+0+172` | 1024 × 256 RGBA |
| `spine` | `ac8b3167-9e05-4d25-9872-de40b9154135` | `254x2172+234+0` | 128 × 1024 RGBA |
| `bookmark` | `24613b9a-bef6-46b9-9ca5-b6ad37a7d668` | `400x984+162+1188` | 128 × 256 RGBA |

ImageMagick conversion uses `-crop <crop> +repage` when specified,
then `-resize <dimensions>!`, `-depth 8`, `-type TrueColorAlpha` for RGBA
or `-type TrueColor` for RGB, `-compress None` and
`-define tga:image-origin=TopLeft`.

If recreating the underlying art, use the surviving PNG or TGA as the image
reference. The original brief called for two flat hand-painted light flax
rag-paper leaves with abraded edges, true alpha outside the paper, a straight
center fold with three irregular brown binding stitches, one small curled
top-right corner, and a dried tide mark low on the right. The second pass
straightened the fore-edges to within about 16 source pixels of the canvas
on a 1536-pixel-wide generation and kept wear at the outside margins. The
dark umber board had worn corner repairs. The spine revealed frayed brick-red
and khaki threads at the head and a smaller dark tuft at the foot. The narrow
burgundy bookmark had a slanted torn end with two distinguishable threads.

### Shape the leaf outlines

Take the unshaped 2048 × 1024 spread from `515fb56`. With Python and Pillow,
apply the inset curves to its four outer margins.

```powershell
python Dev/shape_diary_paper.py <unshaped-parchment.tga> Art/Journal/parchment.tga --contact-shadow Art/Journal/paper-shadow.tga
```

The script keeps the original fibers along the contour, with the deformation
fading out before it reaches the reading field or sewn gutter. The renderer
uses the resulting alpha for the plain stock as well as the shaded edges.
After reshaping the parchment, run `python Dev/bake_diary_edges.py` to fit
the page-stack rims to the new outline. Rebake the five weather coats so
their alpha follows it too.

### Rebuild the index tabs

```powershell
python Dev/bake_diary_tabs.py
```

The script uses Pillow and NumPy to crop grain from the shipped leather and
parchment. It writes `Art/Journal/index-tab.tga` as a 512 × 128 RGBA atlas,
with the recessed leather tab on the left and the raised paper tab on the
right. The renderer tints the leather using each section's ribbon dye. Both
cells extend beneath the top edge of the leaves and are readable on either
faction's backing board.

## Rebuild the weather textures

Use the six material PNGs in the weather source archive, or use the original
`exec-<uuid>.png` files in the 29 November 2026 generation session
`01a2280c-89bb-7913-8f93-9210a66ea856`. Rename the outputs as shown.
The input files are independent flat material samples. The clear sample
normalizes color and texture between generations.

| Input | Generated PNG UUID after `exec-` |
| --- | --- |
| `clear.png` | `7a839611-b0b6-4772-a44b-51a0562281ac` |
| `rain.png` | `3ae2661d-7549-479e-b7b8-f4d9c63950b5` |
| `frost.png` | `ecaab9f5-98de-4024-b540-38870f8c2266` |
| `snow.png` | `08d52207-cc3d-4967-bc4c-808a6dfb8879` |
| `sandstorm.png` | `305ee4d2-0943-4f47-9f8d-2f09051835a6` |
| `miscellaneous.png` | `b0bc0a8a-c37e-41a8-9c82-386aed7574d8` |

Run from the addon root with Python, Pillow and NumPy.

```powershell
python Dev/bake_diary_weather.py <directory-of-source-pngs>
```

To compare a rebuild without overwriting the shipped textures, copy
`parchment.tga` into a staging directory and pass that directory in `--art`.
The script writes uncompressed top-left 8-bit-per-channel RGBA TGAs.
The spread coats are 1024 × 512, the backing-board coats are 512 × 256,
and the five exposure masks are 256 × 256. The fixed frost-fern mask is
512 × 256. Both spot masks are 64 × 64.
The baker subtracts the clear swatch from each donor. The spread coat
uses the original paper color, grain and alpha cutout. It preserves the
paper's luminance in the reading field except for localized wet darkening,
which is limited to keep the writing readable.
The backing coat uses translucent reflected color, so the material and
hardware of either faction's board show through at every level.
The baker generates the exposure and spot masks, including the branching
frost pattern. Identical inputs and dependency versions produce identical
output.

### Prompts for replacement donors

Use ImageGen in landscape 2:1 for the paper donors. Ask for a straight-on
flat material swatch of one continuous sheet of pale light flax rag paper,
edge to edge. Keep the middle 84% by 88% quiet and readable. Ask for subtle
paper fibers and broad faint mottling. Exclude text, binding, silhouettes,
borders, center seam, folds, perspective, tabletop, objects, illustrations
and central shadows. Give each variant the corresponding direction.

- **Clear** uses warm ivory and honey beige with very faint golden bleaching by the top edge.
- **Rain** adds subdued blue-gray slate at the outside corners and irregular soft water tide marks low at the edge.
- **Frost** adds silver-blue light and delicate frost-fern traces at the upper outside corners.
- **Snow** adds small irregular deposits of fresh powdered snow, thin warm-white grains with very soft silver-blue shadows caught in the upper and outer paper fibers. Keep the shapes distinct from frost ferns.
- **Sandstorm** adds fine ochre dust at the bottom and outer edges, with a suggestion of wind-combed grains and subdued color.
- **Miscellaneous** adds restrained sage-gray diffused wash and cloudy paper marbling at the outer corners.

Check alpha in every output. Read the result at the diary's normal scale
on both faction boards, with small muted labels and page controls visible. Reuse `D:\texlive\2025\bin\windows\texluajit.exe tests/run.lua paper_grain`
on this workstation, or `luajit tests/run.lua paper_grain` elsewhere.

## Rebuild the full-exposure finishes

Use the six PNGs in `parchment-weather-sources.zip` in the 29 November 2026
visualization output `01a2280c-89bb-7913-8f93-9210a66ea856`. Archive SHA-256
`7ba4953a32ea211c1f535296d34b5bdb33773d8b3a81f567600b905543263bd3`.
These are the two parchment leaves cropped from the previously generated
plates. To reproduce the crop from the original files, resize each to
928 × 624 with Lanczos and crop from (28, 40) to (900, 608). In the
872 × 568 result, the seam is at x = 362.

| Cropped source | Original ImageGen PNG UUID after `exec-` |
| --- | --- |
| `rain.png` | `6c4b583f-ab6e-4610-8dbe-006095f6589f` |
| `snow.png` | `5aea5e9c-7daf-4e47-bb2b-e6efcc3db491` |
| `frost.png` | `ade55430-8197-4260-8e1f-bb69ff589fc7` |
| `sandstorm.png` | `540b4e9e-2527-4f08-91a3-5a852b5dea2f` |
| `miscellaneous.png` | `05352cb0-3f7b-4f40-bf1e-0e880e7936b9` |

For new donors, use `dry.png` as the ImageGen edit target. Generate one
large orthographic image of the two blank leaves per weather. Keep the
original seam, page edges, and reading space. Show soaked fibres and
small beads for rain, and a diffuse gray film for haze. Resize the
registered leaves to 872 × 568 before baking. The archive also retains
the earlier frost, snow, and sand donors.

```powershell
python Dev/bake_diary_finishes.py path/to/unpacked-sources
```

The paper bake transfers the donor's color and relief onto the original
parchment atlas and uses a luminance floor to protect ink contrast. Fine
detail feathers at the crop boundaries. Rain also samples the generated
paper relief. The original paper supplies the grain and silhouette.

The current frost coats come from `Dev/bake_diary_rime.py` during this
bake. The parchment and board each seed crystals from their own cutout.
The exposed edges and corners grow longer branching rime. Fine ice grains
form a thin glaze across the warm paper. The center seam keeps the
original stitching. The separate board coat carries cool rime over the
faction colors. The existing two-stage frost masks reveal the edges
before the rest of each material.

The moving rain detail is a separate `weather-rain-traces.tga` texture.
Its eight rows are different surface-water paths. Each row contains
16 frames in 64 × 64 cells. The first frames show the contact point.
Short tracks pinch off where the water catches in the grain. Longer
tracks leave a tapered, broken reflection behind the moving head. The
art uses translucent shadows and catchlights over the actual paper.
The companion `weather-spot-wet-paths.tga` holds eight matching 64 × 64
absorption masks. A short path wets a small patch around the contact
point. A longer path wets the fibers under its runoff. Rebuild both
atlases with `python Dev/bake_rain_traces.py`.

The airborne Haze layer uses `weather-fog-wisps.tga`. Rebuild the four
patches and their shared perimeter mask with `python Dev/bake_diary_fog.py`.
Each atlas cell fades to transparent before its edges. The shared mask
feathers the drift within a small margin around the book. The patches sit
above the book artwork and below writing and controls. They move on separate
paths and thin at different times. The weather controls their overall opacity.

Rain, sand, and snow use separate `weather-gutter-*.tga` atlases, each
with two 64 × 512 buildup cells. Rain's pool rims feather into the leaves,
and the parchment cutout is baked into the rain and sand atlases. Their strips
meet at the fold with the same atlas coordinate. The snow cells each span the
binding as a single texture. Their soft edges fade before the head and foot
of the book. Each stitch cap keeps
its full shape as it builds, with the lower part of the thread still visible.
Run `python Dev/bake_diary_finishes.py --rain-gutter-only` to rebuild only
the rain gutter. A staging folder passed to `--art` needs `parchment.tga`.

`Dev/bake_diary_sand.py` makes the sand from fine, matte mineral grains.
The paper takes on a warm, even film with denser deposits at the fore
edges and foot. The independent gutter finish gathers grit beside the
stitches. Sustained storms reveal `weather-sand-drifts.tga`, with shallow
pockets around those same stitches and along the lower page lips. The
film and banks have the parchment silhouette baked into their alpha.
The banks stay in place as their coverage fades.

`weather-sand-gusts.tga` contains three feathered ribbons of airborne
grains. Each sweeps across the spread below the ink and fades at both ends.
The ribbons reuse the two full-UV parchment outlines used by raindrops.
Active storm intensity drives the moving sand. It fades within a few
seconds after the storm weakens, while the sheltered pockets last much
longer. A clear desert can leave settled dust in the gutter.
Run `python Dev/bake_diary_finishes.py --sand-only` to rebuild the four sand
textures. For a staging bake, pass `--art` with a folder containing
`parchment.tga`.

`Dev/bake_diary_snow.py` builds the current Snow coats and caps as part of
this bake. The paper lips and board use their own outlines to catch
rounded, grainy deposits. The reading field gets scattered flakes over
warm paper. The board snow breaks into short drifts across the upper rail.
The six filled cells in `weather-snow-tabs.tga` give each tab a distinct
cap. They occupy a four-column, two-row atlas of 256 × 32 cells. Each cap
follows its tab width, feathers into the stock crest, and ends above the
labels. Tab and stitch deposits build and fade with the Snow preview and
the live exposure.

The baker builds transparent surface overlays from the same material
recipes for every faction and decade. The cover and index stock share
one overlay in book coordinates. Snow adds the separately anchored tab
caps. For donor-based finishes, the three painted stitches sample a
strip of the board coat over the dry thread within the leaf atlas. The map
has its own overlay, with deposits gathering along its folds. These
overlays use seeded grain and authored frost branches. To rebuild them,
the gutter atlases, and the reveal masks without the parchment
donors, omit the source argument.

For a staging build, copy `board-outline.tga` and
`weather-frost-ferns.tga` into the output folder and use `--art`. Include
`parchment.tga` when baking the leaf finishes as well.

The baker also writes a 512 × 256 two-stage mask atlas per weather and a
1024 × 512 map atlas with three populated cells. The map cells contain the
same style of weather in sheet coordinates, with folds at the sheet mesh's
crease positions. The map atlas puts the reveal directly in the texture's
alpha so each crop stays registered to its own bent facet.

## Exposure behavior

Heavy rain separates the wet fibers, standing water, and moving water.
`weather-downpour-paper.tga` darkens the fibers, with amber tide marks at
the head and foot and diffuse staining along runoff channels.
`weather-downpour-water.tga` holds small pools and intermittent glints at
the page lips. `weather-downpour-cover.tga` darkens the shared board outline
and catches light at a few wet edges. `weather-downpour-runoff.tga` holds
six narrow, fixed paths with the leaf cutouts baked in. A single moving
`weather-downpour-wave.tga` mask reveals each feathered crest and tail.
Each track has its own travel time, length, and starting phase. The two
`weather-rain-leaf-*.tga` masks give the small animated drops a full-UV
outline for each leaf. Ink draws above all of these layers, and the same
overlays fit all faction and level boards.

Run `python Dev/bake_diary_downpour.py` to regenerate these textures.
For a staging bake, pass `--art` and copy `parchment.tga` and
`board-outline.tga` into that directory. The baker uses seeded
variations and fixed runoff coordinates. The composed reference sets
the proportions and lighting of the water. The live leaves and board
supply the silhouettes.

The reveal masks sample in full journal coordinates. Ordinary rain and sand apply
the main diary coat to the exposed leaves. Weather that also affects the
cover samples a separate material overlay there. A raindrop or snow
deposit reveals the material through a fixed alpha mask at the landing
point. Hits at the same site renew the reveal using the strongest opacity
as each hit settles and fades.
For rain, the site also selects a deterministic water path. The bright
surface trace plays inside the landing area with its geometry fixed and
fades as the stationary absorption mask darkens. Overlapping hits can
refresh the visible trace independently of the damp mark. The broad
paper finish takes over as the leaves finish soaking. The parchment
mask clips the moving water and the ink draws above it.
Weather sits beneath the ink and control labels. Sustained exposure
crossfades two fixed, feathered reveal regions into a full-surface finish.
The regions stay registered while fading. The arrival order favors the
gutter for rain, edges and veins for frost, the head and folds for snow,
windward streaks for sand, and soft fields for haze. Local rain and snow
marks give way to the broad coat as it finishes.

The loose sighting map samples the stage atlas in sheet coordinates. Its
weather bends with the existing map mesh. Weather on printed terrain
is restrained so geographic labels remain legible. The margins take a
stronger coat, while the pins, legends and controls stay above it.

Weather intensity sets the time needed to reach full coverage. Cold
climates can reach the full frost finish under clear skies. When weather
changes, the coats share one opacity budget while receding exposure
reveals less of the material, leaving the early region visible longest.
Rain and sand each use a gutter layer with its own buildup and recovery.
They share the weather observation and elapsed time with the page effect.
Rain intensity limits how much water the fold holds, so drizzle can soak
the paper over time while leaving shallow runs in the crease. Pooled water
drains before the paper dries. Sand gathers faster in the crease and
lingers there after the exposed paper clears. The Rain, Sandstorm, and
Fade out previews exercise the same behavior.

Live rainfall raises the heavy layers from intensity 0.65 to 0.94.
The surface water builds faster than the deeper saturation and drains
first when rainfall eases. Small drops fade over their fixed footprints,
leaving a darker absorbed mark for several seconds even on saturated
paper. A drop keeps its original timing when the rain stops. The long
waves in progress finish and fade along their paths, and the wet fibers
dry more slowly. The **Heavy rain** and **Fade out** previews use the same
timers.

The live observer samples swimming and submersion once a second, even with
the diary closed. Surface swimming caps wetness at 35%. One submersion reading
raises it partway. Continued readable submersion fills the remaining amount
over roughly five seconds. Surfacing keeps the moisture accumulated underwater.
The first dry reading starts the timer, and re-entry starts from the wetness
still present. Loading gaps and unreadable samples add no exposure time.
A full soak takes three minutes to dry. Two faint trails run once along the
outer parts of the leaves. Water gathers below the three stitches and at
three points along the cover lip. Each bead holds its shape as it comes into
view, then releases and fades within the first few seconds. The exposed sheen
fades by 38 seconds and pools by 95. Fold and foot dampness lasts to 180 seconds.
Surface wetness takes up to a minute to clear. Ongoing rain retains its own
exposure. A per-character wetness and exit timestamp restore the remaining
effect on reload. Time spent offline counts as drying.

**Surface swim** and **After a dive** under **Settings → Interface → Developer
→ Weather preview** start at the moment of leaving water. Surface swimming
leaves a lighter, visible wash across each leaf that lasts one minute at 1×
or 7.5 seconds at 8×. A dive saturates the stock more deeply. Uneven tide
marks gather at the foot, with stronger absorption toward the fold. A thin,
broken reflection follows the actual paper outline. A separate texture
follows the low points at the foot and inside the crease.

Each immersion texture includes its leaf cutout. The drying atlas
`weather-soaked-drying.tga` also has its nested absorption masks baked into
the alpha channel. It uses the top row for the margins and the bottom row
for the fold and foot, with one cell per leaf in each row. Each pass keeps
the same paper grain and can fade without applying a cropped mask in-game.
`weather-soaked-beads.tga` supplies three shapes, with
attached beads on the top row and rounded drops on the bottom row. The cover
coat uses the shared board outline across faction and level variants.
Run `python Dev/bake_diary_soaked.py` to rebuild the immersion atlases. For a
separate bake, pass `--art` with a folder containing `parchment.tga` and
`board-outline.tga`.

- **Rain** darkens the fibers quickly and dries gradually over a longer
  tail. A fixed mottled mask lets faint dampness build between the drops,
  and water collects and drains independently along the fold.
- **Snow** becomes visible more slowly and lingers before fading. A faint
  scalloped mask reveals powder down from the head of the book.
- **Frost** grows inward from the rim in known cold zones, including their
  child maps. A moving exposure mask uncovers more of each fixed fern as
  the surface chills.
- **Sandstorm** builds a matte film over the pages and banks of sand along
  the fold and foot. Clear weather in Tanaris and
  Silithus raises the dust level to 18% of full exposure. That leaves a
  trace in the crease until an active storm adds more material.
- **Miscellaneous** adds drifting fog over the subtle page wash. Reported
  weather intensity sets the fog opacity. Duskwood and the Swamp of Sorrows
  carry a lighter outdoor mist even under clear skies. The **Haze** preview
  shows the full effect, and taking shelter lets the fog thin out.
- **Clear** lets active weather recede while local climate still applies.

Taking shelter or entering an instance lets the existing treatment recede.
Weather and zone observations keep advancing exposure while the book is
stowed. A change first advances the old conditions to the observation
time, then updates the targets. Only the visible book paints textures.
Reopening shows the accumulated coats and the deposits that still survive.
World loading lets existing exposure recede until conditions can be
sampled again. The effects exist only for the running session.

**Weather preview** in Settings → Interface → Developer uses the same build-up and
recovery as live weather. Storm previews build from a clear book. The
swimming and diving previews start after leaving water and begin drying at
once. Choose **Fade out** to let a storm effect clear in place. The preview follows
you between diary tabs. Choosing **Live weather** or closing the diary ends
the preview. **Weather preview speed** adjusts buildup, motion, and fading
from 0.5× to 8× and keeps the selected speed for the session. The actual
exposure continues to accumulate in real time.

The client reports a weather type and numeric intensity, so elapsed time
starts at the first observation in the current session. The sampler bounds
intensity to 0–1 and checks once per second between weather and zone events.
Paper Texture Intensity controls the effect. At zero, all coats and spots
are hidden. Elevation was considered. The client's Z coordinate represents
the character position, and meaningful snow coverage would require a
calibrated local terrain or snowline reference. [Forever Weather API](https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/WeatherScriptDocumentation.lua) · [Forever UnitPosition API](https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitDocumentation.lua#L2567)
