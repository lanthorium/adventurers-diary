---
name: copywriter
description: Write or review player-facing text in Adventurers Diary (journal prose, timeline rows, toasts and cards, onboarding, empty states, settings labels and hints, tooltips, chat output, keybind names). Use whenever adding or changing a string a player will read, and for "/copywriter audit <area>" to check existing copy against the house voice.
argument-hint: "[what to write | audit <file or area>]"
---

# Adventurers Diary copy

The brand voice is set in `.impeccable.md` → *Brand Personality*: **warm,
personal, timeworn; a diary, quiet, never shouts during 
play.** This skill turns that into rules per surface. The changelog has its
own rule (`.claude/rules/changelog.md`); follow that one there.

Every string a player reads goes through the translation table
(`Locales/Locale.lua`, §7): the English is the key. Write British English:
*pencilled*, *colour*, *grey*, *levelling*.

## 1. Find the register first

Choose the register by the job of the text. A tooltip can contain a
recollection, a factual label and an action hint. Read each in context.

| Register | Where | Sounds like |
|---|---|---|
| **Book prose** | Diary accounts, tooltip memories, NPC recollections, Memoir and narrative histories | “We came back to the mine and got through on our second attempt.” |
| **Book ledger** | Timeline rows, lists, statistics, factual tooltip labels and card tags | “Quested together for 1 h 5 min”, “killed you twice” |
| **Book furniture** | Settings, keybinds, link-choices, confirms, the Blizzard settings stub | “Keep my own route” / “Applies to every character.” |
| **Chat** | `ns.Print` output, `/sd` help (`Core/Slash.lua`) | `Adventurers Diary added Thex to the diary.` |

The **parcel** (`UI/Windows/Intro/`) has its own character and keeps its
goblin shopkeeper humour on the envelope.

## 2. Voice rules (all registers in the book)

- **Who speaks.** The adventurer tells the story as **I**. Use **we** for
  actions the record supports as shared. Credit a companion’s own deed
  directly, and identify the owner when the story comes from another
  character’s diary. Use **you** for ledger labels, controls and hints.
- **What leads.** Lead with what mattered to the adventurer, such as a
  result, a reunion, a decision the player wrote down, or a return to
  unfinished work. Keep counts and mechanics in Details when they do not
  help tell that part of the story.
- **Tell, don't count.** Prose recaps where you went and who you were
  with. No scores, tallies or progress bars in words (“12 quests done”).
  Counts are fine where they *are* the story (“a chain of nine”, “killed you
  twice”).
