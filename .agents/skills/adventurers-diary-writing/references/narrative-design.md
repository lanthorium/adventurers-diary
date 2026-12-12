# From history to recollection

Imagine opening the book months later. What would bring this person, place
or undertaking back to mind? What changed, and how far can the adventurer
tell the story? A perfectly accurate list of actions in first person can
still fail this test. Write down the answer in terms of the experience
before choosing words. Sometimes the best answer is to leave the line out.

## Reconstruct before writing

These are decisions to distinguish in the existing code. Several can live
in the same function. They need no new saved tables or mandatory pipeline.

| Decision | Question to resolve |
| --- | --- |
| Observation | What did the game expose, to which character, when and with what gaps? Reconcile duplicate signals without losing separate occurrences. |
| Attributed action | Who did what to whom? Which exact records support the role, attempt, object and outcome? A witness, a party member and a participant can all be different people. |
| Episode | Which actions belong to one experience? Follow the supported undertaking, company, interruptions and outcome. Leave an unknown purpose or ending open. |
| Development | What changed from a known earlier state? Look for a discovery, a new capability, a return, a setback, a resolution or a change of scale. A first observation alone cannot establish a lifetime first. |
| Personal interpretation | What can this adventurer recognise across those experiences? Derive a pattern only from distinct, relevant episodes in scope. Keep its supporting facts recoverable. |
| Narrative plan | For this reader and surface, choose the central idea, necessary context, order, callback, ending and omissions. Decide what belongs in lookup. |
| Realised prose | Express the chosen meaning naturally in the locale. Keep attribution, uncertainty, time and the evidence behind every claim intact. |

Repeated shared journeys can make someone familiar. Repeated work together
can become a shared habit. Duplicate observations of one journey or a string
of roster appearances cannot establish either pattern of shared activity.
Never infer affection, intent, danger, gratitude, causation or feelings from
frequency, proximity or sequence. A directed thank-you can establish thanks
without establishing what prompted it. If removing one source breaks the
pattern, fall back to the remaining deed or silence.

## What has the journal already told?

Keep three questions separate. What happened? What significance did it
acquire for this character? What has this edition already said about it?
The first comes from the history. The second can change as new experiences
accumulate. For the third, check the selected claims in the preceding main
reading. A candidate left in Details, an unrelated tooltip and the order in
which someone opened pages cannot establish that the story introduced it.

For example, the day I take on an errand can leave it open. Weeks later,
the hand-in may need just enough of a reminder to recognise the errand.
Read that page on its own too. If the object is unclear, name it again.
If the journal never introduced the errand, let the delivery stand on its
own. A later Memoir can show why a once ordinary stop mattered without
giving the earlier entry hindsight.

When a callback depends on an earlier introduction, bind it to that
edition and the supporting sources. Derive context from the existing
reading and publication machinery. On removal or correction, check the
dependent wording as well as the facts. Preserve independent settled
passages. Never turn mention history into a second collection of events.

## Choose for the reader

| Surface | Editorial decision |
| --- | --- |
| Dated diary | Follow the meaningful experience in time. Keep the setup needed to understand a turn and its supported outcome together. An ordinary detail can carry a quiet day. |
| Character tooltip | Answer “How do I know this person?” Prefer a distinctive shared moment or a recognisable pattern. Add another line only when it contributes something different. Preserve explicit labels and notes. |
| NPC recollection | Recall what happened with this NPC and why it mattered in the undertaking. Distinguish the seller, teacher and recipient. A sighting supplies none of those roles. |
| Memoir | Look across outings for lasting developments and memorable episodes. Choose representative moments that make a change visible, with a way back to their sources. |
| Profession history | Show a discovery, skill gained, practice that changed, or something made and put to use. Keep ordinary shopping, batches and prices available for lookup. |
| Travel history | Let a discovery, return or evidenced errand give the journey shape. An arrival can stand alone. Leave gaps in the route and in company open. |
| Details, timelines and Statistics | Preserve precise lookup, attribution and useful counts under existing privacy and retention rules. Omission from prose leaves the underlying history intact. |

### Fictional examples of selection

