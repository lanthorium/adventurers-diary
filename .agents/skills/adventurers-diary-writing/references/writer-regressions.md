# Diary writer regression guide

Use [From history to recollection](narrative-design.md) to decide what an
experience means on each affected surface. Check the relevant rows below
before changing or reviewing generated recollections. The rules
come from the twelve diary implementation audits, the review of manually
improved entries, and the later architecture and full-book replays. Use the
replay cases to carry each lesson to a different outing and across features
that share its cause. Reproduce a historical finding on current code before
treating it as a current defect.

## Find the stage that needs the change

1. **Capture and reconciliation.** Compare the observed event with what the
   addon kept. Identify the owner, actor, time, place, event identity, attempt,
   and outcome at the precision the record establishes. Reconcile duplicate
   signals inside the owning feature. Preserve ambiguous and independent
   receipts. Keep source records and any legacy fields needed by existing readers.
2. **Reading scope and scene plan.** Use the shared chapter and dated reading
   to determine what the reader is looking at. Feature writers propose facts and
   their evidence. The planner chooses the lead, chronology, groups, callbacks,
   and main and Details placement. Inspect the
   [decision trace](../../../../Dev/Replay/README.md#run-the-example-or-compare-versions)
   before changing wording to compensate for a missing or displaced fact.
3. **Realisation and repair.** Compose selected facts with shared locale
   grammar and forms. Bind each claim to the exact emitted
   span and source records as it is written. Keep feature dependencies in the
   owning feature and use existing shared writer contracts. Extend an existing
   plan or data contract when several fixtures demonstrate the same limitation.
   Verify a narrow production path before generalising a wider redesign.

## Evidence and attribution

| What the audits exposed | Shared rule and contrast to check |
| --- | --- |
| Early entries were compelling in a reconstruction even when the addon retained much less. | Reconstruct from dated observations. Make an approximate level a labelled range or one-sided bound with its basis in Details. For missing or conflicting evidence, keep the date or supported event and leave the level unassigned. Keep authored notes word for word. A date-less archive fact cannot create a dated scene or supply a personal recollection. |
| Quest instructions and catalogue passages sometimes became claims about what the player had done. | Use the quest writing for purpose and verified game context. Use recorded achievement or receipt for the player’s action. A brief, offer, acceptance, partial progress, readiness, hand-in, reward and reversal each need their own evidence. Typed quest metadata can name an item or actor. Verify the relevant attempt, content version and action-specific confirmation before saying it was collected, delivered or received. An archive can supply the outcome it actually records. A title-only hand-in supports a plain turn-in. |
| Partial collections appeared as vague progress, or an observed increase became a confident loot claim. | Use a known objective label and the recorded state. A log comparison can establish that the narrator had some of an item. Exact pickup, kill, last item, order, place, and companion credit need their corresponding observations. Check a loss or reversal, a comparison spanning travel, and a distinct attempt. |
| A quest vanished from the log, stayed ready across a transition, or later resumed. | Distinguish a readable disappearance with unknown outcome from an unreadable or missing observation. Use a fresh readable state for a readiness reminder at a meaningful transition. Preserve uncertainty across recording gaps. Only narrate a later outcome at its recorded time. |
| A native receipt and a chat line could count a craft twice, and later metadata could create a second first. | Reconcile only an unambiguous receipt, using the same observed craft attempt, matching quantities and compatible result identity in either event order. Time and matching product narrow the candidates. Keep distinct product history, first confirmed recipe use, and exact item-copy identity. Test a genuine second craft, a missing recipe, and delayed, reordered or ambiguous receipts. |
| A witness, party roster, or route observation became evidence for a deed or duration. | Separate membership, local presence, continuous travel, witness and confirmed participation. For “with them here and later there”, require location evidence at both places. Use exact duration only where observations establish it. Treat unavailable roster or presence as unknown. Keep nearby witness credit with its timed receipt, and use “we both” only for separately supported deeds. |
| A party member’s deed, a foe’s kill, or a remembered relationship supplied more certainty than the record. | Attribute credit, opposition, defeat, or aid to the recorded actor. Let relationship preferences select among supported deeds while keeping attribution, chronology and outcomes intact. A group’s result cannot establish an individual’s participation. Name and link recorded people according to the reader’s existing People and privacy rules. |
| A battleground recollection lost a change of side when it treated all mixed histories as conflicting. | Join exact sides only for the same diarist and person across distinct, ordered matches. Keep the lasting role unassigned when both sides occur. Check both orders, overlapping records, conflicting rosters, and retained matches before and after erasure in the [relationship tooltip fixtures](../../../../tests/relationships.lua). |
| An open-world attack and a later kill could be mistaken for a single exchange. | Join PvP claims by exact character and captured encounter. A readable timed action can support its own health sample, while damage totals establish participation without timing. Keep a later kill of a different opponent independent, credit tied aid at its own time, and retain both confirmed outcomes in a mutual kill. |
| Thanks, help and quest help were hard to distinguish in People history. | Classify a retained, readable incoming whisper by its direction, recipient and what the sender explicitly credits. Recognise supported expressions across languages and keep the original words. A quest link only supplies context for help when the sender credits that help. A quest mention, another recipient, a quotation, a dismissal or nearby speech does not establish that the player helped. Preserve the ordinary whisper fallback when the excerpt is restricted or has expired. A readable built-in thank-you addressed to this character supplies gratitude, with the player GUID identifying the sender and no reason established. Verify inbound, outbound, quoted, translated, expired and untargeted examples. |
| World PvP evidence could conflate an attack survived with a killing blow against somebody else, or imply who started a fight. | Keep opponent identity and each attributed action separate. An aggregate damage record can confirm attributed participation when bound to the right encounter. Opening order needs timed evidence that covers the opening. Describing pre-attack health needs a fresh sample from before that action. Survival, breaking away, a heal, lifesaving aid and a killing blow each have their own evidence. Check untargeted opponents, an existing PvE pull, multiple opponents and unknown openings. When Forever provides less, describe the narrower supported encounter. |
| Event listings, public announcements and personal results can arrive on different channels. | A calendar listing or announcement establishes the event or stated public outcome. Use attributable recorded action for participation and a confirmed result for a personal win, placement or payout. Preserve an unknown outcome when the record stops early. Check announcement-only, participation-only, and confirmed-result cases. |
| The narrator sounded uncertain after a confirmed purchase, sale or other result. | State the confirmed action directly in first person. Keep the receipt and source channel in Details unless they matter to the story. Give each sale one concise sentence. Link supplies and prices to a quest only when purchases, quantities and objective progress support the link. Distinguish quest spending from other recorded purchases. Keep loot, rewards, gifts, trades, purchases and equipping distinct. |
| Learning Riding, adding a mount to the collection and using it can happen on different outings. | Use the settled character spellbook for learning, an observed empty-to-owned collection change for the first mount, and moving samples on a named active mount for a ride. A shared collection event supplies no character attribution or location. Check the [collection and Riding replays](../../../../tests/mount_collection.lua) and the [first observed ride](../../../../tests/mount_milestones.lua). |
| A recorded achievement can be revisited outside its dated entry. | Build the index from the same dated character evidence and honour hidden or erased facts. Use the unfiltered owned pet journal for a collection first, two readable profession lists for a new lesson, and the earned event with current-character credit for a Legacy challenge. A clear requires its full encounter roster, and a victory needs the recorded result. Check the [milestone reading](../../../../tests/milestones.lua), [dated link and return](../../../../tests/milestones_ui.lua) and [Legacy capture](../../../../tests/progression_milestones.lua). |

## Composition and reading order

| What the audits exposed | Shared rule and contrast to check |
| --- | --- |
| A polished excerpt passed review while consecutive days all opened with company duration. | Lead with a memorable deed, meeting, return, obstacle or change. Introduce a steady cast once where continuity is supported. Give arrivals and departures their place in the sequence. A quiet outing can simply name the company. Keep routine duration in Details. Read several consecutive days with the same companion, including a quiet day and an actual change of company. |
| One fight repeated the quarry for every companion. | Combine adjacent, individually attributable kills of the same creature type in one outdoor fight. Name credited participants in shared action and describe party membership as company. A fight shows what the group did, while a reason for forming needs its own evidence. Keep timed individual credit in Details. Check different foes, changes of company, overlapping receipts, a higher-value assist, and settled repair with the [Wetlands Copy fixture](../../../../tests/fixtures/WetlandsCopy.lua). |
| Separate ordinary fights produced adjacent copies of the same account. | Choose one summary in the dated reading when adjacent selected hunts have the same quarry, company and credited roles within the same zone and sitting. Keep the individual deeds from both fights in Details. Check another quarry, a change in credit, an intervening discovery and the settled reading with the recurring-hunt variants of [Wetlands Copy](../../../../tests/fixtures/WetlandsCopy.lua). |
| Creature tooltips turned routine kills into comebacks. | A death and a later routine kill can share a place without making a memorable turn. Recall the death on its own or select a stronger memory, such as a rare victory or notable find. A comeback can recall the first confirmed personal win after a setback when both encounters show that the same diarist had gained levels. Keep ordinary defeats and loot receipts on the Creatures page. Credit the recipient and use the diarist’s place only for their own find. Check the [same-day kill, archived death, ordinary hunt and noteworthy finds](../../../../tests/creature_history.lua) and the [documented progression](../../../../tests/creature_combat_insights.lua) through the unit tooltip. |
| The unit tooltip missed personal facts a player might want to remember. | Match a tame or an unusually long completed hunt by creature identity and diarist. Require one counted kind, a matching sole readable loot source, and distinct defeats to substantiate the count. Use the count as a lower bound, since some kills can be unreadable. A small tally cannot establish a remarkably quick hunt. For a tame, use the retained name and place and respect the capture’s replacement rule. Check [ordinary and standout hunts](../../../../tests/creature_history.lua) and [captured tames](../../../../tests/hunter_tames.lua) through the unit tooltip. |
| Creature statistics need a different standard from a tooltip memory. | Keep every supported quest objective or collection tally in Statistics, with attempts and personal and party credit distinct. A loot rate needs the same set of fully observed solo corpses for its numerator and denominator. Save the exact sampled receipts and allow a different item or attributable coin to qualify as a zero for the measured item. Confirm the quest hand-in or lesson before crediting an NPC. Recheck [loot windows](../../../../tests/creature_loot_rates.lua), [NPC outcomes](../../../../tests/npc_milestones.lua), and [the Statistics view and controller](../../../../tests/creatures_ui.lua). |
| Routine hand-ins read like a transaction list, and a recipient sighting repeated the hand-in. | Group compatible routine errands in order while preserving individual titles, recipients and timed rewards in Details. Fold a sighting into a named hand-in when identity, local stop and interval agree. Passive witnesses alone leave grouping available. Confirmed joint work, a meaningful interruption or a note can require a separate beat. Leave major outcomes room to be read once. |
| A pickup and delivery repeated the item, a reward looked like a second copy, or a busy scene budget hid the ending. | Plan the pickup and result together using exact item, attempt, source, order and stop evidence. Use a brief reference back to an item when its identity is clear. Consolidate only the same receipt and keep a distinct reward. When a selected objective setup has a verified ending, check that the planner still shows that ending after other scenes compete for space. |
| Quests lost their thread across interruptions, chapters, or adjacent same-title stages. | Keep genuine interludes in time and resume the quest with the smallest useful callback. Keep incidental fights or other receipts in Details when appropriate. Link attempts by recorded attempt or verified prerequisite chain evidence. A matching title or adjacent index alone cannot establish continuity. Phrase a same-title next stage only when the observations corroborate it. Earlier receipts may stay in Details when they merely orient the reader. |
| A later quest ending displaced earlier counted work from its date. | Keep a verified increase between two partial states on its own date when both counts belong to the same attempt across diary dates. Describe the count without inventing how the items arrived. An open attempt with recorded partial work can retain its named beginning. Check unrelated routine progress, recorded encounter wording and repair in [dated Copy](../../../../tests/outing_copy.lua). |
| An accepted quest share appeared after the fight because the hand-in paragraph claimed the earlier share. | Give the share its own time and evidence. Keep it visible when the same attempt has a visible hand-in on a crowded date. Join the two only after ordering them and while they are adjacent, leaving notes and intervening actions in place. Check interrupted and adjacent outings, a different attempt with the same title, timed Details, and settled repair with the [quest share Copy fixture](../../../../tests/fixtures/QuestShareCopy.lua). |
| Brief quest parties lost their company or read as one meeting. | Keep an exact quest-work sample even shortly after acceptance. Use a readable shared quest for company and an attributable kill matched to the diarist’s objective advance for help. A reunion needs an observed departure and return between separate quest meetings with the same character. Keep the companion’s sentence independently erasable from the diarist’s own activity. Use the [party quest Copy fixture](../../../../tests/fixtures/PartyQuestMeetings.lua) for the two-hour gap, dated continuation, continuous company, unrelated kills, settled repair and forgetting. |
| Travel appeared as disconnected place lines or invented a turnaround, continuous company, or causation. | Name the most useful observed place once while the route still supports it. Join approaches, arrivals, adjacent transports and returns when actual route segments, place and ordering agree. Same-zone return needs evidence of the outward and return legs. Keep gaps, stops and meaningful interruptions visible. Group repeated same-person follow observations within the scene and keep their individual times. Weave observed weather into its supported scene when it adds context. |
| A campfire read as a solo stop and an immediate regroup lost its place in the outing. | A sleeping-bag aura and overlapping close-range campfire rests establish distinct claims. Link a regroup to the exact companion, departure and new party observation within ten minutes of the rest. Check for memorable events before ranking removes them from the page. Roster evidence supports grouping again. Actual travel needs its own observation. Check both sides of the time limit, an intervening milestone, a distant player, expanded Copy and factual repair in the [campfire Copy fixture](../../../../tests/fixtures/CampfireCopy.lua). |
| A gesture could read as a detached action or acquire an invented reason. | Name what happened, such as a bow, a reply or a thank-you. When a confirmed favour or gift to the same person immediately precedes the gesture at the same recorded stop, tell those actions in order. Preserve who moved first when known. A different person, a break in the stop or an intervening authored note keeps the actions separate. A gesture by itself leaves its motive open. |
| Nearby gestures can have an actor and a recipient even when the diarist is a bystander. | Keep readable built-in lines in Details, with a specific past-tense action when the client form is understood. A target name identifies a person in history only when its readable identity matches; prefer a complete compatible name and preserve ambiguity. Account for ambient sender echoes, restricted fields, and name-only references when someone is forgotten, including settled readings. |
| An itinerary reached a destination but left the reader to find what happened there. | Let a recorded errand or discovery finish the route scene when its time and location fit the arrival. Use earlier quest work to establish the errand when available. Describe named exploration from attributable discovery notices, with individual receipts in Details when grouped. An isolated route cannot establish a private motive. Check a discovery-only outing, a competing place observation, and removal of one discovery from a settled scene. |
| Raids and dungeons became equal-weight lists, or a clean victory never reached main Copy. | Give a meaningful first visit or recorded outcome enough space. Keep routine repeat runs brief. A comeback can join death, failed pull, recovery, retry and later victory only where each part is supported. Unknown recovery can move straight to the retry. Check clean and failed runs, changed rosters, the actual last boss, and whether a clear or personal participation is supported. |
| Routine same-stop work was split, or combining it erased precise receipt lookup. | Group compatible crafting batches by observed actor, profession, stop and sequence. For gathering, group adjacent matching activity and material when helpful. Keep the underlying quantity, time and original source for each receipt. Separate changed place or actor, route transitions, meaningful action and authored notes. A loot line alone does not count distinct nodes. |
| A broad activity heading misled the reader, and a heading fix merged away a quest ending. | Use the selected date’s evidence and preserve a genuinely sustained gathering or crafting focus at its recorded place. A single partial quest update can be read within a sustained gathering outing. Repeated quest work or objective completion can still establish the focus. Let each diary date offer its own gathering candidate, including a sitting that crosses civil midnight. Use local place on a quiet continuation. Check the rendered heading, surrounding prose, navigation labels and prior outcomes with [chapter periods](../../../../tests/chapter_periods.lua). |
| The finite memoir remembered a first craft while skipping ordinary practice and a later batch. | Use source-bound representatives for gathering and fishing. A later day’s larger evidenced batch can follow the first craft once per product and chapter; keep independently supported exact-copy outcomes. Bind the stated quantity to its receipt and exercise repair without reconsidering the unrelated literal passages in [subject histories](../../../../tests/subject_histories.lua). |
| Equipment or retries lost their continuity in the reading. | A confirmed new item can carry a replacement when the old tracked copy and both names are recorded. Keep the independent new wear if the old item's evidence changes. Give the same exact copy and wear time one account in the Memoir, and count separately recorded nonoverlapping defeats before a retry. Check settled repair, distinct copies, unrelated swaps, and overlapping receipts in [dated Copy](../../../../tests/outing_copy.lua) and [subject histories](../../../../tests/subject_histories.lua). |
| The Memoir omitted a crafted item's handoff or reduced it to a generic trade. | Reuse the dated Diary's exact outgoing slot and item-copy proof and give the handoff the transaction's date. Let separate confirmed copies have separate accounts, even for the same product. Keep ordinary discovery and durable history within their existing retention boundaries. Check a retained older receipt, a matching link on a different copy, a continuation from an earlier craft, and settled leg and recipient erasure in [subject histories](../../../../tests/subject_histories.lua). |
| Names such as “Medicine Mans” and “Subchieves” survived in story or counted Details. | Inflect the common noun with shared locale grammar while preserving the recorded name and singular form. Use real irregular and regular noun rules and test compounds, exceptions and unchanged forms. Check both hunt prose and counted receipts. Respect locale hooks and avoid string substitutions tied to one creature or chapter. |

## Dated reading and settled repair

- Give the Date reader, Archive excerpt, and dated Copy one owner for ordered
  reading scope. Keep Level and related history navigation on the same recorded
  moment. A chapter can span dates, while each dated reading owns only its
  appropriate blocks and heading. Whole-chapter, letter and export paths may
  have different intended scope. Verify both same-date navigation and an
  overnight continuation, including an Archive continuation link.
- Verify live and settled readings when either can contain the affected scene.
  Normal rereads preserve settled wording. Exercise regeneration or factual
  repair on a private copy through the addon. If a location, recipient, time,
  name, or other fact changes, repair the claim it supports and its dependent
  wording. Keep independent actions, rewards, notes and neighbouring blocks.
  Deleting the actual outcome can remove dependent claims. Repeated identical
  sentences, UTF-8 and WoW markup need exact source spans rather than a search
  for the first matching words. Preserve legacy passages and their safe fallback.
- Compose compatible selected actions after ordering timed scenes. An intervening
  event or note keeps the actions separate. Preserve a feature's existing
  grouping at either boundary and keep ungrouped wording unchanged. Check
  [mixed activity and selective erasure](../../../../tests/compositional_diary.lua)
  through main and expanded Copy. Correct a source before explicitly erasing it,
  and check that the independent outcome, receipts and authored wording survive.
  Check the busy workshop in [profession outings](../../../../tests/profession_outings.lua).
  Sentence grouping must leave dated scene budgets in control of which receipts
  appear in the main reading.
- Compare the displayed heading, the intended scope of Copy, and the exact
  evidence separately. The archive, current reader, settled text, and replay
  wrappers can use different headings or sources. Measure the actual player
  surface, including grouped receipts and chronology where needed. Keep note
  text and the referenced encounter unchanged.
- A Memoir transfer opens the dated paragraph that cites its exact outgoing
  receipt. Verify the currently displayed prose in both unsealed and published
  passages. Check two transfers in one passage, an unlinked sibling receipt, an
  erased leg, a hidden story, and return focus with the [subject histories](../../../../tests/subject_histories.lua).

## Evidence of completion

Apply these checks whenever capture, history, ranking, localisation or
presentation can change what a player reads. Use the affected production
path. An assertion, decision trace, proposed rewrite or developer preview
alone cannot show the quality of that reading.

For cross-surface work use the [narrative quality framework](../../../../Dev/NarrativeQuality/README.md)
for commands, controlled comparisons and the editorial rubric. Read the
affected sequence at the scale of the claim, from a single moment opened
in isolation to several neighbouring outings and, for recurring patterns,
the longer book. Check what the main account actually introduced before
relying on a callback. Keep named failures visible. Report strict acceptance,
the editorial verdict and native verification separately.

1. **Establish the baseline.** Keep complete, unedited output from the
   previous production reader and the candidate on the same input, mock,
   locale, settings, time zone and knowledge boundary. Identify the revisions.
   Check the emitted observations against scenario intent, then the retained
   facts against the observations. Locate the earliest failing decision.
   For a new surface show the prior fallback or absence. If comparison is
   impossible, state why and limit the claim.
2. **Exercise the rule.** Keep a fictional reproduction, a different
   qualifying history and a contrast in Git. For diary changes use a
   [tracked scenario case](../../../../Dev/Replay/README.md#verify-a-diary-correction)
   with a focused Copy assertion or [WriterProof](../../../../Dev/WriterProof/README.md)
   when the runner cannot express the evidence. For other surfaces use
   their normal entry points and fixtures. Guard observable meaning and
   attribution. Avoid locking incidental wording. Replay relevant variants
   across affected features, including sparse, interrupted, legacy and
   conflicting cases. Test interacting behaviours together.
3. **Inspect the actual result.** Read complete dated entries in sequence,
   then expanded Copy and Details. Include consecutive recurring outings
   for pacing. Check the displayed headings, boundaries and alternative
   paths affected. For recognition inspect all lines on the unit tooltip
   ([people](../../../../tests/relationships.lua),
   [NPCs](../../../../tests/creature_history.lua)). For [Memoir and histories](../../../../tests/subject_histories.lua)
   read the surrounding developments and follow the source back. Compare
   shared claims across surfaces, allowing different selections. Exercise
   affected settled rereads, factual repair, erasure and explicit regeneration
   in fixtures or isolated copies. Preserve the collected original.
4. **Review independently.** Send the actual request, first generated
   sample, complete readings for all three cases, neighbouring context,
   trace and relevant evidence to the [player reviewer](../../adventurers-diary-player-review/SKILL.md).
   Ask what the reader can recover without lookup and what the evidence
   supports. Check for displaced outcomes and regressions elsewhere.
   Return substantive revisions for review. Fix in-scope regressions and
   recheck affected paths.
5. **Verify integration.** Reproduce the readings on the integrated local
   `main` commit. Run `node Dev/Replay/scenario.mjs review CASE --main`
   for tracked cases. Record equivalent commands for other fixtures.
   Reuse review only when the complete output and relevant evidence match.
   Return meaningful differences to the reviewer. Preserve concurrent work,
   using a pinned clean snapshot when needed. Compare failures with the
   baseline. Keep private recordings, exports and reports outside Git and
   raw inputs outside directories scanned by source-wide checks.

In the handoff include the cases, commands, baseline and integrated commit,
and **show the generated result**. Quote representative unedited before
and after passages with context or link the complete private readings for
the authorised reader. Identify intentional omissions. Use fictional
reproductions for anything shared publicly.

- **Factual verdict.** Identify what supports the claims, what remains
  unknown and how the contrast limits the inference. Report relevant
  repair, deletion and ownership results.
- **Editorial verdict.** Explain what now stands out, why it is worth
  remembering here and whether it reads naturally in sequence. Name
  remaining weaknesses and explain any losses or regressions. Label
  subjective judgement and simulated review separately from player feedback.
- **Verification limits.** Identify the production path actually exercised,
  fixture coverage and gaps, review status, retained editions, installation
  and player-reported native capture or rendering separately. Leave the client
  to the player. A mock cannot establish native behaviour. State which outcomes
  remain unverified instead of declaring the improvement complete.

Record reusable lessons here with their fictional reproductions.

## Verify instruction discovery

When checking a change to instruction discovery, use a fresh desktop chat
or a fresh subagent in the desktop workspace where the user normally starts,
such as AddOns. Give it a fictional diary task without instruction paths.
Confirm its starting directory, the workspace files it opened, and which
rules it applied to the evidence. Use new cases or contrasts to check
application. The expected route is from the AddOns instructions to the
development checkout's `AGENTS.md`, then to the applicable skills and this
guide. Check the actual reads and decisions in the desktop chat.

## Start with existing proof

- For a recurring relationship, compare a specific consequence with its
  broader pattern. [Character tooltips](../../../../tests/relationships.lua)
  use `AD_PERSON_TOOLTIP_SAMPLE=1` for exact and different item copies,
  erasure, independent memories and authored labels.
  [NPC milestones](../../../../tests/npc_milestones.lua) use `AD_NPC_SAMPLE=1`
  for a lesson or hand-in followed by a newer errand, a namesake and erasure.
  Read the tooltip alongside the caption and Statistics.
- In `--quest-delivery`, compare the recipient's tooltip and the diary
  before and after withdrawing the item proof. Contrast a quest brief,
  a different recipient and a counted stack. An objective counter alone
  cannot identify an acquisition or delivery.
- Run [profession outings](../../../../tests/profession_outings.lua) with
  `DIARY_PROFESSION_COPY=1` to read the lesson, first craft and later
  practice. Compare repeated batches at one stop with separate stops and
  a note written during the work. Check dated Details for omitted receipts.
- In `--travel-sequence` compare the quiet return, a hand-in or discovery
  followed by routine company, and a note on that company. Check the
  closing sentence, timed Details, next date and repaired Copy together.
- [Reincarnation Copy](../../../../tests/reincarnation.lua) replays two shaman
  recoveries and contrasts other self-resurrection options, corpse recovery,
  and an accepted offer. The selected ability and the living sample establish
  the method together. Competing choices leave the method open. Set
  `AD_REINCARNATION_SAMPLE=1` to read the dated, expanded, and repaired Copy.
- [Gathering incident Copy](../../../../tests/outing_copy.lua) replays consecutive
  mining and herb outings with a confirmed pursuit and escape, plus an herb
  harvest followed by a separately recorded fatal fight. Join a single
  harvest to the fight's onset only where the capture establishes that order,
  and leave the combat writer responsible for the matched fight's outcome.
  Keep the original receipts in Details and notes between the actions they
  interrupt. Check a missing timing link and settled corrections to the onset,
  pursuer, outcome, and harvest. Run the fixture with `AD_GATHERING_SAMPLE=1`
  to read the complete main and expanded Copy.
- [WriterReadings](../../../../tests/fixtures/WriterReadings.lua) supports
  `--quest-passage`, `--quest-delivery`, `--quest-endings`,
  `--quest-resumption`, `--archive-closure`, `--westfall-chain` and
  `--travel-sequence` for complete fictional diary and Details.
- [Editorial contributions](../../../../tests/editorial_contributions.lua)
  checks complete Copy for named recipients, a crowded page, dated receipt
  and wear, a different item copy, and a reminder before the outcome. It also
  checks settled corrections and erasures, plus exact setback and quest
  dependencies under the date's foreground budget. Set
  `AD_EDITORIAL_SAMPLE=1` for the chronological main and expanded readings.
- [Tracked scenario cases](../../../../Dev/Replay/ReviewCases) include
  `same-stop-crafting` and `crafting-receipts`. Follow the decision trace.
  Use `node Dev/Replay/scenario.mjs review CASE --main` for one committed case
  and `node Dev/Replay/scenario.mjs review --main` for every tracked case.
- [OutingClosing](../../../../tests/fixtures/OutingClosing.lua) covers hunts,
  hand-ins, arrival and closing work. [Chapter tests](../../../../tests/chapter_periods.lua)
  cover incidental gathering, evidenced pursuits, local heading changes and
  date continuations. [Archive tests](../../../../tests/diary_archive.lua)
  exercise navigation and continuation labels.
- [Published](../../../../Dev/WriterProof/Published.lua) and
  [RepairSlices](../../../../Dev/WriterProof/RepairSlices.lua) exercise
  settled reread and correction, supporting claims, authored notes and
  encounter slices. The [whole-diary review reference](reviewing-the-whole-diary.md)
  contains fictional examples of how to read an ordered sequence.
- [Chat history tests](../../../../tests/chat.lua) contrast multilingual
  gratitude and explicit quest help with ordinary, expired and restricted
  whispers. The [PvP tests](../../../../tests/pvp.lua) establish the existing
  capture baseline. For a damage-meter change, use a tracked case exercising
  that API at the revision under test. Compare an attributed session that
  matches the encounter with an overlapping, oversized or unreadable session.
  Check capture through to the visible claim. Generic kill and diary tests
  do not establish meter attribution or encounter binding.
- The [combat meter Copy fixture](../../../../tests/fixtures/CombatMeterCopy.lua)
  compares consecutive quest fights with a quiet outing. Keep personal
  category totals in Details and distinguish them from recipient-specific
  aid. A verified ability can name an interrupt in a meaningful fight,
  while the meter supplies neither its order nor the enemy spell. The
  [combat tests](../../../../tests/combat_stories.lua) also cover delayed and
  overlapping sessions, separate visits and factual repair of a settled claim.
- Creature tooltips pick one personal memory. Check the actual tooltip and the
  corresponding Statistics rows together. Keep timed combat scoped to the
  verified opponent and player. A loot streak needs a recorded stop or a
  short, bounded stretch in the same place. A shared find needs a receipt for
  each named player on the same corpse. Keep shop and repair claims tied to
  both the charge and the result, and gear stories tied to an observed item
  copy. Use the `creature_combat_insights`, `creature_loot_insights`,
  `creature_quest_collections`, `npc_quest_insights`, `npc_commerce`,
  `gear_receipts` and `creatures_ui` fixtures for the qualifying and ambiguous
  cases.
- The selected creature's portrait caption uses the same standout as hover
  when the evidence warrants one. Check it through the index with `creature_history`,
  including a tame whose only record is archived. `creatures_ui` verifies that
  recorded statistics open directly and that the encounter and statistics
  reading positions survive a switch.
