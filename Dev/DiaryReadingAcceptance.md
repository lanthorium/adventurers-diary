# Your Diary reading-flow acceptance

This milestone starts from local `main` at `17e98fe`. It uses the existing day and chapter reader, route capture, and historical links. The selected scope is reading an outing directly or in date order, reading quiet, busy and overnight outings, opening scoped maps and related history, resuming at the same place, and choosing when to refresh. Substantial dungeon visits can appear in outing prose without earning a dedicated run page. A new retained-details panel is out of scope.

## Local checks

- Run `luajit tests/run.lua` and `luajit Dev/Locale/extract.lua --check`. The dated-reader and dungeon fixtures cover calendar links to one account, half-open passage ranges, scoped routes, refresh and restoration, and actual encounter-event capture with missing and late outcomes.
- The clean baseline passed all 137 registered Lua test files. Windows verification uses LuaJIT 2.1 with a file-listing adapter for the three tests that call POSIX tools through `io.popen`.
- The integrated change passed all 137 files and 132,503 checks with that launcher. The English locale extraction check passed. New strings use the standard English fallback in other locales.
- The right-page plate geometry dump matched the baseline byte for byte on `/sd testdata`, including two existing lifted-shadow warnings. The tall prose, reading position, scoped map and controller-interaction checks use the WoW mock. Native font and input behavior are tracked below.

## Open checks in WoW Forever

Record the exact client build, addon revision, locale, diary scale and controller conditions when executing each check.

| Handoff coverage | Status | What to exercise |
| --- | --- | --- |
| CAP-03, CAP-04 and E2E-04 | Not run | Observe known and unreadable outcomes using the real client and check late kill signals, a substantial visit without a kill, and a brief doorway visit. Check repeated personal deaths and an actual group defeat separately. Record availability and secrecy of fields without capturing restricted values. |
| VIS-01, VIS-02, VIS-03, VIS-05, VIS-10 and E2E-18 | Not run | Inspect the assembled quiet, busy, overnight and dungeon pages with native fonts at default and large Diary Size. Include long translated labels, text taller than one leaf, a scoped map with an unobserved gap, and a date containing only a continuation link. |
| CAP-12 and E2E-09/10 | Not run | Use an actual controller to open a dated outing, follow a map and related history, retrace open destinations and restore focus. Repeat across combat interruption, controller disable and mouse takeover. Verify Back and text scrolling at a large Diary Size. |
| E2E-09/17 | Not run | Close and reopen the book, then do a normal `/reload` after reading partway through a long outing. Verify restoration in separate and shared diaries, including after a new fact arrives. |

## Open checks with players

| Handoff coverage | Status | What to learn |
| --- | --- | --- |
| PEV-01, PEV-02 and E2E-01/02/03 | Not run | Ask players which parts of their quiet or mixed outing they want to remember before they read the account. Compare outing-first and day-sequence reading with the same observations and record missing, duplicated or overclaimed moments. |
| PEV-03, PEV-05 and E2E-09/10/18 | Not run | Give readers a past outing to revisit through its date, map or related history. Observe whether they can return to their place using their preferred input and text size. |
| PEV-06 and E2E-17 | Not run | Ask returning players to resume an older outing after real elapsed play. Check whether it is still recognisable and whether choosing when to refresh helps them keep their place. |

## Adventure Diary blueprint follow-up