A receipt for a buckle recipe from Mara may belong only in Details.
Learning the recipe changes what I can make. If I later forge the
buckles, the dated entry can follow
that work and the profession history can connect learning to practice.
Only credit Mara with teaching if a recorded lesson names her as the teacher.
Only connect a later handoff to those particular buckles with exact-copy
evidence. The Memoir might keep the achievement and omit the purchase.
Remove the lesson and reassess each claim independently.

Suppose I quested with Elin on several outings and she later brought me
back to life at the mill. Her tooltip can recall the deed at the mill.
The diary can carry it through to our return to the task if both of us
resumed it. Another roster sighting adds little. If all I have is her name
in the party and my recovery, leave the rescuer unidentified.

### Compose the account

Choose the smallest detail that makes the moment recognisable. Introduce
people, places, enemies and items once while the reference stays clear.
Name them again when company changes or two objects could be confused.
Join connected actions with a precise verb or transition. Break at a
change of subject, a real interruption or a note. Recall an earlier moment
only when it makes the present one clearer. Let a changed outcome, role or
setting change the emphasis and sentence shape. Neither random synonyms
nor a fixed opening such as “I remember” or “A familiar face” supplies a
reason to remember someone.

## Find the production owner

Follow the affected path from [load order](../../../../AdventurersDiary.toc)
to the visible result. Design proposals, development previews and test
fixtures can illustrate a goal. Verify what the shipped modules actually do.

- **One history.** The selected book's [graph](../../../../Core/HistoryStore.lua)
  owns the retained records. Use [History](../../../../Core/History.lua)
  for owner-scoped queries, typed subjects and canonical source references.
  Bind the exact child, role or field when it matters. A matching name,
  timestamp, display index or sentence cannot identify a source. Extend
  the owning feature if a needed observation is genuinely missing.
- **Time and ownership.** Separate when something happened from when the
  book knew it. Respect [knowledge revisions](../../../../Core/HistoryRevisions.lua),
  reading cutoffs, sharing, hiding, withdrawal and erasure. Later knowledge
  may inform a retrospective within its scope. Keep it out of an earlier
  voice. Rebuild derived indexes and invalidate cached readings on changes.
  Check stale, archived and cross-character paths. Follow the repository
  migration rules for any change to saved meaning.
- **Selection and composition.** Follow feature contributions into
  [Prose](../../../../UI/Journey/Text/Prose.lua),
  [Narrative](../../../../UI/Journey/Text/Narrative.lua) and the dated
  [scene plan](../../../../UI/Journey/Text/ScenePlan.lua). Some paths
  prepare candidate wording early. Keep eligibility and selection based
  on meaning and sources. Keep capture identity, chapter boundaries,
  dated headings and receipt groups independent where their evidence differs.
  Reuse [typed meanings](../../../../Core/CompositionalMeaning.lua)
  and [composition](../../../../UI/Journey/Text/Compositional.lua) where
  supported. Preserve fallbacks. Combining sentences must never promote
  a receipt from Details or lose a chosen ending.
- **Distinct readings.** Trace [unit tooltips](../../../../UI/Blizzard/Tooltip.lua)
  through [prepared readings](../../../../Core/SubjectMemory.lua) to
  [relationships](../../../../UI/Words/RelationshipStory.lua) or
  [creature and NPC memories](../../../../Features/CreatureHistory/Reading.lua).
  Check [subject histories](../../../../UI/Journey/SubjectHistory.lua) and
  [Memoir selection](../../../../Core/Memoir.lua) for longer accounts.
  Share evidence, role definitions and supported connections. Preserve each
  reader's scope, space and purpose. Keep hover work bounded.
- **Published text.** [PublishedBook](../../../../Core/PublishedBook.lua)
  preserves wording and source-bound claims. Bind the actual emitted spans
  and their dependencies. Never mine generated text for gameplay evidence.
  Ordinary rereads keep settled wording. Exercise correction and erasure
  through the addon so dependent claims change while independent outcomes,
  notes and links survive. Keep explicit regeneration separate from repair.
  Only the player refreshes a real settled entry through the in-addon workflow.

Fix the earliest decision that produces the wrong reading. Prefer a reusable
relationship between facts, a selection rule or a grammatical construction
over another scenario paragraph. Localised forms and approved quest passages
can express supported meaning. They cannot establish what the player did.
Extend contracts only for a demonstrated gap. Verify the result with the
[regression guide](writer-regressions.md#evidence-of-completion).
