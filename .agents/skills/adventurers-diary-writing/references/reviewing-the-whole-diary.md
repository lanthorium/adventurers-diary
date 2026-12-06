# Reviewing the whole diary

Apply the [writer regression guide](writer-regressions.md) to the specific
evidence, composition and reading paths under review.

## Read at three scales

| Scale | What to check |
| --- | --- |
| Sentence | Identify the narrator, actor, action, object and evidence for the implied state. Ask what every pronoun, connective, exact number and word such as “first”, “finally” or “still” adds to the claim. |
| Outing or chapter | Read without the evidence alongside it first. Find the place, company, remembered moment and changes that matter. Then check their support and the ordering. Read the heading, paragraphs, notes and margins together. Put secondary precision where the reader can look it up. |
| Consecutive readings | Start before the changed passage and read past it. Follow the same person, task or place through its next meaningful development when available. Mark repetitions, unclear pronouns, abrupt transitions, status reports, overlong lists and facts told before the character could know them. Turn back to a named moment and check that its note, map or related history helps you find it. |

Start with the original case, a different entry that should benefit from the same rule, and a contrasting complete reading. A change to a shared scene, chapter or selection rule merits a longer consecutive sample across the affected activity families. Include sparse days and ordinary repeated work alongside runs with plenty of material. Examine the main narrative first and compare the expanded reading afterward. The right length depends on the evidence, the reader’s task and the scope of the change.

For changes that affect the whole book, read what the diary produced as play unfolded before testing the addon's built-in regeneration of settled text in replay, where supported. Make a reader’s pass for recognisability and interest, then an editor’s pass for the evidence and the cause of any defect. Use an actual generated sequence to assess continuity.

For a supported continuation, orient the reader with one recognisable cue and advance the story. Restating a whole earlier scene hides the new development. A short reminder can earn its place after several intervening pages. When evidence ends, leave a seam. A logging gap cannot establish inactivity, departure or a night in camp. Two events can share a page without implying a shared motive or cause.

## Arrange the spread for reading

- Lead with date and useful place context, then give the prose the main reading space. Add a scene heading when it helps someone find a moment again. Let a quiet page stay quiet. Give longer accounts enough room to read in order.
- Keep authored notes beside their passage or nearest supported chapter. Use the facing map, names and margins to orient the reader or return them to an experience. Keep exact times, routine repetitions and lookup in Details. Read the spread in its visual order and check that captions or cards do not make the reader read the same event twice.
- Read a realistic spread at the intended size when changing layout. Check that long names, a long passage and the handoff to the next page still read in order. Verify that Date, Level and related history lead back to the same moment when the records support it.

## Worked examples

All records and names below are fictional. Use the examples to judge decisions about selection, attribution and sequence. Generate the production result through the existing writer.

### A regular companion and a one-quest guest

**Evidence.** Ilyra travelled with me to the mill and stayed with me on the road to the ford. Renn joined our group at the mill and the three of us defeated the mill guards. I handed in the mill task there. Renn’s later whereabouts and quest status are unknown.

**Reading.** “Ilyra came with me to the mill. Renn joined our group there, and the three of us defeated the mill guards. I handed in the mill task before Ilyra and I went on to the ford.”

The longer companionship frames the outing. Renn belongs to the confirmed shared fight. The hand-in belongs to the narrator. “Renn joined to help us” would require evidence of intent. “We all finished the quest” would require separate evidence of completion.

### A fight in the middle of an undertaking

**Evidence.** A gnoll fled and more creatures joined later. The encounter record also establishes that I recovered the stolen satchel from the encounter and later delivered it to its owner.

**Reading.** “I recovered the stolen satchel and took it back to its owner.”

The recovery and delivery carry the experience. The extra combat detail belongs in the prose when it explains a supported complication or outcome. The order of the gnoll movements alone cannot establish that the fleeing gnoll fetched help.

### Three pages of the same undertaking

**Evidence.** On the first date I accepted a letter for Mara at the tower. On the next date Ilyra travelled with me to the bridge, and the letter was still in my bags at close. On the third date I delivered that same letter to Mara at the tower. No evidence connects the bridge journey to the delivery as its purpose.

**First date.** “I took a letter for Mara at the tower.”

**Second date.** “Ilyra came with me as far as the bridge. I still had the letter for Mara.”

**Third date.** “I gave Mara the letter at the tower.”