The local fork starts from `a12c37b`. The rollback tag `adventure-diary-checkpoint-2026-11-23` still points to `b26072d`. Existing witness attribution, party-loot rules, locale coverage and map ownership are the integration base. The upstream v4.2.5 release commit documents a party-loot fix and an expanded vendor dungeon catalogue. The fork has its verified-loot handling and retains its curated map catalogue for this work. [Upstream v4.2.5 commit](https://github.com/social-diary/social_diary/commit/ad54462002ef77113d63d12cc09dcbb381b4597c)

| Package | Implemented behavior and remaining acceptance |
| --- | --- |
| ENG-00 | Reconciled the installed files and actual fork. The local Forever executable reports `1.60.1.71037`. `GetBuildInfo()` in a logged-in session has not been observed. |
| ENG-01 | Confirmed or unknown results remain distinct, trader wording is neutral, and earlier encounter links use owner, instance, difficulty and encounter identity. Combat secrets, meter timing and client event order still need native checks. |
| ENG-02–04 | Schema 8 adds owner-scoped durable source, sitting, outing and passage references. Reading position follows the same semantic block through layout changes. Legacy notes acquire an outing reference when the match is unique. A passage whose split changes can redirect through a still-retained source. Native typography and the authored-play corpus remain open. |
| ENG-05 | Keep stores a bounded outing excerpt with public quest or rare labels, places, one observed activity and a level. Authored notes and retained excerpts remain readable on their original date after source loss. Exact surviving sources also carry their attachments when a loose outing joins a sitting. Broader multi-source factual capsules remain open. |
| ENG-06 | The dated index and shared earlier-pages inset cover authored text and readable retained entity cues. Explicit person history includes confirmed duel and PvP encounters. Inset links and Back run through the reader's logical destination and restore the invoking focus. |
| ENG-07 | Own quest cycles track observed acceptance/reacquisition, objective progress, confirmed turn-in and unknown removal, with a related link to a retained acceptance. Exact stock allocation, explicit failure, objective focus and companion membership need their native evidence. |
| ENG-08 | Existing confirmed travel and scoped maps now share place history. Passage dates and timestamps come from observed visits. Landmark precision and additional transport candidates need their native probe. |
| ENG-09 | The fork's craft, recipe, fishing and gathering paths are reused. Observed increases in a known profession's cap are distinct from reaching it. Adoption and removal, plus the native craft and fishing source variants, remain gated. |
| ENG-10 | Completed noteworthy trades can appear in the outing from their retained interaction receipt. Quieter exchanges remain in People. Native vendor, auction and mail transaction semantics remain gated. |
| ENG-11 | The exact-copy tooltip and the item history inset reuse actual acquisition and wear checkpoints when available. Missing copy identity yields only allowed type-level information. Native tooltip identity and wider lifecycle scenarios remain open. |
| ENG-12 | Independently credited outdoor rare kills can appear in the player's outing when no shared session accounts for them. A readable matching corpse and own credit are required. Pet credit, causal recovery and effect-specific assistance need their native checks. |
| ENG-13 | A later confirmed defeat can refer back to the same earlier unresolved encounter without changing its ending. Existing visit and map details remain the specialist route. Phase-specific participation and complete native visits remain open. |
| ENG-14 | Exact retained duel and confirmed world-PvP history uses the shared inset and existing match parsers. Locale-specific live outcomes and additional opponent cases need CP-19. |
| ENG-15 | The existing Hunter story requires a readable matching target and outcome. A matching interrupted cast is ignored and retained pet and beast names are searchable. General ability learning and committed talent changes remain gated by CP-05/06. [Camelot talent frame](https://github.com/Gethe/wow-ui-source/blob/734f065329cff4992835b01a84f210a297db91b6/Interface/AddOns/Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua#L102-L185) |
| ENG-16 | Standard personal reputation records compare consecutive readable tiers by faction ID. Friendships, paragon progress and account standings fall outside this reduced path. Legacy challenges require their own native evidence. [Camelot reputation UI](https://github.com/Gethe/wow-ui-source/blob/734f065329cff4992835b01a84f210a297db91b6/Interface/AddOns/Blizzard_UIPanels_Game/Camelot/ReputationFrame.lua#L86-L90) |
| ENG-17–18 | Shared history uses retained encounter and co-presence evidence. Campfire countdowns are cancelled across loading and cannot be reattributed to a later location. Broad ambient event coverage and native proximity cases remain open. |
| ENG-19 | One text field writes today, the selected date, outing, place or verified item copy. A place can carry a note for next time. Item notes remain on the written date after source expiry. Approximate historical placement and native controller text entry remain open. |
| ENG-20 | Future-schema data stays read-only. On login, compatible histories in the loaded diary pack older route rows in bounded batches. Packing preserves their decoded values, order and references and leaves the two live merge rows writable. Native SavedVariables verification and a warning threshold based on measured native performance remain open. |
| ENG-21 | The existing native book is the product surface. No peer transport, external reader or extra workspace was introduced. |
| ENG-22–23 | Registered Lua fixtures exercise rendered row structure, mock mouse/controller navigation, migrations, erasure and prohibited narrative claims. The assembled live walkthroughs, capability probes and real-player studies are not run. |

For a live run, record `GetBuildInfo()`, addon revision, locale, Diary Size and input method. Start with History search, a related page with Back, a reused item inset and writing on an older outing. Then test a newly accepted and turned-in quest across a loading boundary, an exact outdoor rare, and a dungeon whose earlier ending was uncertain. SavedVariables reload and future-schema fixtures belong on disposable data. The appendix of AD-DESIGN-2.0 provides the remaining capability and player-study cases.

Offline verification passed all 149 registered Lua suites and 135,425 checks using LuaJIT 2.1 with the Windows file-listing adapter. `luajit Dev/Locale/extract.lua --check` passed. Independent review reproduced three defects in earlier drafts (place anchor, quest reads during loading, and rare replay across grouping). The corrected cases pass in the full run; native verification remains unrun.

### Durable storage follow-up

The final implementation passed all 151 Lua suites and 135,602 assertions with the Windows LuaJIT 2.1 adapter. `luajit Dev/Locale/extract.lua --check` passed. Independent review checked migration, scoped annotation reveal, loose-to-sitting redirects and erased-reference fallbacks. The migration uses the fork's existing synchronous bootstrap. Historical packing runs after login in bounded turns.

Synthetic routes used alternating places, a road every four records and retained stop activity. Byte counts apply Lua string escaping and SavedVariables-style line overhead to route rows. Timings are medians of seven offline CPU samples. The last column includes rebuilding the date index and preparing the middle day without rendering frames.

| Workload | Rows | Modeled bytes before → after | Packing turns, peak | Cold decode | Warm date index | Search | Index and middle day |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sparse hour | 6 | 410 → 384 | 1, <1 ms | <1 ms | <1 ms | <1 ms | <1 ms |
| Mixed six hours | 72 | 4,950 → 4,202 | 1, <1 ms | <1 ms | <1 ms | <1 ms | <1 ms |
| Month at three hours per day | 1,080 | 76,626 → 63,858 | 2, <1 ms | 2 → 2 ms | 2 → 2 ms | 2 → 2 ms | 1 → 2 ms |
| 720 hours | 8,640 | 628,506 → 518,461 | 9, 1 ms | 15 → 18 ms | 15 → 14 ms | 17 → 15 ms | 15 → 16 ms |
| Synthetic stress, 2,160 hours | 25,920 | 1,921,788 → 1,573,583 | 26, 3 ms | 52 → 71 ms | 54 → 55 ms | 54 → 52 ms | 64 → 58 ms |

Each workload decoded its original number of observations. These measurements establish the modeled route-row savings and cold decode trade-off. Native load, rendering, frames and file size need the Forever client and disposable copies of real history before setting a storage warning threshold.

Use a pre-test copy of the addon's SavedVariables files to test upgrading a real book. Keep a separate pre-upgrade backup if you intend to go back to an older addon. Once the game writes schema 8, reverting the Git checkout alone does not restore the earlier data format. Test bookmarks across `/reload`, chapter Back after deleting a disposable source, and existing keepsakes on a copied long history. The user's live installation and save data were left for their native test.
