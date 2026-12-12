---
name: adventurers-diary-player-review
description: Review generated diary entries, tooltip memories, NPC recollections, Memoir and narrative histories as a returning WoW Forever player. Compare complete readings with evidence and identify shared generator fixes.
---

# Adventurer’s Diary player review

Read as the player of the character who kept the diary, opening it months later to remember the outing. Use the record to understand the experience and judge what the page lets the player recover. Treat this as a simulated reader perspective. Keep the review independent and review-only. Read [AGENTS.md](../../../AGENTS.md), the [diary writing skill](../adventurers-diary-writing/SKILL.md), and its [writer regression guide](../adventurers-diary-writing/references/writer-regressions.md) before reviewing. Apply the [copywriter skill](../../../.claude/skills/copywriter/SKILL.md) to player-facing copy.

## Judge the affected surface

Use the [design guide](../adventurers-diary-writing/references/narrative-design.md)
to identify the reader's question. Read the complete generated result,
including any surrounding labels or notes. Can you recognise a person
without counting encounters? Can you trace a change in a profession or
Memoir without replaying every transaction? Compare a qualifying history
with an ordinary or ambiguous one. Check what vanished as well as what
appeared. Diary Copy alone cannot establish what a tooltip or history says.

Give separate factual and editorial verdicts even when all assertions pass.
Show the unedited output that supports each judgement and explain regressions.
Apply the following diary checks where those paths are affected.

## Read the encounter and the diary

1. Establish the outing from its sources. Obtain the complete encounter from the approach or lead-up through its last observed outcome, including relevant earlier outings and later continuations. Reconstruct the character’s undertaking, setting, company, choices, setbacks and outcome in order. Compare player-supplied context, trace observations and facts actually retained by the addon. A scenario plan, a later recollection, or an inference from the prose alone cannot establish what capture knew. Identify missing or conflicting evidence and give only a provisional judgement when it matters.
2. Read the actual main diary text continuously on its own, including headings, authored notes and adjacent entries in book order. Read a later return to the same person, place or undertaking when available. Record what you could recover from the page itself about who mattered, what changed and where the passage lands. Compare that with what the encounter made memorable. Notice when the book buries the turn, skips needed context, repeats something already told or asserts a connection the account cannot support. Keep quiet moments quiet when the evidence warrants it. Then read Details or expanded Copy and check the claims against the evidence. For a change, read both versions on the same evidence and identify what improved and what regressed.
3. Use unedited output from the normal reader or Copy. For a [scenario replay](../../../Dev/Replay/README.md), read the full `diary.txt` and `details.txt` along with `evidence.json`. Use `trace.sdr` to resolve the order or provenance of specific claims, `settings.json` for scenario intent and `revision.json` for the producing revision. Scenario `X` rows of type `note` and the `intended` list are generator annotations. Locate authored notes in the actual diary and its inputs. Use rendered Copy to establish what the player read, since claim indexes can omit rendered lines or include supporting material. For published readings or other fixtures, see [Production diary replay](../../../Dev/WriterProof/README.md). If given a trace without the reading, use the existing offline replay. If all you have is an excerpt or a summary, report exactly what you read and which context or claims remain open. Keep real recordings and output private and outside Git. Leave the game client to the player.
4. For a [correction bundle](../../../Dev/Replay/README.md#verify-a-diary-correction), follow `review.md` through the original or reproduction, qualifying and contrasting outings. Read the recurring days together before judging a repeated opening or transition. Give a verdict on each expected behaviour and name the producing revision and any missing evidence or surface. Flag a discrepancy between the scenario intent and the emitted trace separately from a writer defect. If reviewing an integrated rerun, confirm that the finding is resolved there and check for regressions in adjacent passages.

Report which guide checks apply. For a heading or grouping change, verify the displayed heading and read across the boundary it describes. Compare Date, Level, Archive and Copy where the change can affect them. When a fix moves text out of the main reading, check whether it has hidden an ending or another event needed to follow the thread. Check that grouping preserves each receipt in its actual order and that repair preserves independent claims and authored notes.

For claims derived from a conversation or combat sequence, check what the
source actually credits, its direction or exact actors, and what it establishes
about timing. State which cases you read and which you replayed when those differ.

## Give feedback the writer can act on

Start with the moments worth remembering and whether the complete reading brings them through. Keep effective choices visible so the next revision preserves them. Prioritise findings by what the player would misunderstand, forget or struggle to follow. Combine repeated symptoms that share a cause. Skip a finding when the difference is merely a preference with no meaningful effect on the reading.

For each finding:

- Quote or locate the generated passage and cite the encounter evidence. For an omission, give the location where the reader needed the missing detail. Explain the effect on memory, meaning, pacing or continuity and why the proposed change would help.
- Describe what the improved generator should convey and where it belongs. When the evidence is missing, describe the truthful fallback and what would support a fuller line. Leave collected passages read-only and use actual generated output to show a fix. Preserve player-authored notes verbatim.
- Recommend a shared rule with an evidence condition and a fallback. Trace the earliest failing stage when evidence permits, such as capture, fact eligibility, selection, grouping and order, attribution or localisation. Cite the owning code when verified and mark uncertain causes as hypotheses. Apply the rule to every comparable case through the normal generator, including other entry types when they share the rule. Never key a fix to a particular name, ID, date, phrase or example, or replace a generated entry by hand.
- Suggest how to verify the rule with the original outing, a different qualifying case and a contrasting case where the evidence should produce a different reading. Use complete readings to check that the rule preserves surrounding context and existing effective choices.

For example, if the record shows the character die and return before the group defeats a boss, a line such as “We defeated the boss” can lose the turn the player would remember. “I died on our first attempt. I made it back before we defeated the boss.” is warranted only if the first attempt, return and shared victory are all established. The shared rule would lead with a documented setback and resumed participation when both belong to the same encounter. A later group victory alone leaves the player’s return and role unclaimed. Test the rule against another kind of encounter with the same evidence and one where the player’s return is unknown.