The bridge scene has its own subject. The undelivered letter is a supported state at that date. The last entry resolves it with a short reminder. Each page stays within its own knowledge.

## Evidence checks that change wording

- A nearby witness can describe what they saw. The same record may establish neither the witness’s participation nor how the encounter ended. Recovery after aid does not establish rescue by itself.
- A quest offer or acceptance, objective progress, readiness, a report or delivery, and receipt of a reward each support different verbs. A creature name, item, dialogue line or relationship to another quest needs evidence for that occurrence and content version. Keep loot, reward, purchase, trade, gift, equipping and replacement distinct.
- Passing through, arriving, returning and making a stop warrant different claims. Use the most specific supported place that helps the reader. A city’s name can orient an errand without implying a long visit.
- Give a standalone deed a setting when the evidence supports it. Reuse an established place in the same dated passage sequence while the route still supports continuity. A different or more precise landmark can earn a fresh mention. Tie a landmark inferred from a stop to the deed’s recorded time.
- A level estimate supports approximate orientation with clear labelling. The diary may say “first” only within supported coverage. “We both” needs evidence for both deeds and “finally” needs a supported prior attempt or wait. Keep a player’s own impressions attributed to them.
- When the record names the actor, use a direct verb with that actor. Include proximity when it explains a moment. When compaction combines repeated actions, preserve changes of place or company and the scope of any player note. Keep the individual observations reachable in Details where the addon retains them.
- Coordinate two supported actions with a shared actor, verb and place when their scope matches. “I picked Peacebloom and Silverleaf at Red Rocks” makes one remembered stop. Give a verified quest finale space for what happened and keep routine hand-ins in Details. A sale gets one concise sentence. Keep the names of other addons out of generated diary prose, titles, Details and Copy in every locale.

## Use the repo’s reading tools

- See [Production diary replay](../../../../Dev/WriterProof/README.md) for commands, a pinned baseline comparison and Windows LuaJIT usage. `tests/fixtures/WriterReadings.lua` produces complete fictional outings through the mocked journal and Copy. `Dev/WriterProof/Published.lua` checks published reread and correction. The 30-date `Dev/WriterProof/run.lua` output is an evidence timeline. Use generated readings to judge how the prose reads across a sequence.
- Retain the evidence and before/after readings needed to explain a finding. Keep real records and private replay output outside Git. A changed interface needs a rendered check where permitted. Mock output establishes the reading and the behaviour exercised by the mock. Native typography, client capture and actual reader responses each need their own evidence.

## Research distilled here

- **Brainstorm Diary Writing Rules** set the clean-slate goal of an actual in-world diary. **Social Diary Writing and Editorial Standard v1.0**, especially §§3–6 and 9, developed a practical, observant voice, selection before phrasing, precise discourse relations and review of consecutive outings. Its literary examples include ordinary particulars in Wordsworth and Pepys and direct in-world language in *Li Li’s Travel Journal*. Its language research draws on Reiter’s separation of content planning and realisation, and on discourse work for subject continuity and connective meaning. Apply those editorial findings using the current addon. Treat its proposed architecture, sample sizes and optional modes as research proposals.
- **Write Diary Review Instructions** and **Review Social Diary Narrative Quality** established the reader test of returning after months, as well as asking reviewers for concrete problems, faithful rewrites and feasible generator fixes. The historical audit illustrates recurring failure modes. Check its findings against current output before treating them as current defects.
- **Storytelling Quality Audit**, **Write Diary Improvement Prompt** and **Review storytelling design** focus acceptance on complete generated stories that hold up for an ordinary returning reader. **Adventure Diary Strategy** and **Adventure Diary Plan** keep the runtime within Lua and the WoW API and the interface focused on reading. **Redesign Social Diary Architecture** includes the distinction between the book produced during play and a retrospective rewrite.
- **Set Social Diary to first person**, **Clarify why players grouped**, **Social Diary story composition** and **Audit Social Diary storytelling** clarified guest authorship, evidence for grouping, the distinction between a steady companion and a one-quest guest, and the need to choose the memorable part from the adventurer’s perspective. Later wording and Level Log reviews called for direct attribution, real aggregation of routine events and preserving note boundaries. The Chronicle & Margins decisions carry this into the spread by putting the account in reading order and keeping navigation, notes and lookup attached to the experience.