- **Past tense for events**, present for state (“They're level 14 now”).
  Ledger retrospectives can use later knowledge. In diary prose, put later knowledge at the point it became known or in a clearly marked later note.
- **Short and plain.** Give a diary paragraph one focus. A sentence can join
  actions when the record establishes their relationship. Keep the actor clear.
  Ledger labels can omit the subject (“Reached on…”, “Flew to…”, “Bought your first…”).
- **Whole sentences, not slogans.** Taglines that clip the verb (“Every
  meeting, remembered”, “Your road, inked”, “Strangers, pencilled in”)
  sound like an advert, not a diary. Keep the verb and say it plainly:
  “Every meeting is remembered”, or with more room, “Each meeting is
  automatically noted down”. This holds for headings, toasts, the
  introduction's tour and the addon's own description too.
- **Vary the account with the history.** Check selection, repeated claims,
  grouping and references before changing wording. Let a new development
  change the emphasis. Avoid rotating synonyms or adding stock openings.
- **Quiet.** No exclamation marks. The only exceptions, both chosen by
  the user: the find card's “Your first green!” and the dungeon sheet's
  “Finally! After two drops, it’s yours” (an item lost on a Need roll
  before, at last won). Warnings are carried by colour and rules, not words: “A
  foe, nearby”, not “WARNING: FOE!”.
- **Humour is dry and rare**, never on errors or deaths of friends. “Even a
  boar, once” is the ceiling.
- **The pencil and ink metaphor** is the model of the data and holds
  everywhere: strangers are *pencilled in* by themselves, *rubbed out* after
  the retention days; adding someone *inks them in*, *for good*.
- **Use game names as the client gives them**: zones, items, creatures
  (with an article: “a Sunscale Lashtail”; rares bare), quest titles in
  curly quotes. Prefer *creature* or the name over gamer words (*mob*,
  *NPC*, *aggro*, *lvl*).

## 3. Words to use

One word per thing. If a sentence needs the other one, rewrite it.

| Thing | Say | Not |
|---|---|---|
| A person you added | *in your diary* / *ink in* / *add* | save, track, favourite |
| A stranger the addon kept | *pencilled in* | candidate, buffer, cached |
| Automatic forgetting | *rubbed out* / *forgotten* (book), *forget* (setting) | expire, purge |
| Taking someone out of the diary | *remove from the diary* (they go back to pencil) | delete |
| Wiping data for good | *delete* + what, + “This cannot be undone.” | clear, reset, remove |
| The player's movement record | *road* (book), *route* only in the one setting label | trail, path, track |
| A meeting | *crossed paths*, *met*, *together* | interaction, session, event |
| The pop-up | *toast* in Settings and changelog; *card* only on the card | notification, alert |
| Someone tagged hostile | *foe* | enemy, target, KOS |

Never show internal words: *interaction(s)*, *data*, *session*, *buffer*,
*retention*, *record(s)*, *SavedVariables*, *passive detection*.

## 4. Mechanics

Use the helpers; don't hand-format numbers or dates.

- **Durations.** Prose speaks them: `Spoken()` in `UI/Journey/Text/Time.lua`
  (“half an hour”, “three hours”). Ledger uses `ns.UI.Format.Duration()`
  (“1 h 5 min”). Mock-ups and samples must match the live formatter.
- **Counts.** Prose: words up to ten (`Count`, `Plural`, number words).
  Ledger: figures (`ns.UI.Format.Times()` → “4 times”). Never mix both in one
  sentence. Keep a number and its unit together with the no-break space the
  helpers use.
- **Dates.** Recent is relative (“today”, “yesterday”, a weekday within the
  week). Older is “6 October”, with the year only when it isn't this year
  (`ns.UI.Format.DayMonth`, `ns.UI.Format.DayLabel`, `ns.UI.Format.Ago`, `ns.UI.Format.At`). No
  ordinals, no zero padding. Timeline rows show only the time; the day is
  in the heading.
- **Case.** Sentence case for everything a player reads, including setting
  labels, headings and macro names. Rubrics (“LEVEL 12”, “WEEK OF…”, day
  headings, “IN THIS BOOK”) are written in sentence case in the source and
  uppercased by the code. Proper names keep their case: *Adventurers Diary*,
  *Your Diary*, *People*, *Recently nearby*, *Questie*, *World PvP*.
- **Punctuation.** Curly quotes and apostrophes in the book (“ ” ’), the
  ellipsis character (…). No “e.g.”, “fyi”, “&”, “(s)”, or a hyphen
  used as a dash.
- **No middle dots, ever** (the user, 9 Nov 2026). Never join words with
  a dot (`·`, `\194\183`, spaced or not), not in tooltips, ledger rows,
  tags, hints or headings. Say it as words instead: a comma (“Today at
  12:47, level 20”), “and”, its own line, or its own sentence. A list of
  separate things that needs a divider takes a line each.
  Sentences end with a full stop; labels, headings and link-choices don't.

## 5. Surface patterns

- **Empty states**: say what's missing, how it fills, what will appear.
  “Nothing of your road is on this map yet.” + the one thing to do.
- **Link-choices and buttons**: a verb for what happens. “Keep” and “Don’t”,
  “Tear it open”, “Put it back”. Never *OK*, *Submit*, *Yes/No*, *Dismiss*.
- **Destructive confirms**: name exactly what goes, then “This cannot be
  undone.” The confirm link repeats the verb (“Delete”).
- **Setting label**: what it does, in the player's words (“Notice who
  passes you in the open world”). **Hint**: one sentence on the
  consequence or the catch (“Only works if nameplates are on.”). An account
  setting's hint says “Applies to every character.” (`.claude/rules/settings.md`).
- **Toasts**: a heading of a few words, one sentence of story, two lines at
  most. Give the longest variant first so the fitter can fall back.
- **Tooltips.** Help the player recognise someone through a shared experience
  or a distinctive interaction. Keep lookup facts compact and separate.
  A click hint names the result (“Click to open their page in the diary”).
- **Errors and refusals**: what happened, then what to do. “Not during a
  fight. Try again after it.”
