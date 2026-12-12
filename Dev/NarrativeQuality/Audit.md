# Narrative test coverage audit

Scope is the local addon at `23df7734`, including CI, test entry points,
development previews, replay inputs, generated output and existing
acceptance documentation. The production paths below were traced from
the TOC into their readers. Runs and their limits are recorded in
[Findings](Findings.md).

| Existing coverage | What it exercises | What a green result cannot establish |
| --- | --- | --- |
| [Harness](../../tests/harness.lua), [registry](../../tests/run.lua), [WoW mock](../../tests/wowmock.lua), [CI](../../.github/workflows/tests.yml) and [release](../../.github/workflows/release.yml) | Most files boot the TOC, simulate WoW APIs and dispatch addon events after login. Others call storage or render internals with stipulated records. Each registered file gets a fresh mock. CI also runs Node correction cases. Memory/time guards and locale smoke checks catch failures of different kinds. | The count of assertions mostly measures technical behavior, stems and fixture coverage. Locale mode checks for execution errors and softens English assertions. Mock frames, font measurement, secret values, timers and UI callbacks are approximations. The timed guard can end the run before later files execute. |
| [Quest lifecycle](../../tests/quest_lifecycle.lua), [combat stories](../../tests/combat_stories.lua), [resurrections](../../tests/resurrections.lua), [trade](../../tests/trade.lua), [NPC commerce](../../tests/npc_commerce.lua), [reading sources](../../tests/reading_sources.lua) | Overlapping, late and duplicate event capture, roles and exact sources. Valuable event-to-fact checks. Some interaction fixtures construct derived rows intentionally to test consumers. | A constructed aid row shows what a reader does with that receipt. It cannot prove the client exposes the meter data or that its adapter produced that row. A quest acceptance, visible party or same-named NPC cannot substitute for an established result. |
| [Dated Copy](../../tests/outing_copy.lua), [writer replay](../../tests/writer_replay.lua), [writer proof](../../tests/writer_proof.lua), [editorial contributions](../../tests/editorial_contributions.lua) | Whole passages through normal Copy with actual dated selection, note anchors, chronology, Details, repair and adjacent-outing callbacks. Existing cases such as Wetlands reproduce linked combat and quest evidence, with assertions about shared rules. | Coverage is rich but frequently checks positive sentence fragments independently. An entry can contain every required fragment and still read as consecutive reports. Some writer tests take phrases for their semantic role, while others use exact strings to protect previously shipped wording or guard a specific repair. |
| [Relationships](../../tests/relationships.lua), [subject memory](../../tests/subject_memory.lua), [creatures](../../tests/creature_history.lua), [NPC milestones](../../tests/npc_milestones.lua) and [subject histories](../../tests/subject_histories.lua) | Prepared native-style tooltip hooks, several weeks of relationships, owner and timing boundaries, same-name and roster controls, correction/erasure, NPC ranking and actual Memoir writing and UI Copy. Tests already address some historical continuity and individuality, especially repeated grouping versus confirmed shared work. | Separate fixtures cannot show whether the same person's tooltip, dated Copy and Memoir agree in source and outcome, or make appropriate differences in selection. Exact prose in `relationships.lua` can reward “more than once” or a fixed pair of activity sentences despite valid alternatives. Distinct outcomes and chronology have coverage. Composing a characteristic recollection across mixed histories has less. |
| [Publication](../../tests/published_book.lua), [history archive](../../tests/history_archive.lua), [legacy transfer](../../tests/legacy_diary.lua), [shared history](../../tests/shared_history.lua), [long book](../../tests/fixtures/MultiDayClaims.lua) | Revision pins, source masking, durable identities, isolated owners, migrations, settled correction, deletion and exact reread behavior. The 30-day fixture attempts to check full publication, reload, exact note and source-bound Copy. | Exact unchanged text is appropriate outside a repaired dependency. It does not certify the text's quality. The 30-day runner stopped on a pre-existing Copy/row comparison on the pinned checkout. Its later expectations were unavailable as baseline evidence for this change. |
| [Gameplay replay](../Replay/README.md), [capabilities](../Replay/Capabilities.md), [recorder tests](../../tests/replay_recorder.lua), [synthetic scenarios](../Replay/scenario.test.mjs), [correction bundles](../Replay/review.test.mjs) | Recorded SDR1–5 and fictional SDR6 drive production capture, timers, dated selection and Copy. Traces, retained evidence, renderer claims and decisions can be inspected separately. Recorder parsing, anonymization and correction bundle generation provide essential protections. | Strong diary review mechanics with limited tooltip/Memoir output. A recorder trace omits raw chat, some combat/recap inputs and native timing or secret-value behavior. A planned scenario annotation is separate from delivered input and retained evidence. |
| [WriterProof](../WriterProof/README.md), [compositional replay and fixtures](../Compositional/), [Life History preview](../LifeHistory/README.md), [quest passage compile](../QuestPassages/README.md) | WriterProof has real settled and repaired Copy paths, plus a separate evidence-only 30-date corpus. Compositional corpora exercise a narrower planner/publication API. Life History is a development preview. Quest passage tooling checks qualifiers and the source catalogue. | Prototype/evidence output and approved passage text cannot stand in for the corresponding shipped surface. The two 30-date tools test different things. Catalogue text proves context only where the character's own record establishes the referenced action. |
| [Golden comparison](../../tests/golden/golden.sh), [UI dump](../../tests/uidump.lua), [reading-flow acceptance](../DiaryReadingAcceptance.md), [reading cost](../../tests/diary_click_work.lua) | Change detection across rows, test data, layout and storage, performance guards, and explicit native and player checklists. Golden scripts generate the snapshots on demand. | An identical snapshot can preserve mediocre wording unchanged. A diff measures change regardless of quality. Historical acceptance reports refer to their producing revision and native gaps. |

## What to preserve

- Keep exact labels, localized templates with specified grammar contracts,
  copied note bytes, durable IDs and scopes, settled wording outside a
  factual repair, return navigation, migrations, privacy/erasure and
  performance checks. The new framework leaves those suites in place.
- Treat prose comparisons as diagnostics. In existing tests with exact
  narrative sentences, separate the important role, result, sequence,
  heading and publication contract from incidental realization when
  that test next needs changing. Preserve useful original reproductions.
- A fixed sentence can be a valid regression guard. For example, the
  published correction test compares an exact supported substitution while
  keeping all independent wording stable. A tooltip assertion that expects
  generic recurrence enforces an incidental choice if any grounded, more
  distinctive recollection would have met the reader's need.

## What the additional suite measures

The ford fixture repeats the same source history across dated Copy, expanded
Details, unit tooltips and Memoir. Controlled changes to owner, actor,
receipt, knowledge, and evidence volume distinguish retention, selection
and output. The narrow text probes accept several realizations. They detect
specific hazards and cannot establish the quality or factual coverage of
every line. The rubric requires a reader to judge whether the complete
sequence conveys the supported experience. The held-out and archived
traces provide different production-path controls and avoid adjudicating
every case against the same sample templates.
