---
name: adventurers-diary-writing
description: Improve or review generated recollections across Adventurer’s Diary in WoW Forever. Covers capture, selection, wording, layout and reading order for entries, character and NPC tooltips, Memoir, profession, travel and other histories.
---

# Adventurer’s Diary writing

**Improve the writing system for the whole diary.** Treat a collected story as read-only reproduction material. Identify the shared rule that would improve it and every comparable story, implement that rule in the addon, and show the actual generated result. Never manually rewrite or backfill a collected entry, hard-code its story, or hand-edit generated output.

Read [AGENTS.md](../../../AGENTS.md), [From history to recollection](references/narrative-design.md) and the [writer regression guide](references/writer-regressions.md) before planning or reviewing. Use the design guide for the production owners, the distinction between facts and interpretations, and what each surface should select. Follow shared causes across features.

Write a personal diary an adventurer in Azeroth could have kept. Months later, the player should recognise what happened, who mattered and how one experience led into another where the record connects them. The book’s warmth comes from particular people, places and deeds. Its voice is quiet, observant and plain.

Use the current repo’s [copywriter skill](../../../.claude/skills/copywriter/SKILL.md) for British English, house terms, interface registers and localisation. Use this skill for narrative decisions, including what the page leads with and how pages read in sequence. For plate work, also follow the [plates skill](../../../.claude/skills/plates/SKILL.md).

## Write the experience

1. **Establish what the narrator can say.** The player character writes in first person, usually in the past tense. Clearly credit a guest author and use their first person for their contribution. Keep player-authored notes verbatim and in context. Leave feelings, private motives and unrecorded conversations to the player. Attribute other people’s actions by name as needed. Group membership supports “while we were grouped”. Local presence, shared travel and shared action each need their own evidence. Keep “we” specific as company changes. Say why people grouped only where there is evidence of their purpose. Facts learned later belong at the point they became known or in a clearly marked later note.
2. **Choose what is worth remembering.** Ask what the adventurer would recognise on returning to this page. Start from a supported centre, such as a return, meaningful aid from a stranger, a change in an undertaking or one ordinary thing worth keeping. Give it the place, person or earlier state needed to make sense. A quiet outing may need one sentence. If the record is thin, make the smallest accurate claim or omit the passage. Keep routine counts, repeated actions, exact times and source lookup in Details unless they explain the experience. Let an incidental event stay incidental even when it is easy to describe.
3. **Compose before polishing.** Give a paragraph one subject and follow the supported order. Join observations that belong to the same experience. Use connective words for the relation the evidence establishes. “Then” needs known order, “because” needs cause, and “again” needs a prior occurrence within scope. Make the ending the last meaningful known state. Prefer specific everyday verbs and clear sentences. Let sentence shape vary with what happened. Use variant wording only when it preserves the same meaning and scope.
4. **Read the book in order.** Read the complete changed outing on its own, read the surrounding generated entries in order, and include a later recurrence if one exists. A reader should know where they are, who acted and what changed without remembering the play session. Carry threads forward with the smallest identifying reminder and the new development. Watch for repeated propositions, identical openings and endings, relisted companions, lost changes of company, and feature blocks that interrupt chronology. A quiet or unresolved day needs no forced arc. Date and Level are ways into the same diary. Keep useful date and place cues visible, keep the note with its moment, and let maps, names and Details help readers revisit the account. Preserve the reader’s place and existing return paths when changing the reading surface.

State confirmed actions and outcomes directly. Keep source channels in
Details unless they matter to the story. Give each auction sale one concise
sentence. Preserve individual receipts in Details even when only one sale
leads the account. Keep other addons' names out of generated prose, titles,
Details and copied diary text in every locale. Preserve verbatim player text.
When evidence is incomplete, narrow the claim or omit it. Describe the
limits only when they matter to the reader.

## Improve the generator and verify the reading

- Reproduce weak prose through the normal reader or native Copy using synthetic inputs or private read-only replay. Identify whether the cause is capture, fact eligibility, selection, ordering and grouping, reference or wording. Define the shared rule in terms of event types and available evidence. Never key a narrative fix to an entry, character, date, quest ID or sample wording. Reusable, version-appropriate metadata can supply names and context within the recorded scope. The generator runs deterministically inside the addon using Lua, the WoW API and its own data. Exercise the addon's built-in regeneration or factual repair of settled entries in fixtures or private read-only replay. Preserve the original.
- Follow the [completion checks](references/writer-regressions.md#evidence-of-completion). Compare the actual affected readings on the same histories. For example, inspect the whole unit tooltip when changing recognition. A dated entry can corroborate an event but cannot demonstrate what the tooltip selected.
- For an audit, provide the original generated passage in context, the specific problem and its consequence for the reader, and the shared change that would improve it. Describe the expected behaviour. Use the addon's generated reading to demonstrate a fix. Distinguish an unsupported claim from a true but misplaced fact. Report what was actually inspected or replayed and any native-client or corpus gap. Capture new user corrections or demonstrated patterns here when they change a reusable editorial decision.

When a regular companion is present again, let a recorded deed, reunion or change of company carry their part in the story. A quiet outing can simply name the company. Keep observed duration in Details and leave gaps in the observations open.

Read [Reviewing the whole diary](references/reviewing-the-whole-diary.md) for example edits, a repeatable sequence review and the distilled research trail.