- **Chat**: after the coloured prefix, start lowercase, end with a full
  stop, plain words, no internals. Debug-only lines (behind `/sd debug`)
  may be technical.
- **Release summaries**: the short paragraph under each `## [X.Y.Z]` in
  `CHANGELOG.md`. It is read in-game at the top of each release on the
  _Changelog_ page in Settings, and again as the release notes on
  CurseForge and GitHub, so it is the first thing a player sees of an
  update. One or two sentences: what the update is about as a whole, not
  a list of its entries. Warm and plain, the author talking to the player,
  not the diary narrating. Feature names in italics, as in the entries.
  Openers the user likes: “This Update brings / adds / introduces /
  integrates …”, “A big Update: …”, and for a small one, “Just small
  fixes connected to Battleground Data and how they’re displayed in
  _Your Diary_.” Name the one or two things a player would notice; a
  fixes-only release says so and names the area. Plain apostrophes and
  quotes there (it is Markdown), and still no exclamation marks.
- **Credits in the changelog**: an entry may thank the player who
  reported or helped with it, by a trailing `(thanks Name)` at the end of
  the bullet line: `- _Hunts_ in _Your Diary_ are no longer confused by
  crafting (thanks Wendla Morrow)`. The character or player name only, as
  they gave it; never an `@` (GitHub would notify someone), never a
  realm or a link. Only real people who asked or agreed to be named;
  samples and tests use invented names. The Changelog page shows it under
  the entry as “Thanks to %s”.

## 6. How to work

