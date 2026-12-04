# Quest diary passages

Compile the runtime JSONL inputs together. The compiler uses canonical quest IDs across partitions, reports conflicting IDs with file and line information and emits one Lua catalog.

The approved [four-collection catalog](Verified-71139.jsonl) adds source-checked passages for Eastern Kingdoms, Kalimdor, Endgame and Special Quests. Each passage uses the research manuscript’s quest ID and retains its source trail. The text is limited to what the quest and the recorded hand-in establish. A fixed object hand-in such as the dwarf fire trial’s brazier relies on its recorded quest ID and build. For a documented dungeon hand-in, the recorded instance can support the passage if the game withholds the recipient.

The approved records cover the Eastern Kingdoms collection and part of the other three collections. Treat a database entry as definition evidence. The pinned Efficient Games export supplies build-specific quest text, recipient interactions and observed rewards. A reward dialog or a reported recipient in the QuestieTrace aggregate corroborates the quest interaction. The diary still requires the character’s own quest hand-in on the target build. The 535 explicitly enabled manuscripts in the pending catalog also use the character’s own exact quest hand-in.

The catalog recasts checked quest facts in original diary prose. Source references identify the pinned build data, the relevant player observations, or the official quest sequence used for each passage. The Efficient Games source data is licensed under CC BY 4.0. [Efficient Games](https://efficient.games) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

The shipped [Northshire catalog](Northshire-71139.jsonl) is a reviewed subset of the Eastern Kingdoms research. The research inventory links the IDs and titles to the 30 November Forever snapshot for `1.60.1.71139`. The quest and recipient records linked in the JSONL include published player confirmations of availability and hand-ins. The diary requires a recorded hand-in on build `71139` to the verified recipient. The abbey passage also requires an Elwynn Forest map observation. The source notes distinguish catalog provenance from player observations, whose client builds are not stated.

Rebuild the shipped subset from the repository root.

```sh
node Dev/QuestPassages/compile.mjs 71139 Features/Quests/PassageData.lua Dev/QuestPassages/Northshire-71139.jsonl Dev/QuestPassages/Verified-71139.jsonl Dev/QuestPassages/Pending-71139.jsonl
luajit Dev/Locale/extract.lua
luajit tests/run.lua
```

When adding more approved inputs, use the exact numeric client build checked against the source snapshot. Node.js is needed only to prepare a catalog. The addon reads its local Lua data and uses the normal localization lookup for authored prose. The original JSONL remains the place to retain the encyclopedia, literary drafts, graph, review and provenance.

## Runtime fields

The compiler reads one JSON object per line. Use schema version 1 for this mapping. An optional header of `{"schema_version":1}` explicitly identifies it. The research families use their own keys (`quest_id`, `arc_id` and `passage_id`). Entity, relationship, coverage and manifest rows can stay in the inputs. The catalog includes records needed by approved prose and by manuscripts explicitly enabled on hand-in.

| Record | Runtime fields |
| --- | --- |
| Quest | Positive integer `quest_id`, canonical `title`, exact `game_build`, `availability_status: "confirmed_playable"`, `review_status: "approved"`, `owner_partition` (EK, KALIMDOR, ENDGAME or SPECIAL) and nonempty `source_refs`. Optional `allow_unversioned_history: true` applies only when review establishes that this quest's authored facts are safe for older, unversioned diary records. |
| Arc | Stable `arc_id`, `quest_ids`, `review_status: "approved"` and nonempty `source_refs`. |
| Passage | Stable `passage_id` and `variant_id` (the pair identifies an alternative), `subject_type`, `subject_id`, `passage_type`, English `prose`, `review_status: "approved"` and nonempty `source_refs`. Optional integer `priority`, boolean `promote` and the condition lists described below. Arc passages also require `anchor_quest_id`. |

To enable a draft without independent hand-in confirmation, retain `review_status: "draft"` on the quest and passage, and retain `availability_status: "unverified"` on the quest. Set `publication_status: "enabled_on_recorded_hand_in"` on the standalone completion passage. It can appear after the character’s recorded hand-in of that exact quest ID and build. Build-specific unavailability blocks publication.

The canonical title is used for an eligible passage when capture did not return the quest title. A quest `completion` passage uses the quest's own hand-in. An arc `opening`, `milestone`, `completion` or `retrospective` passage uses the hand-in of its explicit `anchor_quest_id` from the arc. For example, an opening can be written when the traveller hands in the opening errand. A later hand-in can anchor a retrospective discovery without changing text already settled for the earlier outing.

Publish a completion only when its words describe the outcome at the recipient or object. Keep a preparation-only account in the research catalogue as an unpublished draft. When a final pickup leads into the hand-in, the writer selects an eligible quest completion. An arc passage can use that hand-in as its anchor while describing a different event.

Write complete stand-alone alternatives in plain text. Use a blank line for a paragraph break. Keep editorial notes, template syntax and game markup in the source material outside `prose`. Have the copy and fact conditions reviewed together before marking a passage approved. A generic base variant should read truthfully even with incomplete history, a skipped introduction or an unknown prior completion. To make a return feel distinct, require an earlier hand-in of the same quest in a different cycle.

## Character evidence

Every fact is an object in `required_facts`, `excluded_facts` or `knowledge_requirements`. Omitted lists are empty. The required and knowledge lists must be positively supported. An excluded fact must be disproven by positive evidence of a different value. An unknown fact satisfies neither rule.

| Fact object | Evidence |
| --- | --- |
| `{"fact":"hand_in_npc","value":41}` | The anchor's observed recipient ID. A different observed ID can satisfy an exclusion. |
| `{"fact":"hand_in_map","value":1436}` | The anchor's recorded map ID. A different recorded ID can satisfy an exclusion. |
| `{"fact":"hand_in_instance","value":230,"recipient":9020}` | The anchor's readable instance ID. For a verified fixed hand-in, the optional `recipient` blocks the passage when the diary saw a different NPC. Historical rows without an instance observation supply no location proof. |
| `{"fact":"quest_accepted"}` | An observed acceptance of the anchor quest in its own cycle, earlier than the hand-in. |
| `{"fact":"objectives_met"}` | An observed objective completion of the anchor quest in its own cycle, earlier than the hand-in. |
| `{"fact":"quest_turned_in","quest_id":990001}` | A compatible earlier hand-in recorded for this character. If the ID is the anchor itself, the earlier hand-in must belong to another cycle. |

An explicit anchor must be a real, recorded hand-in. A timestamp equal to the anchor's time does not establish prior knowledge. Quest prerequisites, arc edges, third-party history, omitted observations and unfinished quest states cannot supply character evidence. The compiler rejects exclusions of occurrence facts because the engine has no event that proves they never happened. A different observed quest can establish an alternative branch when the research verifies it as the relevant outcome.

Arc conclusions require at least one positively required earlier hand-in from a different member of their arc. List every observed step or knowledge prerequisite necessary to support the specific conclusion. An arc record's graph and `completion_conditions` document the research. They do not unlock a passage on their own.

The compiler orders each anchor's candidates by priority, then by the number of distinct conditions and finally by the stable passage and variant IDs. Default priorities are 20 for arc conclusions, 10 for other arc passages and 0 for standalone quest completions. The diary uses the first eligible candidate and continues to use its existing writer when none qualifies. A directly recorded joint hand-in keeps the tailored passage and credits the other adventurer’s participation. Standalone entries keep the existing diary's selection rules by default. Arc passages are eligible to lead automatically. Set `promote` explicitly to override that default for a noteworthy quest or a quieter arc variant. One hand-in yields at most one authored passage in the dated diary. The existing book settles the words and their evidence under that outing, including the exact passage and variant IDs. Installing revised data does not silently replace settled words.

The invented examples in [QuestPassages.jsonl](../../tests/fixtures/QuestPassages.jsonl) show the input format. The engine test opens the normal dated diary and uses its Copy action. To verify the compiler against that fixture, run `node --test Dev/QuestPassages/compile.test.mjs`.

## Recorded combat

A quest row may declare a `combat_objective` with its objective `index`, exact creature `npc_id`, required `count`, and `singular` and `plural` nouns. A completion passage for that quest may provide `combat_ending` after the attributed combat sentences. The ordinary `prose` remains the hand-in fallback.

The recorder compares readable objective snapshots within the same fight. Matching unique killing blows must account for the full increase in that window. The diary retains separate personal and visible party counts, without participant identities. Each attributed reading binds the matching quest attempt, build, and stored objective observations before the hand-in. An absent, late or ambiguous observation supplies no attribution. Older records without these counts still use the ordinary passage.

## Development research

Use the invented Ferry Bell fixture to verify the compiler. Keep draft manuscripts and generated
research catalogues in the development checkout. The diary writer uses the approved runtime catalogue.

Audit every collected quest against the runtime catalogue with the unified research inventory as a separate input.

```sh
node Dev/QuestPassages/compile.mjs --coverage 71139 Dev/QuestPassages/Coverage-71139-Draft.jsonl PATH_TO_UNIFIED_RESEARCH.jsonl Dev/QuestPassages/Northshire-71139.jsonl Dev/QuestPassages/Verified-71139.jsonl Dev/QuestPassages/Pending-71139.jsonl
```

The first row counts quests by collection and publication status. Each subsequent row identifies a quest ID, its inventory availability label and whether the compiler found an enabled standalone passage. The `publication_status` field identifies manuscripts enabled without independent hand-in confirmation. The report also identifies unpublished drafts, quests that still need prose, unresolved ownership and documented unavailability.

[Pending-71139.jsonl](Pending-71139.jsonl) retains manuscripts, sources and verification notes. A `verification_hold` names the quest’s `subject_id`, `reason` and `source_refs`. Record build-specific unavailability in `unavailable_in_build`. Moving a manuscript to the verified catalog requires independent evidence for the successful hand-in and the passage’s facts. A revised manuscript keeps its archive prose in `source_prose` and the reason for editing in `editorial_note`. [Zephras turn-in record for quest 8422](https://zephras.com/forever/enUS/quest/8422/)

In ForeverDB 0.81.0, `ForeverDB/Data/QuestForever.lua` records the lowest observed completion level separately from the acceptance level. `ForeverDB/QuestCapture.lua` separates `QUEST_TURNED_IN` from the reward-window preview. ItemTree 1.4.0 supplies observed recipients. Actual gear in Forever’s Armory can confirm a hand-in when the equipped item is bind-on-pickup and the checked quest, vendor and loot sources identify that exact quest as its sole source. Shared rewards and replacement items need more evidence. For the Cold Forged Hammer, inspected Horde characters rule out the Alliance-only hand-in because Forever has no faction changes or transfers. [Forever transfer policy](https://us.forums.blizzard.com/en/wow/t/wow-forever-transfers/2432098/5) [ForeverDB 0.81.0](https://www.curseforge.com/wow/addons/foreverdb/files/9960878) · [ItemTree 1.4.0](https://www.curseforge.com/wow/addons/itemtree/files/9968057) · [WoWCensus equipment observations for quest 8236’s reward](https://wowcensus.io/forever/item/19984)

For Kilram’s and Seril’s weapon quests, live auction records establish that the specific plans circulated on Forever. Each plan is a fixed reward for just one quest in build 71139. The checked loot and vendor observations give neither plan another source, and the objective and recipient independently match the corresponding quest. Both Sweet Serenity IDs give the same plans, so that reward cannot identify their hand-ins. [Dawn’s Edge observations](https://bootybaybroker.com/forever/item/12821/plans-dawns-edge) · [Blazing Rapier observations](https://foreverdb.net/item/12825-plans-blazing-rapier)

ForeverDB publishes data updates separately from its addon release. The manifest identifies the current `QuestForever.lua` revision. QuestieTrace reputation corrections use gains around the exact `QUEST_TURNED_IN` event. Both sources can confirm an ID when the record carries a completion level or a recorded reputation gain. [ForeverDB live data manifest](https://foreverdb.net/downloads/addon-manifest.json) · [QuestieTrace reputation observer](https://github.com/Questie/QuestieTrace/blob/b0660dd0dc60ba30ed014b01a6f1db8d74107db5/tools/corrections-extractor/src/extract/observers/quest/reputationReward.ts)

DonData publishes observed reward picks. Questdon records the pick after `QUEST_TURNED_IN` when the quest ID matches the reward window and a choice item appears in the player’s bags. DonData also publishes an anonymous fingerprint index. The fingerprint `13BFR` matches the hand-in key for quest 1661, Stormwind and Duthorian Rall. Fingerprints can collide. An independent player reported completing the mount quest with Duthorian and receiving its warhorse summon, and the exact current definition ties that reward and recipient to 1661. [DonData reward record](https://github.com/WoW-Forever-Addons/dondata/blob/3bc050983bd464ad9764d6f05eb748b5af970df9/Data/Extra_Quests.lua#L7624) · [Questdon reward observer](https://github.com/WoW-Forever-Addons/questdon/blob/83011ba410fbd2c127548344d4a2ceac40e2353d/Rewards.lua#L411-L450) · [DonData fingerprint index](https://github.com/WoW-Forever-Addons/dondata/blob/3bc050983bd464ad9764d6f05eb748b5af970df9/Data/Known_Facts.lua#L1-L6) · [Player hand-in report](https://www.reddit.com/r/wowforever/comments/1xvbeih/paladin_level_40_mount_quest/)

When two collections contain the same quest ID, record an approved `ownership_resolution` with the quest's `subject_id`, canonical `owner_partition`, review reason and `source_refs`. The original claims stay in the research inventory and the coverage report shows the decision beside them. Nuara's first and follow-up commissions use this record.

Public Forever Armory profiles publish Blizzard’s completed quest IDs. Check the character’s eligibility, the exact objective and the numeric hand-in recipient or a fixed object’s instance. Compare flags across profiles when duplicate or faction variants may receive credit together. Crown of the Earth #934 and #7383 demonstrate why a completion flag can appear without a separate hand-in for that ID. [Forever Armory](https://classicwowforever.com/armory/) · [Forever quest relation observations](https://github.com/Questie/QuestieDB/blob/08d2eaa6f4bc3db7cd5577dc3ecef91d5a4ecc29/src/corrections/Forever/traces/foreverQuestRelationTraces.lua#L4392-L4408)

Recorded reward dialogue can establish that a quest was seen in play. Record it as evidence of availability and check the objective and recipient independently. The diary selects the prose when it records the character's own compatible hand-in. [QuestieTrace reward dialogue observer](https://github.com/Questie/QuestieTrace/blob/master/tools/corrections-extractor/src/extract/observers/quest/questXp.ts) · [Polestar recording guide](https://github.com/fitzforge/polestar/blob/9f6f5ab94e25c63b6c56bb8f43113adb90d962ca/docs/RECORDING.md)

AHledger's player-recorded quest windows and Everloot's accepted quest records can corroborate an exact ID. Check the recipient and objective separately whenever the source only observed an offer or acceptance. The pending file records raid prerequisites and extracted holiday dates where those determine when to check a hand-in. [AHledger source method](https://ahledger.com/data) · [Data from Everloot, CC BY-SA 4.0](https://everloot.app/docs/api/records/quest) · [Forever client calendar](https://foreverdb.net/events)

The collected Encrypted Twilight Texts quest (`8319`) remains disabled. Blizzard confirmed the quest is intentionally unavailable while the Encrypted Twilight Text item can still drop. [December 1 Forever hotfixes](https://news.blizzard.com/en-us/article/24315281/wow-forever-hotfixes-december-1-2026)
