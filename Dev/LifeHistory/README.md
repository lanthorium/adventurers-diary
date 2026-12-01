# Life history development preview

With a development build loaded, open `/sd lifehistory`. The reader opens a
continuous document and provides indexes for dates, adventures, people,
places and keepsakes. The indexes point to the same document and its
source-backed blocks. Text-size and column controls reflow the reading
position. Bookmarks in this preview last for the current login.

The preview reads retained quest cycles, recorded flights and boat
arrivals, resurrections, encounter notes, confirmed trades, equipment
observations, first-item milestones and dungeon visits. Each adapter
follows the existing owner, occurrence and provenance keys. Missing trade
consideration supplies no gift claim. A dungeon visit with a saturated
detail list carries a coverage note.

## Development baseline

This slice was built on local `main` at `8bd9978`. The architectural
package and the available storytelling, cohesion and integration
evidence describe other revisions. Current trade capture already
passes a confirmed row and both observed sides under a stable trade ID.
The prototype uses that row, and links equipment only where the
observed item copy and the transfer match. The current dungeon source
still coupled outcome inference to the loot detail cap. Its outcome
check now runs even when the detail list is full.

## Source contract

Register a reader with `History.RegisterSource`. Its arguments are a
character GUID and an emitter. Give each accepted occurrence a stable
source key, owner, experience key, scene, event time and validated
plain facts. Register localized realization for its kind with
`History.RegisterKind`. The realizer receives the fact snapshot.
Positive consideration, actual outcomes and authored notes use
separate fields.

The publisher accounts for accepted occurrences with a block and its
source reference. Equal replay is idempotent. A conflicting occurrence
or an unwritable block prevents its experience from being published.
The result is complete for the admitted facts in that edition. The
retained legacy lists still bound how much earlier evidence exists.

## Remaining gates

The exact `4.2.4-local.14` archive and completed technical correctness
report are still needed for the baseline reconciliation. Feature parity,
durable storage, migration, retirement of the current narrators and
faithful book pagination need later stages. The supplied long-day
specimen remains a design fixture. Native rendering and client
capabilities also need validation before cutover.

Run the focused mock suite with
`luajit tests/run.lua life_history life_history_transfer life_history_dungeon pad_life_history dungeon_run`.