For generated recollections, follow [AGENTS.md](../../../AGENTS.md#read-before-working)
and the [writing skill](../../../.agents/skills/adventurers-diary-writing/SKILL.md).
Review the actual generated surface in context. For an audit, locate the
shared decision behind the reading. Suggested copy cannot demonstrate a fix.

**Writing new copy**

1. Name the register (§1) and read the neighbouring strings and helpers.
2. Draft. For prominent copy (headings, toasts, onboarding, empty states)
   give the user two or three variants with a one-line reason each, and
   recommend one.
3. Check against §2–§5. Read it aloud: if it sounds like a form or a log,
   rewrite it as the diary would say it.
4. Check fit: long names and translations of zones are long; test with the
   longest realistic values (“Hillsbrad Foothills”, an 18-character name).
5. Check what existing assertions protect before changing expectations.
   Preserve the behaviour and verify the reading under the
   [completion checks](../../../.agents/skills/adventurers-diary-writing/references/writer-regressions.md#evidence-of-completion)
   for narrative changes. Run `luajit tests/run.lua`. On Windows, see the
   [offline runner instructions](../../../Dev/WriterProof/README.md#settle-and-repair-published-wording).

**`audit <file or area>`**

List the strings that break §2–§5 as a table: `file:line`, current text,
the rule, the proposed text. Group by severity: *breaks the voice*
(internals, dev slang, OK/Dismiss), *inconsistent* (case, terms, number
format), *polish*. Don't edit until the user picks what to apply.

When the user settles a question these rules don’t cover, add it to the relevant skill. Keep usage and house terms here. Keep narrative selection, evidence and continuity in the Adventurer’s Diary writing skill.

## 7. Translation

**The mechanics** (`Locales/Locale.lua` has the details):

- Wrap every player-facing string: `L["Keep my own route"]`, and for
  values `ns.Fmt(L["Quested together for %s"], d)` (or `ns.T(key, ...)`).
  `local L, Fmt = ns.L, ns.Fmt` at the file's top. The key is always one
  plain double-quoted literal, never built (`L[name]`, `L["a" .. b]` are
  invisible to the extractor).
- **Whole sentences, never fragments.** `"Met " .. name .. " in " .. zone`
  can't be translated: German puts the verb elsewhere. Write one template
  per sentence shape (`"Met %1$s in %2$s"`); where code glues optional
  parts, give each combination its own template rather than gluing
  translated pieces. Fragments are fine only when they are whole units
  (a label, a list joiner).
- **Positional placeholders** (`%1$s`, `%2$d`) whenever a template has two
  or more values, so a translation can reorder them. In one template all
  positional or none. `%%` for a literal percent.
- **Counts go through `ns.Plural`**, never `n == 1 and L[a] or L[b]`:
  one key ending in `##plural`, its English forms singular first, split by
  `|`: `ns.Plural(rows, L["%d interaction on record|%d interactions on record##plural"])`.
  A locale writes as many forms as its rule has, in CLDR order (German 2,
  Russian 3: one|few|many); `grammar.PluralForm(n)` picks one (French
  takes the singular for 0, Russian for 21). A form may drop the number
  ("a fight|%d fights") only where it means exactly 1, so translations to
  French or Russian keep the number in every form. No `|cff..|r` inside a
  plural value: colour goes round the call. The values after the text
  fill the form; with none, the count does. A key may also carry a
  context before it (`"...##zone##plural"`). "twice" is a word, not a
  plural form: `Format.Times` asks `L["twice"]` for 2, and a locale with no
  such word writes `""` there, so 2 takes the plural. Lists past their
  limit take `Format.MORE` / `Format.OTHERS` ("A, B and 3 others").
- **A zone or dungeon after a preposition is one phrase**:
  `Fmt(L["Found %1$s %2$s##zone"], item, ns.ZoneIn(mapID, zone))` gives
  "Found Linen Cloth in The Barrens"; `ns.DungeonIn(instanceID, name,
  role)` the same for a dungeon. The locale writes the phrase ("im
  Brachland", "в Дуротаре"), so a `##zone` template never has its own
  preposition before the place. `role` picks it: "in" (default), "to",
  "from", "into", "through", "near", "at", "around", "round". A subzone has no id:
  it goes through `ns.ZoneIn(nil, subZone, role)`, and a locale that needs
  an article fills `grammar.SUBZONES[name][role]` by the client's name
  ("Wegekreuz" -> "am Wegekreuz"). The English wording never changes to
  suit a translation: the English is the golden copy.
- **Ordinals in words** ("your third match") go through
  `Format.Nth(n, words)` (`UI/Words/Format.lua`), with a word list per noun
  counted (`Format.NTH_MATCH`, or a file's own with its own context,
  `L["first##death"]`): an ordinal takes its noun's gender and case in
  most languages. Past the list it is the number's, `Format.Ordinal(n,
  context)` ("13th"; a locale's `grammar.Ordinal`, which takes the list's
  `context`, "match" or "death", for the noun's gender).
- **Dates, times and figures go through `Format`**, never `date("%H:%M")`
  or `%.1f` in a sentence: `Format.Day(n)` for a date's day,
  `Format.Clock(time)`, `Format.Decimal(n, places)`; a column in chat is
  padded with `Format.Pad` (it counts characters). A list of places after
  one preposition is `ns.ZonesIn(names, role, List)`.
- **A name that a sentence is about is the character's own** (from
  `ns.Characters.Name` / `FullName`, or noted with `ns.Locale.Says(name,
  sex)` where it comes from somewhere else): a translation's verb agrees
  with that character's sex (`<1:he/she>` in its words), matched by the
  name the template's value shows.
- **A shared template says what it joins**: `L["%1$s %2$s##name and deed"]`,
  never a bare `L["%1$s %2$s"]`; a translation orders and joins each use
  its own way.
- **Several counts in one line** are a plural each, set in a template:
  `Fmt(L["%1$s, %2$s##board row"], ns.Plural(a, ...), ns.Plural(b, ...))`.
- **One English word, two meanings**: add a context, `L["May##short"]`;
  the English shown is the part before `##`.
- **Never translate data**: saved values, table keys, event and setting
  names, slash-command tokens, sound/texture paths, strings matched against
  game text (chat patterns, combat log, tooltips), creature/zone/item names
  used to look up data. Translate the label shown for them instead.
- Text the game supplies (zone, creature, item, class, race names) is
  already in the client's language: leave it as it comes.
- Grammar that differs by language (plurals, articles, ordinals, the
  shared diary's "{you}") is a function in `ns.Locale.grammar` a locale may
  replace (`Locales/<id>/Grammar.lua`). The English helpers in
  `UI/Journey/Text/Grammar.lua` and `UI/Words/Format.lua` ask it first.
- After changing keys: `luajit Dev/Locale/extract.lua` (rewrites
  `Locales/enUS.lua`), then `luajit tests/run.lua` (tests/locale.lua checks
  every locale in the TOC against the keys: matching placeholders,
  no unknown keys (missing words are a note, not a failure), and plural words with one form per category of its rule) and `luajit tests/run.lua --locale <id>` (the whole suite
  under that locale: no addon errors).
