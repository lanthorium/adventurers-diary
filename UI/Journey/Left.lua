-- Your Diary's left page (JRN-11, JRN-13, JRN-15, JRN-22, JRN-23): the
-- character at its top (FillHeader), and the recap as the virtual list's
-- items (EntryItems): the rubrics, the open entry's prose with its names
-- made links (ToPerson), the player's note, the hindsight lines and the
-- ledger of zones, each row built and filled (BuildEntryRow,
-- UpdateEntryRow) with its faces and dot leaders. Under the open entry's
-- rubric, where it was played in more than one sitting or has a run page
-- (not spliced: Recap.Pieces), its sittings, each with its runs indented
-- under it (SITTINGS): the right page's contents for that level. A rubric
-- opens its level at its newest sitting, a sitting's line that sitting, a
-- run's line or a recorded run's row in the ledger its page, and a zone's
-- row its map (YourDiary.OpenLevel, OpenPiece, OpenRun, OpenFull:
-- Page.lua's). The run being played lays out its map instead, either row
-- (LiveRun), to trace the way through as it goes. With the pad in hand
-- (Solo) the list is the open level alone, chevrons either side of its
-- rubric (Chevrons, SOLO): UI/Journey/Pad.lua.
--
-- The module and its siblings: UI/Journey/Look.lua.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local Text = ns.UI.JourneyText
local ItemLinks = Text.ItemLinks
local Plate = ns.UI.JourneyPlate
local YourDiary = ns.UI.YourDiary

ns.RegisterStore("passage editor", function()
    local page = YourDiary.page
    if page then page.storyPicker, page.storyUndo = nil, nil end
end)

local LEFT_W = YourDiary.READER.width
local SCROLLBAR_WIDTH = ns.UI.SCROLLBAR_WIDTH

local ENTRY, LEDGER, PARAPHS, FACES = YourDiary.ENTRY, YourDiary.LEDGER, YourDiary.PARAPHS, YourDiary.FACES
local SITTINGS, SOLO = YourDiary.SITTINGS, YourDiary.SOLO
local PASSAGE_GAP = 9
local outingLinkSources = {}

-- Each feature can add links to the outings it connects on a dated page.
function YourDiary.RegisterOutingLinks(source)
    outingLinkSources[#outingLinkSources + 1] = source
end

-- A battleground's line under its sitting (UI/Journey/Match.lua) hangs a
-- pennant where a run's hangs its doorway, in the doorway's ink
-- (LEDGER.door): its pole `pole` by `h` px, its flag `w` px out and `flag`
-- px deep at the pole, drawn in `pieces` bands narrowing to its point.
local BATTLE = { pole = 1.2, h = 10, w = 7, flag = 5, pieces = 4 }

--------------------------------------------------------------------------
-- The character
--------------------------------------------------------------------------

-- Whose diary this is.
local function FillHeader()
    local page = YourDiary.page
    local own = ns.ownGUID and ns.OwnCharacters()[ns.ownGUID] or {}
    local name = table.concat({ own.first or ns.Plain(UnitName("player")) or "", own.surname or "" }, " ")
        :gsub("%s+$", "")
    page.name:SetFontObject(FONT.readingName)
    page.name:SetText(name)
    if (page.name:GetUnboundedStringWidth() or 0) > page.name:GetWidth() then
        page.name:SetFontObject(Style.FontVariant(FONT.readingName, 22))
    end

end

-- A name is a way to their page: People, open at them; a stranger's
-- opens their page pencilled in, the glimpse (the stranger-glimpse
-- proposal, 5 Nov 2026). Asked first: with neither (a stale strip whose
-- record the buffer has just forgotten), nothing happens, no page turns and
-- no sound, rather than an empty People page. Every name on Your Diary
-- (faces, prose, margin strips, the "met" strip, the witness card, the
-- dungeon notes) comes here.
local function ToPerson(guid)
    YourDiary.FollowPerson(guid)
end

--------------------------------------------------------------------------
-- The entries (left page)
--------------------------------------------------------------------------

-- How tall `text` wraps in `font` across the entries' text width, on a
-- font string of the page's own that is never shown.
local NOTE_INSET = 13
local NOTE_CARD_PAD = 8
local STORY_CHECK_INSET = 20
local CHRONICLE_TITLE = Style.FontVariant(FONT.readingTitle, 24)
local CHRONICLE_DATE = FONT.body
-- Leave a strip of bare paper between the measure and the scrollbar at the gutter.
local STORY_WIDTH = LEFT_W - SCROLLBAR_WIDTH - 2 - ENTRY.indent - 8
YourDiary.STORY_WIDTH = STORY_WIDTH

local function Measure(font, text, width)
    local page = YourDiary.page
    local m = page.measure
    m:SetFontObject(font)
    m:SetWidth(width or STORY_WIDTH)
    m:SetText(text)
    return math.ceil(m:GetStringHeight() or 0)
end

-- The names in an entry's prose made links to their pages (JRN-22): the
-- people from the diary crossed there, by the name the prose gives them,
-- the longest first so "Koko Skybluff" is never cut to "Koko".
local LINK = "|Hsdperson:%s|h|cff" .. Style.HEX.accent .. "%s|r|h"

local function NamesOf(e, story)
    local names, seen = {}, {}
    local function Add(guid)
        if not guid or seen[guid] then return end
        seen[guid] = true
        local name = ns.Characters.FullName(guid) or ns.Characters.Name(guid)
        if name and name ~= "" then names[#names + 1] = { name = name, guid = guid } end
    end
    for _, face in ipairs(e.faces or {}) do Add(face.guid) end
    for _, person in ipairs(e.people or {}) do
        if ns.Diary.IsDiary(person.guid) then Add(person.guid) end
    end
    for _, person in ipairs(e.company or {}) do Add(person.guid) end
    for _, join in ipairs(e.partyJoins or {}) do Add(join.guid) end
    if story then
        Add(story.person)
        for _, guid in ipairs(story.people or {}) do Add(guid) end
        for _, episode in ipairs(story.stories or {}) do
            Add(episode.person)
            for _, guid in ipairs(episode.people or {}) do Add(guid) end
        end
    end
    table.sort(names, function(a, b) return #a.name > #b.name end)
    return names
end

local function Linked(line, names, wholeName)
    local marks, people = {}, {}
    local function Keep(mark)
        marks[#marks + 1] = mark
        return "\001" .. #marks .. "\002"
    end
    -- References already written into the prose must not acquire a second
    -- link when an item or enemy happens to share a person's name.
    line = line:gsub("|H[^|]*|h.-|h", Keep)
    for _, n in ipairs(names) do
        local pattern = n.name:gsub("%p", "%%%0")
        if wholeName then pattern = "%f[%w\128-\255]" .. pattern .. "%f[^%w\128-\255]" end
        local count
        line, count = line:gsub(pattern, function()
            return Keep(LINK:format(n.guid, n.name))
        end)
        if count > 0 then people[#people + 1] = n end
    end
    return (line:gsub("\001(%d+)\002", function(k) return marks[tonumber(k)] end)), people
end

local function LinkedTravellers(line, claims, evidence, incomplete, resolve)
    local sources = {}
    for _, claim in ipairs(claims or {}) do
        if claim.predicate == "social.travelled-together" or claim.predicate == "social.travel-sightings" then
            for _, binding in ipairs(claim.sources) do
                local source = binding.ref or binding.record
                if source then sources[source] = true end
            end
        end
    end
    if not incomplete and not next(sources) then return end

    local labels, names = {}, {}
    for record in pairs(evidence) do
        local ref = ns.History.Ref(record)
        -- A settled paragraph can retain an exact travel record even when
        -- the landing was on the boundary of the claim's time range.
        local row = incomplete and ref and resolve(ref)
        if sources[record] or sources[ref] or row and row.domain == "sharedTravel" then
            local guid = record.guid
            local name = Text.Written(Text.Who(guid))
            if name ~= "" then
                if labels[name] == nil then labels[name] = guid
                elseif labels[name] ~= guid then labels[name] = false end
            end
        end
    end
    for name, guid in pairs(labels) do
        if guid and ns.UI.Journal.Route(guid) then names[#names + 1] = { name = name, guid = guid } end
    end
    table.sort(names, function(a, b) return #a.name > #b.name end)
    local ink, people = Linked(line, names, true)
    if #people == 0 then return end
    table.sort(people, function(a, b)
        return ink:find("|Hsdperson:" .. a.guid .. "|h", 1, true) < ink:find("|Hsdperson:" .. b.guid .. "|h", 1, true)
    end)
    return ink, people
end

local QUEST_LINK = "|Hsdquest:%d|h|cff" .. Style.HEX.accent .. "%s|r|h"
local ENGLISH_QUEST_QUOTE = "“%s”"

-- Render links from the records supporting this paragraph. Settled passages
-- have their own support, which can differ from the current draft's sources.
local function LinkedQuests(line, resolve, block, paragraph, claims, origin)
    local quote = L["“%s”"]
    local opening = quote:match("^(.-)%%")
    if not line:find("“", 1, true) and not (opening and line:find(opening, 1, true)) then return end
    local titles = {}
    local function Add(ref)
        local row = ref and resolve(ref)
        local record = row and row.domain == "questEpisodes" and row.record
        local id = record and ns.JourneyID(record.questID)
        if not id or type(record.title) ~= "string" then return end
        if record.state ~= "accepted" and record.state ~= "objectivesMet" and record.state ~= "turnedIn" then return end
        local title = Text.Written(record.title)
        if title == "" then return end
        local previous = titles[title]
        if previous == nil then
            titles[title] = { kind = "quest", id = id, title = title }
        elseif previous and previous.id ~= id then
            titles[title] = false
        end
    end
    local function Use(record)
        Add(ns.History.Ref(Text.Narrative.Source(record)))
    end
    if block then
        for ref in pairs(block.support) do Add(ref) end
    else
        Use(origin)
        for _, beat in ipairs(paragraph and paragraph.group or {}) do
            for _, record in ipairs(beat.records or {}) do Use(record) end
        end
        for _, claim in ipairs(claims or paragraph and paragraph.claims or {}) do
            for _, source in ipairs(claim.sources) do
                if source.ref then Add(source.ref) else Use(source.record) end
            end
        end
    end
    if next(titles) == nil then return end

    local links, seen = {}, {}
    local function LinkQuotes(words)
        local matches = {}
        local function Find(quest, format)
            local template = Fmt(format, "\001")
            local offset = template:find("\001", 1, true) - 1
            local quoted = Fmt(format, quest.title)
            local start = 1
            while true do
                local first, last = words:find(quoted, start, true)
                if not first then break end
                matches[#matches + 1] = { first = first, last = last, label = first + offset, quest = quest }
                start = last + 1
            end
        end
        for _, quest in pairs(titles) do
            if quest then
                Find(quest, quote)
                if quote ~= ENGLISH_QUEST_QUOTE then Find(quest, ENGLISH_QUEST_QUOTE) end
            end
        end
        if #matches == 0 then return words end
        table.sort(matches, function(a, b)
            if a.first ~= b.first then return a.first < b.first end
            return a.last > b.last
        end)
        local parts, from = {}, 1
        for _, match in ipairs(matches) do
            if match.first >= from then
                local quest = match.quest
                parts[#parts + 1] = words:sub(from, match.label - 1)
                parts[#parts + 1] = QUEST_LINK:format(quest.id, quest.title)
                from = match.label + #quest.title
                if not seen[quest.id] then
                    links[#links + 1], seen[quest.id] = quest, true
                end
            end
        end
        parts[#parts + 1] = words:sub(from)
        return table.concat(parts)
    end
    local parts, from = {}, 1
    for first, after in line:gmatch("()|H[^|]*|h.-|h()") do
        parts[#parts + 1] = LinkQuotes(line:sub(from, first - 1))
        parts[#parts + 1] = line:sub(first, after - 1)
        from = after
    end
    parts[#parts + 1] = LinkQuotes(line:sub(from))
    if #links > 0 then return table.concat(parts), links end
end

-- An entry's pieces, one a sitting it was played in (Recap.Pieces, worked
-- out as it is first asked and kept on the entry).
local function PiecesOf(e)
    local page = YourDiary.page
    if e.kind == "day" then
        return ns.JourneyDays.Prepare(page.days, e, ns.Journey.Mine(), page.ctx).pieces
    end
    return ns.JourneyRecap.Pieces(ns.Journey.For(ns.ownGUID), e, page.ctx or {})
end

-- The piece of `e` the right page shows, and its index: the one opened
-- (page.piece, kept with the entry it is of, so a stale index never
-- carries to another entry), else the newest. Nil where `e` is spliced:
-- the entry is drawn whole, as it always was.
local function OpenPieceOf(e)
    local page = YourDiary.page
    if not e then return nil end
    local pieces = PiecesOf(e)
    if e.spliced or #pieces == 0 then return nil end
    local k = page.pieceOf == e and page.piece or nil
    if k == 0 and e.kind == "day" then return nil end
    if not (k and pieces[k]) then k = #pieces end
    return pieces[k], k
end

-- One level at a time: the pad in hand (ns.UI.Pad.Input, asked as the
-- list is built; UI/Journey/Pad.lua builds it again as the hand changes).
local function Solo()
    local Pad = ns.UI.Pad
    return Pad ~= nil and Pad.Input.Active() == true
end

local function ChapterTitle(piece, includeTime)
    local passage = piece.passage or {}
    local place = piece.places and piece.places[1]
    local stop = piece.stops and piece.stops[1]
    local seg = stop and stop.seg
    local subZone = seg and seg.from <= piece.from and seg.subZone
    local name, source = piece.focusName or (piece.focusZone and ns.MapName(piece.focusZone)), piece.focusSource
    if piece.focusGathering or piece.datedGathering and piece.focusKind == "profession" then
        name = piece.focusPlace and piece.focusPlace ~= "" and piece.focusPlace
            or (piece.focusZone and ns.MapName(piece.focusZone))
    end
    if not piece.datedGathering then
        if not name and subZone and subZone ~= "" then name, source = subZone, seg end
        if not name and place then
            name, source = place.name or place.mapID and ns.MapName(place.mapID), nil
        end
        if not name then
            name = passage.stopName or passage.name or (passage.mapID and ns.MapName(passage.mapID))
            source = passage.record
        end
    end
    local fallback = ns.Fmt(L["Outing at %s"], ns.UI.Format.Clock(piece.from))
    if not name or name == "" then
        return fallback
    end
    name = Text.Written(name)
    if includeTime and not piece.multiDate then
        return ns.Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(piece.from), name), source, fallback
    end
    return name, source, fallback
end

local function ChapterFocusTitle(piece)
    if piece.focusKind == "world-event" then return piece.focusName end
    local zone = piece.focusZone and ns.MapName(piece.focusZone)
    local place = Text.Written(zone or piece.focusName)
    if piece.focusKind == "quest" and place ~= "" then
        local quest = Text.Written(piece.focusTopic)
        if quest ~= "" then return Fmt(L["%1$s, “%2$s”##chapter quest"], place, quest) end
        local words = L["Questing %s##zone"]
        return Fmt(words, ns.ZoneIn(piece.focusZone, place, nil, words == "Questing %s"))
    end
    if piece.focusKind == "profession" and piece.focusName then
        local subZone = Text.Written(piece.focusPlace)
        place = subZone ~= "" and subZone or Text.Written(zone)
        local activity = Text.Written(piece.focusName)
        if place == "" then return activity end
        local words = L["%1$s %2$s##zone, chapter profession"]
        local mapID = subZone == "" and piece.focusZone or nil
        return Fmt(words, activity, ns.ZoneIn(mapID, place, nil, words == "%1$s %2$s"))
    end
end

local function ChapterLabel(piece, withoutTime, heading)
    local focus = not piece.estimateSlice and ChapterFocusTitle(heading or piece)
    if focus then
        return (withoutTime or piece.multiDate) and focus or Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(piece.from), focus)
    end
    if heading then return ChapterTitle(heading, not withoutTime) end
    return (not piece.estimateSlice and YourDiary.BookText.Title(piece, piece.me or ns.ownGUID, withoutTime))
        or ChapterTitle(piece, not withoutTime)
end

function YourDiary.RevealPassageAt(entry, chapterIndex, at, atTop)
    local page = YourDiary.page
    local chapter = entry.pieces and entry.pieces[chapterIndex]
    if not chapter then return end
    local phases = ns.JourneyDays.Passages(chapter, ns.Journey.For(page.ctx.me), page.ctx)
    for _, phase in ipairs(phases) do
        if at >= phase.from and at < phase.to then
            for i, row in ipairs(page.items) do
                if row.readAt == phase.from then
                    if atTop then page.entries:SetOffset(i - 1) else page.entries:Reveal(i) end
                    return
                end
            end
            return
        end
    end
end

-- History's passage editor uses the same candidates as the reader, including
-- hidden stories the player can restore from here.
local function StoryChoices(add, chapterKey, phase, phaseRef, story, plan, preferences)
    local page = YourDiary.page
    local phaseKey = plan.phaseKeys and plan.phaseKeys[phase]
    local options = plan.options and plan.options[phase] or {}
    local hidden = plan.hidden and plan.hidden[phase] or {}
    if ns.dbReadOnly or not chapterKey or not phaseKey or (#options == 0 and #hidden == 0) then return end
    local owner, book, generation = page.ctx.me, ns.db, ns.wipeGeneration
    local anchor = "story-choices:" .. chapterKey .. ":" .. phaseKey
    local function Here(state)
        return state and state.anchor == anchor and state.owner == owner and state.book == book
            and state.generation == generation
    end
    local function State(id)
        return { anchor = anchor, owner = owner, book = book, generation = generation, id = id }
    end
    local editing = Here(page.storyPicker)
    local function Row(label, key, action, check, alternatives, otherKey)
        local width = STORY_WIDTH - (check ~= nil and STORY_CHECK_INSET or 0)
        local height = Measure(FONT.body, label, width)
        for _, other in ipairs(alternatives or {}) do height = math.max(height, Measure(FONT.body, other, width)) end
        local row = { text = label, font = FONT.body, height = height + ENTRY.para,
            chapterKey = key, readAt = phase.from, readPassage = phaseRef,
            storyAnchor = anchor, storyEditing = editing, storyCheck = check ~= nil,
            storyChecked = check, storyChoice = otherKey or check ~= nil and key }
        if action then
            row.action = function()
                if ns.db ~= book or ns.wipeGeneration ~= generation or owner ~= ns.ownGUID then return end
                for _, current in ipairs(page.items) do
                    if current == row then
                        action()
                        YourDiary.Rebuild(true)
                        for index, item in ipairs(page.items) do
                            if item.chapterKey == (row.storyChoice or anchor) then
                                page.entries:Reveal(index)
                                break
                            end
                        end
                        return
                    end
                end
            end
        end
        add(row)
    end
    local function Change(action, id, savedPhase)
        local passage = savedPhase or phaseKey
        local key = ns.StoryChapters.ChoiceSource(preferences, action, id, passage) or chapterKey
        if ns.StoryChapters.Set(owner, key, action, id, passage) then
            local entry = page.recap.entries[page.open]
            local chapter = entry and entry.kind == "day" and OpenPieceOf(entry)
            if chapter then YourDiary.BookText.ApplyChoice(chapter, phase, page.ctx, page.fights) end
            page.storyUndo = action == "hide" and State(id) or nil
        end
    end
    Row(editing and L["Done"] or L["Edit this passage"], anchor, function()
        if editing then page.storyPicker = nil else page.storyPicker = State() end
    end)
    local undo = Here(page.storyUndo) and page.storyUndo.id
    for _, option in ipairs(hidden) do
        if not editing and option.id == undo then
            Row(Fmt(L["Undo hiding “%s”"], option.title), anchor .. ":undo", function() Change("restore", undo) end)
            break
        end
    end
    if not editing then return end
    local shown = story.stories or (story.id and { story } or {})
    local checklist, byID, off = {}, {}, {}
    local function List(list, isHidden)
        for _, option in ipairs(list) do
            if option.id and not byID[option.id] then
                byID[option.id], off[option.id] = true, isHidden
                checklist[#checklist + 1] = option
            end
        end
    end
    List(options)
    List(hidden, true)
    List(shown)
    table.sort(checklist, function(a, b)
        local left, right = a.at or phase.from, b.at or phase.from
        if left ~= right then return left < right end
        return a.id < b.id
    end)
    for _, option in ipairs(checklist) do
        local id, title = option.id, option.title
        local hide = Fmt(L["Hide “%s” from this chapter"], title)
        local restore = Fmt(L["Restore “%s”"], title)
        local action = off[id] and "restore" or "hide"
        local visibility = anchor .. ":visibility:" .. id
        Row(off[id] and restore or hide, visibility,
            function() Change(action, id) end, not off[id], { hide, restore })
        local tell = Fmt(L["Tell “%s”"], title)
        local telling = Fmt(L["Telling “%s”"], title)
        local canTell = not off[id] and story.id ~= id
        Row(story.id == id and telling or tell, anchor .. ":select:" .. id,
            canTell and function() Change("select", id) end or nil, nil, { tell, telling }, visibility)
    end
    local selections = preferences and preferences.selected or {}
    local selectedPhase = phaseKey
    for saved, selected in pairs(selections) do
        if story.id == selected then selectedPhase = saved; break end
    end
    if selections[selectedPhase] then
        local selected = selections[selectedPhase]
        Row(L["Use the diary’s choice"], anchor .. ":automatic", function() Change("automatic", selected, selectedPhase) end)
    end
    local confirmations = {}
    for _, episode in ipairs(shown) do
        local label = episode.confirmLabel
        if label then confirmations[label] = (confirmations[label] or 0) + 1 end
    end
    for _, episode in ipairs(shown) do
        local id = episode.id
        if id then
            local suffix = #shown > 1 and ":" .. id or ""
            local label = episode.inferenceState and (episode.clearConfirmLabel or L["Clear my answer"])
                or episode.confirmLabel
            if label and (confirmations[episode.confirmLabel] or 0) > 1 then
                label = Fmt(L["%1$s, %2$s"], date("%H:%M:%S", episode.at), label)
            end
            if episode.inferenceState then
                Row(label, anchor .. ":clear" .. suffix, function() Change("clearInference", id) end)
            elseif label then
                Row(label, anchor .. ":confirm" .. suffix, function() Change("confirm", id) end)
            end
        end
    end
end

-- Keep the account uninterrupted. Its related reading and longer details
-- follow the prose and any words the player has written.
local function EditEncounterNote(owner, encounter)
    YourDiary.RememberReadingEncounter(encounter)
    YourDiary.WriteEncounterNote(owner, encounter, function() YourDiary.RevealReadingEncounter(encounter) end)
end

local function NoteHand(text)
    local font = Style.FontVariant(FONT.noteWritten, ns.Setting("largeStoryText") and 20 or 18)
    return Style.FontForText(font, text)
end

local function EncounterNote(add, owner, encounter, font, note, study, studyLabel)
    local memories = ns.JournalMemories
    note = note or memories.GetEncounterNote(owner, encounter.ref)
    if note and note.note then
        local format = ns.UI.Format
        local words = format.EncounterNoteHeading(note):gsub("|", "||") .. "\n"
            .. format.DatedNote(note.note:gsub("|", "||"), note.writtenAt, note.at)
        local hand = NoteHand(words)
        local pad = note.card and NOTE_CARD_PAD or 0
        add({ text = words, note = true, noteCard = note.card, font = hand,
            height = Measure(hand, words, STORY_WIDTH - NOTE_INSET - 2 * pad) + ENTRY.storyGap + 2 * pad,
            readKey = "encounter-note:" .. encounter.ref, encounter = encounter,
            dateAnchor = note.at or encounter.at,
            studyContext = study, studyLabel = studyLabel })
    end
    if owner == ns.ownGUID and not ns.dbReadOnly and not (note and note.questID) then
        local label = note and note.note and L["Edit note"] or L["Add note"]
        add({ text = label, font = font, height = Measure(font, label) + ENTRY.para,
            chapterKey = "encounter-note-action:" .. encounter.ref, encounter = encounter,
            action = function() EditEncounterNote(owner, encounter) end })
        if note and note.note then
            local label = note.card and L["Show as a note"] or L["Keep as a card"]
            local book, generation = ns.db, ns.wipeGeneration
            add({ text = label, font = font, height = Measure(font, label) + ENTRY.para,
                chapterKey = "encounter-note-card:" .. note.ref, encounter = encounter,
                action = function()
                    if book == ns.db and generation == ns.wipeGeneration
                        and memories.SetEncounterCard(owner, note, not note.card) then
                        YourDiary.Rebuild(true)
                    end
                end })
        end
        if note and note.placeName then
            label = L["Rename place"]
            add({ text = label, font = font, height = Measure(font, label) + ENTRY.para,
                chapterKey = "encounter-place-rename:" .. note.ref, encounter = encounter,
                action = function() YourDiary.RenamePlace(owner, note) end })
        end
    end
end

local function DeathWords(death, details)
    local claims = {}
    local ref = ns.History.Ref(death, "deathHistory")
    local function Claim(predicate, words, fields, at)
        if ref then
            claims[#claims + 1] = Text.Narrative.Claim(predicate, "recorded-death-detail", at or death.t, words,
                { { ref = ref, fields = fields } }, { death = death.id })
        end
    end
    local where = death.subZone or death.zone or (death.mapID and ns.MapName(death.mapID))
    local namedPlayer = death.killerGUID and ns.Characters.FullName(death.killerGUID)
    local who = namedPlayer
    if not who and not death.probable then who = Text.KillerName(death) end
    local line = Text.EnvironmentalDeathWords(death)
    local predicate, fields = line and "death.environment", { "id", "t", "environment", "probable" }
    if not line and who then
        line = details and death.spell and Fmt(L["%1$s killed me with %2$s."], Text.Written(who), Text.Written(death.spell))
            or Fmt(L["I was killed by %s."], Text.Written(who))
        line = Text.Capital(line)
        if not namedPlayer then
            predicate, fields = "death.killed", { "id", "t", "npcID", "name", "spell", "bare", "rank", "probable" }
        end
    end
    if not line then
        line = where and Fmt(L["I died %s.##zone"], ns.ZoneIn(death.mapID, Text.Written(where))) or L["I died."]
        predicate, fields = "death.died", { "id", "t", "mapID", "zone", "subZone" }
    end
    local prior = details and death.prior
    local earlier = prior and Text.KillerName(prior)
    local stamp = ns.UI.Format.Clock(death.t)
    local clockWords = Fmt(L["%1$s, %2$s"], stamp, ""):gsub("^%s+", ""):gsub("%s+$", "")
    Claim("death.time", clockWords, { "id", "t" })
    local description = line
    if earlier then
        local hit = prior.spell and Fmt(L["%1$s struck me with %2$s."], Text.Written(earlier), Text.Written(prior.spell))
            or Fmt(L["%s struck me before I died."], Text.Written(earlier))
        hit = Text.Capital(hit)
        Claim("death.struck", hit, { "id", "t", "prior.name", "prior.spell", "prior.bare", "prior.rank" })
        line = hit .. " " .. line
    end
    if predicate then Claim(predicate, description, fields) end
    if death.aliveAt then
        local recovery = Fmt(L["I was alive again at %s."], ns.UI.Format.Clock(death.aliveAt))
        line = line .. " " .. recovery
        Claim("death.alive", recovery, { "id", "t", "aliveAt" }, death.aliveAt)
    elseif death.releasedAt then
        local release = L["I released my spirit."]
        line = line .. " " .. release
        Claim("death.released", release, { "id", "t", "releasedAt" }, death.releasedAt)
    end
    local words = Fmt(L["%1$s, %2$s"], stamp, line)
    table.sort(claims, function(a, b)
        return (words:find(a.words, 1, true) or math.huge) < (words:find(b.words, 1, true) or math.huge)
    end)
    return words, claims
end

local function ReadingSources(paragraph, block, resolve, claims, origin)
    local records = {}
    local function Add(value)
        local record = Text.Narrative.Source(value)
        if type(record) == "table" then records[record] = true end
    end
    local function Resolve(ref)
        local row = ref and resolve and resolve(ref)
        if row then Add(row.record) end
    end
    if block then
        for ref in pairs(block.support or {}) do Resolve(ref) end
    else
        Add(origin)
        for _, beat in ipairs(paragraph and paragraph.group or {}) do
            for _, record in ipairs(beat.records or {}) do Add(record) end
            for _, record in ipairs(beat.evidence or {}) do Add(record) end
        end
        for _, claim in ipairs(claims or paragraph and paragraph.claims or {}) do
            for _, source in ipairs(claim.sources or {}) do
                if source.record then Add(source.record) else Resolve(source.ref) end
            end
        end
    end
    return records
end

local function SpecialistDetails(page, add, kind, record, chapter)
    local owner = page.ctx.me
    if record.me ~= owner then return end
    local ref = kind .. ":" .. record.id
    local encounter = { ref = ref, at = record.startedAt, mapID = record.mapID }
    if kind == "run" and not chapter then
        for _, turning in ipairs(Text.RunTurningPoints(record)) do
            add({ text = turning.text, font = FONT.reading, height = Measure(FONT.reading, turning.text) + ENTRY.para,
                readKey = "run-turning-point:" .. turning.at })
        end
    elseif kind == "match" then
        local line = Text.MatchTurningPoint(record)
        if line then
            add({ text = line, font = FONT.reading, height = Measure(FONT.reading, line) + ENTRY.para,
                readKey = "match-turning-point:" .. record.id })
        end
    end
    EncounterNote(add, owner, encounter, FONT.secondary)
    if not (ns.Journey.DeathHistory) then return end
    local deaths = {}
    local field = kind == "run" and "visitID" or "matchID"
    for _, death in ipairs(ns.Journey.DeathHistory(owner, record.startedAt, record.endedAt and record.endedAt + 1)) do
        if death[field] == record.id then deaths[#deaths + 1] = death end
    end
    local observations = kind == "run" and ns.Illustrations.Dungeon(record, page.now) or {}
    local combatFights = Text.InstanceCombatFights(kind, record, page.now)
    if #deaths == 0 and #observations == 0 and #combatFights == 0 then return end
    local key = "specialist-details:" .. ref
    local expanded = page.outingDetails == key
    local label = expanded and L["Hide details"] or L["Show details"]
    add({ text = label, font = FONT.secondary, chapterKey = key, height = Measure(FONT.secondary, label) + ENTRY.para,
        action = function() YourDiary.ToggleOutingDetails(key) end })
    if expanded then
        local bind = YourDiary.BookText.DetailEvidence(owner, {})
        local rows = {}
        local function Detail(at, row, death)
            rows[#rows + 1] = { at = at, order = #rows + 1, row = row, death = death }
        end
        for _, combat in ipairs(Text.CombatDetails(combatFights, page.now)) do
            Detail(combat.at, { text = combat.text, font = FONT.body, height = Measure(FONT.body, combat.text) + ENTRY.para,
                readKey = combat.key, readBlock = combat.key, expandedDetail = true,
                detailEvidence = bind(combat.text, combat.claims) })
        end
        for i, observation in ipairs(observations) do
            local line = Text.RunStudyLine(observation)
            local words = Fmt(L["%1$s, %2$s — %3$s##run note"], Text.Day(observation.at, page.now),
                ns.UI.Format.Clock(observation.at), line)
            local source = observation.source
            local claim
            if observation.kind == "encounter" then
                claim = { record = record, collection = "pulls", match = { id = source.id, start = source.start },
                    fields = { "name", "start", "stop", "confirmedAt", "outcome", "killed" } }
            elseif record.spans and record.spans[1] then
                claim = { record = record, collection = "spans", match = { from = source.from },
                    fields = { "to", "exitObserved", "ghost", "interrupted" } }
            else
                claim = { record = record, fields = { "startedAt", "endedAt" } }
            end
            local evidence = Text.Narrative.Claim("instance.study", observation.kind, observation.at, words, { claim })
            Detail(observation.at, { text = words, font = FONT.body, height = Measure(FONT.body, words) + ENTRY.para,
                readKey = "run-observation:" .. observation.at .. ":" .. i, expandedDetail = true,
                detailEvidence = bind(words, { evidence }) })
        end
        for _, death in ipairs(deaths) do
            local words, claims = DeathWords(death)
            Detail(death.t, { text = words, font = FONT.body, height = Measure(FONT.body, words) + ENTRY.para,
                readKey = "encounter-detail:death:" .. death.id, expandedDetail = true,
                detailEvidence = bind(words, claims) }, death)
        end
        table.sort(rows, Text.Narrative.Earlier)
        for _, item in ipairs(rows) do
            add(item.row)
            local death = item.death
            if death then
                EncounterNote(add, owner, { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }, FONT.secondary)
            end
        end
    end
end

local function EarlierStop(days, phase, day, now)
    for _, stop in ipairs(phase.stops or {}) do
        local seg, name = stop.seg, stop.seg.subZone
        if seg.mapID and name and name ~= "" then
            local map = ns.ZoneOf(seg.mapID) or seg.mapID
            local earlier, _, _, matched, at = ns.JourneyDays.Previous(days, map, day, name)
            if matched and at and day - earlier.day >= 14 * ns.DAY then
                local destination = YourDiary.OutingDestination(at, true)
                if destination then
                    return Fmt(L["Last recorded %1$s on %2$s##zone"],
                        ns.ZoneIn(nil, Text.Written(name), "at"), Text.Day(earlier.day, now)), destination
                end
            end
        end
    end
end

-- Keep nearby recorded fights together, with their exact note anchors
-- available under the same heading.
local function FightPlace(phase, record)
    if type(record.subZone) == "string" and record.subZone ~= "" then return record.subZone end
    for _, stop in ipairs(phase.stops or {}) do
        local seg = stop.seg
        if seg.mapID == record.mapID and seg.from <= record.t and record.t < seg.to then
            return seg.subZone and seg.subZone ~= "" and seg.subZone or seg
        end
    end
end

local function GroupLevelFights(rows, page, scope, savedNotes)
    local grouped, run, noteIndex = {}, {}, 1
    local function Finish()
        if #run > 1 then
            local first = run[1]
            local names, seen, refs = {}, {}, {}
            for _, row in ipairs(run) do
                local name = row.fight.name
                if not seen[name] then names[#names + 1], seen[name] = name, true end
                refs[row.item.encounter.ref] = true
            end
            local key = "level-fights:" .. scope .. ":" .. first.item.encounter.ref
            local open = page.levelFightGroup == key
            local opponents = ns.UI.Format.List(names, { max = 3, shown = 2 })
            local label = Fmt(open and L["Hide fights with %s"] or L["Fights with %s"], opponents)
            grouped[#grouped + 1] = { item = { text = label, font = FONT.secondary,
                height = Measure(FONT.secondary, label) + ENTRY.para,
                chapterKey = key, expandedDetail = true, fightGroup = refs,
                action = function() YourDiary.ToggleLevelFightGroup(key) end } }
            if open then
                for _, row in ipairs(run) do grouped[#grouped + 1] = row end
            end
        elseif run[1] then
            grouped[#grouped + 1] = run[1]
        end
        run = {}
    end
    for _, row in ipairs(rows) do
        while row.at and savedNotes[noteIndex] and savedNotes[noteIndex].at <= row.at do
            Finish()
            noteIndex = noteIndex + 1
        end
        local fight, first = row.fight, run[1]
        if not fight or first and (fight.map ~= first.fight.map or fight.place ~= first.fight.place
            or row.at - first.at > 5 * 60) then Finish() end
        if fight then run[#run + 1] = row else grouped[#grouped + 1] = row end
    end
    Finish()
    return grouped
end

local function EstimatedLabel(low, high, bounds)
    if bounds and bounds.lowerOnly then return Fmt(L["Level ≥%d"], low) end
    if bounds and bounds.upperOnly then return Fmt(L["Level ≤%d"], high) end
    if low == high then return Fmt(bounds and L["Level %d"] or L["Level ~%d"], low) end
    return Fmt(L["Level %1$d–%2$d"], low, high)
end

local function LevelEvidenceLabel(bounds)
    if bounds.quest and bounds.level then return L["Based on quest requirements and dated level observations."] end
    if bounds.quest then return L["Based on quest requirements."] end
    return L["Based on dated level observations."]
end

-- Ink studies sit in the measure of the reading, with bare paper around
-- the drawing and its own dated caption below. The map stays on its page.
local STUDY_ART = { height = STORY_WIDTH / 4, alpha = 1, top = 0, bottom = 1 }
local STUDY_ART_GAP = 5
-- Crop the Date archive's 512 × 256 panorama to its 170 px ink strip.
local STUDY_PANORAMA = { height = STORY_WIDTH * 170 / 512,
    alpha = 0.56, top = 43 / 256, bottom = 213 / 256 }

local function AvailableStudyArt(page, path)
    if not path then return end
    if not page.studyProbe then
        page.studyProbe = page.parent:CreateTexture()
        page.studyProbe:Hide()
        if page.studyProbe.SetBlockingLoadsRequested then page.studyProbe:SetBlockingLoadsRequested(true) end
        page.studyArtAvailable = {}
    end
    if page.studyArtAvailable[path] == nil then
        local probe = page.studyProbe
        page.studyArtAvailable[path] = probe:SetTexture(path) ~= false
            and (not probe.IsObjectLoaded or probe:IsObjectLoaded())
        probe:SetTexture(nil)
    end
    return page.studyArtAvailable[path] and path or nil
end

local function StudySources(study)
    local sources = {}
    for _, record in ipairs(study.sources) do
        local fields = record.kind and { "kind", "from", "to", "mapID", "subZone" }
            or { "t", "mapID", "subZone", "placeID" }
        sources[#sources + 1] = { record = record, fields = fields }
    end
    return sources
end

local function SameRecallOuting(recall, day, ref)
    return recall and recall.ref and recall.ref == ref and recall.day == day
end

local function ReadOuting(scope, chapter, now, fights, add, storyFont, recall, trace)
    local page = YourDiary.page
    local outing = chapter or scope
    local journey = ns.Journey.For(page.ctx.me)
    local Days = ns.JourneyDays
    local book = YourDiary.BookText
    local reading = chapter and book.Chapter(page, chapter, false, trace)
    local phases = reading and reading.phases or { outing }
    local plan = reading and reading.plan or Text.PlanOuting(outing, journey, nil, nil, nil, fights, nil, trace)
    if trace then trace.from, trace.to = outing.from, outing.to end
    local detailScope = table.concat({ ns.ownGUID or "", outing.kind,
        outing.kind == "day" and 0 or outing.week or outing.level or 0, (chapter and Days.OutingRef(chapter)) or outing.from or 0 }, ":")
    if chapter and chapter.estimateSlice then detailScope = detailScope .. ":" .. chapter.from end
    local expanded = page.outingDetails == detailScope
    local routine, seenPeople, related, hasDetails = {}, {}, {}, false
    local noteActions, deferredNotes, episodeLinks = {}, {}, {}
    local resolve = chapter and ns.History.Resolver(page.ctx.me)
    local resolveItem = resolve or ns.History.Resolver(page.ctx.me)
    local function AddRelated(item)
        if chapter then
            item.font = FONT.secondary
            item.height = math.max(18, Measure(item.font, item.text) + 5)
            related[#related + 1] = item
        else
            item.font, item.height = FONT.body, Measure(FONT.body, item.text) + ENTRY.para
            add(item)
        end
    end
    local hasPassage, placeLinked, previousDay, previousDetailDay = false, false, nil, nil
    local outdoor = ns.Illustrations.Outdoor(journey, outing)
    local hasSpecificStudy
    for _, study in ipairs(outdoor) do
        for _, phase in ipairs(phases) do
            if study.at >= phase.from and study.at < phase.to
                and (study.kind == "return" or AvailableStudyArt(page, study.texture)) then
                hasSpecificStudy = true
                break
            end
        end
        if hasSpecificStudy then break end
    end
    local context
    if not hasSpecificStudy then
        local visible = { me = outing.me, from = outing.from, to = outing.to, chapterRanges = phases }
        context = ns.Illustrations.Context(journey, visible, function(mapID, label)
            local path, name = Style.ChapterStudyArtwork(mapID, label)
            return AvailableStudyArt(page, path), name
        end)
    end
    local nextStudy, previousScene = 1, nil
    local transitions = chapter and chapter.kind == "day" and not chapter.estimateSlice
        and (ns.Locale.Is("enUS") or ns.Locale.Is("enGB"))
    local entry = chapter and page.recap.entries[page.open]
    local recorded = entry and entry.kind == "day" and entry.outings[page.piece]
    local sceneSources = recorded and (ns.Locale.Is("enUS") or ns.Locale.Is("enGB"))
        and ns.ReadingSources.ForOuting(page.ctx.me, Days.ChapterDate(entry, recorded))
    for _, phase in ipairs(phases) do
        local day = chapter and page.days and Days.DateOf(page.days, phase.from)
        local phaseRef = chapter and Days.PassageRef(chapter, phase)
        local story, passageAnchor
        if reading then
            story, passageAnchor = book.Passage(page, reading, phase)
        else
            story = Text.OutingStory(phase, now, fights, plan)
            passageAnchor = phase.from
        end
        local owner, notes = page.ctx.me, ns.JournalMemories
        local displayed, encounterRefs, studyEncounters, studies = {}, {}, {}, {}
        while outdoor[nextStudy] and outdoor[nextStudy].at < phase.to do
            local study = outdoor[nextStudy]
            nextStudy = nextStudy + 1
            if study.at >= phase.from then
                local ref = ns.History.RefFor(owner, study.record)
                local encounter = ref and { ref = ref, at = study.at, mapID = study.mapID } or nil
                if encounter then studyEncounters[ref] = encounter end
                studies[#studies + 1] = { study = study, encounter = encounter }
            end
        end
        local savedNotes = notes.EncounterNotes(owner, phase.from, phase.to)
        local detailActions = {}
        for _, writer in ipairs(Text.Paragraphs()) do
            if writer.detailActions then writer.detailActions(phase, owner, savedNotes, detailActions) end
        end
        local deaths = ns.Journey.DeathHistory and ns.Journey.DeathHistory(owner, phase.from, phase.to) or {}
        -- Compose from the source after selecting the current reading. An
        -- edition does not retain a second copy of an acquired document.
        local sceneFact = Text.Narrative.SourceFact(story, journey, sceneSources)
        if sceneFact then sceneSources = nil end
        local candidates = story.stories or (story.id and { story } or {})
        local datedNotes = story.datedNotes or {}
        local function Remember(encounter)
            if encounter.ref and not (encounterRefs[encounter.ref] or datedNotes[encounter.ref]) then
                encounterRefs[encounter.ref] = encounter
                return encounter
            end
        end
        local function StoryEncounter(episode)
            if not episode or not episode.id or episode.fallback then return end
            local first = episode.records and episode.records[1]
            local record = first and (first.rec or first.row or first)
            return { ref = episode.id, at = episode.at or phase.from, mapID = record and record.mapID }
        end
        for _, episode in ipairs(candidates) do
            local encounter = StoryEncounter(episode)
            if encounter then Remember(encounter) end
        end
        for _, anchor in pairs(story.lineNotes or {}) do Remember(anchor) end
        local moments, detailMoments = {}, {}
        -- Detail providers supply an encounter, its words and any claims.
        -- Keep the words with a saved note even while Details is closed.
        local function AddDetailMoment(moment)
            if Remember(moment.encounter) then
                moments[#moments + 1] = moment
                detailMoments[moment.encounter.ref] = moment
            end
        end
        for _, writer in ipairs(Text.Paragraphs()) do
            if writer.detailMoments then writer.detailMoments(phase, owner, AddDetailMoment) end
        end
        local hidden, recordedDetails = {}, {}
        for _, episode in ipairs(plan.hidden and plan.hidden[phase] or {}) do
            if episode.id then hidden[episode.id] = true end
        end
        for _, episode in ipairs(plan.options and plan.options[phase] or {}) do
            local record = episode.detailText and Text.Narrative.Source(episode.records[1])
            if record and not plan.claimed[record] then recordedDetails[episode.id] = episode.detailText end
        end
        local names = NamesOf(phase, story)
        local first = true
        local function AddPassage(item)
            item.dateAnchor = item.dateAnchor or passageAnchor
            previousScene = nil
            if chapter and first and hasPassage then
                item.topPad = PASSAGE_GAP
                item.height = item.height + item.topPad
            end
            first, hasPassage = false, true
            add(item)
        end
        local noteIndex, deathAnchors = 1, {}
        local function WriteNotesThrough(at)
            while savedNotes[noteIndex] and savedNotes[noteIndex].at <= at do
                local note = savedNotes[noteIndex]
                noteIndex = noteIndex + 1
                local calendar
                if note.marker and type(note.calendarHolidays) == "table" then
                    local holidays = {}
                    for _, title in ipairs(note.calendarHolidays) do
                        if type(title) == "string" and title ~= "" then holidays[#holidays + 1] = Text.Written(title) end
                    end
                    if #holidays > 0 then
                        hasDetails = true
                        calendar = expanded and Fmt(L["The calendar listed %s."], table.concat(holidays, ", "))
                    end
                end
                local context = detailMoments[note.ref]
                if not studyEncounters[note.ref] and not displayed[note.ref]
                    and not (expanded and (context or recordedDetails[note.ref]))
                    and (context or note.card or not hidden[note.ref] and not encounterRefs[note.ref]) then
                    displayed[note.ref] = true
                    local death
                    if note.death then
                        for _, event in ipairs(deaths) do
                            if "death:" .. event.id == note.ref then death = event; break end
                        end
                    end
                    local place = note.mapID and ns.MapName(note.mapID) or note.placeName and note.zone
                    local clock = ns.UI.Format.Clock(note.at)
                    if note.marker then clock = Fmt(L["Marked at %s"], clock) end
                    local anchor = context and context.words or note.boss and note.boss:gsub("|", "||")
                        or death and DeathWords(death) or (place and Fmt(L["%1$s, %2$s"], clock, place)) or clock
                    if note.placeName then
                        local name = note.placeName:gsub("|", "||")
                        anchor = name .. "\n" .. ((place and place ~= note.placeName)
                            and Fmt(L["%1$s, %2$s"], clock, place) or clock)
                    elseif note.marker and note.subject then
                        anchor = anchor .. "\n" .. Fmt(L["Recently spotted %s"], Text.Written(note.subject))
                    end
                    if calendar then anchor = anchor .. "\n" .. calendar end
                    AddPassage({ text = anchor, font = storyFont, height = Measure(storyFont, anchor) + ENTRY.para,
                        copyContext = (note.note or calendar) and true,
                        copySource = context and context.encounter.ref or death and ns.History.Ref(death, "deathHistory"),
                        readKey = "encounter:" .. note.ref, readAt = note.at, readPassage = phaseRef, encounter = note,
                        dateAnchor = note.at })
                    if expanded and death and note.note then deathAnchors[note.ref] = anchor end
                    EncounterNote(AddPassage, owner, note, FONT.secondary, note)
                end
            end
        end
        local function OfferNote(encounter, title)
            if noteActions[encounter.ref] or owner ~= ns.ownGUID or ns.dbReadOnly then return end
            noteActions[encounter.ref] = true
            local label = Fmt(L["Add a note to “%s”"], title)
            local words = Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(encounter.at), label)
            deferredNotes[#deferredNotes + 1] = { text = words, font = FONT.secondary,
                height = math.max(18, Measure(FONT.secondary, words) + 5),
                readAt = phase.from, readPassage = phaseRef,
                chapterKey = "encounter-note-action:" .. encounter.ref, encounter = encounter,
                action = function() EditEncounterNote(owner, encounter) end }
        end
        local detailEvidence = expanded and book.DetailEvidence(owner, phase)
        local studyIndex, studyDetails = 1, {}
        local function WriteStudiesThrough(at)
            local format = ns.UI.Format
            while studies[studyIndex] and studies[studyIndex].study.at <= at do
                local study, encounter = studies[studyIndex].study, studies[studyIndex].encounter
                studyIndex = studyIndex + 1
                WriteNotesThrough(study.at)
                local key, name = "study:" .. study.key, Text.Written(study.name)
                local day = format.DayMonth(study.at, now)
                local when = Fmt(L["%1$s at %2$s##entry time"], day, format.Clock(study.at))
                local returned = study.kind == "return"
                local visit = returned and Fmt(L["I came back to %s."], name)
                    or study.record.kind == "stop" and Fmt(L["I stopped at %s."], name) or Fmt(L["I was at %s."], name)
                local path = AvailableStudyArt(page, study.texture)
                local named
                for _, line in ipairs(story.lines) do
                    if line:find(name, 1, true) then named = true; break end
                end
                local caption
                if returned then
                    local date = ns.DayStart(study.earlierAt) == ns.DayStart(study.at) and when or day
                    caption = Fmt(L["%1$s, %2$s"], L["Return visit"], date)
                    if not named then caption = name .. "\n" .. caption end
                elseif path then
                    caption = named and day or Fmt(L["%1$s, %2$s"], name, day)
                elseif not named then
                    caption = visit
                end
                if caption then
                    local font = (path or returned) and NoteHand(caption) or storyFont
                    AddPassage({ text = caption, font = font, study = study, studyTexture = path,
                        readKey = key, readAt = phase.from,
                        readPassage = phaseRef, readSourceAt = study.at, encounter = encounter,
                        height = Measure(font, caption) + ENTRY.storyGap + (path and STUDY_ART.height + STUDY_ART_GAP or 0) })
                end
                if encounter then
                    local note = notes.GetEncounterNote(owner, encounter.ref)
                    if note then
                        displayed[encounter.ref] = true
                        EncounterNote(AddPassage, owner, encounter, FONT.secondary, note, study, caption == visit and visit or name)
                    else
                        OfferNote(encounter, name)
                    end
                end
                hasDetails = true
                if expanded then
                    local words = Fmt(L["%1$s, %2$s"], when, visit)
                    if returned then
                        local earlier = format.DayMonth(study.earlierAt, now)
                        words = words .. "\n" .. Fmt(L["Earlier visit on %s"], earlier)
                        if study.awayName then
                            words = words .. "\n" .. Fmt(L["Between visits, I was at %s."], Text.Written(study.awayName))
                        end
                    end
                    local claims = { Text.Narrative.Claim(returned and "route.landmark-return" or "route.landmark-study",
                        "illustration-visit", study.at, words, StudySources(study), { map = study.mapID }) }
                    studyDetails[#studyDetails + 1] = { text = words, font = storyFont, readKey = "detail:" .. key,
                        height = Measure(storyFont, words) + ENTRY.para, expandedDetail = true, detailAt = study.at,
                        detailEvidence = detailEvidence(words, claims) }
                end
                if expanded and returned then
                    for _, earlier in ipairs(study.sources) do
                        if earlier == study.earlierRecord or (earlier.t or earlier.from) == study.earlierAt then
                            local earlierRef = ns.History.RefFor(owner, earlier)
                            local source = earlierRef and resolveItem(earlierRef)
                            local destination = source and YourDiary.SourceDestination(owner, earlierRef, source)
                            if destination then
                                local label = L["Read the earlier visit"]
                                studyDetails[#studyDetails + 1] = { text = label, font = FONT.secondary,
                                    height = Measure(FONT.secondary, label) + ENTRY.para, expandedDetail = true,
                                    detailAt = study.at, outingLink = key .. ":earlier", action = function()
                                        return YourDiary.OpenOutingDestination(destination)
                                    end }
                                break
                            end
                        end
                    end
                end
            end
        end
        local function DetailTime(claims, fallback)
            local at = fallback
            if claims and claims[1] then
                at = claims[1].at
                local sourceAt
                for _, claim in ipairs(claims) do
                    if claim.at ~= at then return end
                    for _, source in ipairs(claim.sources or {}) do
                        local record = Text.Narrative.Source(source.record)
                        local time = type(record) == "table" and (record.t or record.time or record.from or record.startedAt)
                        if type(time) == "number" then
                            if sourceAt and sourceAt ~= time then return end
                            sourceAt = time
                        end
                    end
                end
            end
            if type(at) == "number" and at >= phase.from and at < phase.to then return at end
        end
        local spokenRoads = {}
        local function Write(put, lines, keys, detail, claims, times, origins)
            local peopleHere = {}
            local function WriteLine(i, line)
                local block = keys[i] or i
                local episode = not detail and story.lineStories and story.lineStories[i]
                local group = not detail and story.lineGroups and story.lineGroups[i]
                local paragraph = not detail and story.lineEvidence and story.lineEvidence[i]
                local writtenBlock = not detail and story.lineBlocks and story.lineBlocks[i]
                if block == "travel" then
                    if detail then
                        local told = spokenRoads[ns.History.Ref(origins and origins[i])]
                        if told == line then return end
                        if told and line:sub(1, #told + 1) == told .. " " then line = line:sub(#told + 2) end
                    else
                        local evidence = writtenBlock or paragraph
                        for _, claim in ipairs(evidence and evidence.claims or {}) do
                            if claim.form == "recorded-road-endpoints" then
                                local binding = claim.sources[1]
                                local ref = binding.ref or ns.History.Ref(binding.record)
                                if ref then spokenRoads[ref] = line end
                            end
                        end
                    end
                end
                if episode then
                    WriteStudiesThrough(episode.at)
                    WriteNotesThrough(episode.at)
                end
                local fact = not detail and sceneFact and sceneFact.index == i and sceneFact
                local scene
                if transitions and not (detail or fact or story.lineNotes and story.lineNotes[i]) then
                    line, scene = Text.Narrative.SceneTransition(line, paragraph, writtenBlock, group, previousScene, outing, owner)
                end
                -- Keep the source out of name and item matching, while carrying
                -- its position through any links added to the surrounding prose.
                local sourceMarker = "\003"
                if fact then
                    line = fact.line or line
                    line = line:sub(1, fact.at - 1) .. sourceMarker .. line:sub(fact.at)
                end
                local linked, people = Linked(line, names)
                local questText, quests
                if resolve then
                    if detail then
                        questText, quests = LinkedQuests(line, resolve, nil, nil, claims and claims[i],
                            origins and origins[i])
                    else
                        questText, quests = LinkedQuests(line, resolve, writtenBlock, paragraph)
                    end
                end
                local sealed = reading and reading.published[phase] and writtenBlock
                local evidence = sealed and ItemLinks.FromBlock(owner, sealed, resolveItem)
                    or ReadingSources(paragraph, writtenBlock, resolveItem, claims and claims[i], origins and origins[i])
                if writtenBlock and not sealed and next(evidence) == nil then
                    evidence = ReadingSources(paragraph, nil, resolveItem)
                end
                local travellerText, personLinks
                if chapter then
                    local bindings = detail and claims and claims[i] or (writtenBlock or paragraph or {}).claims
                    travellerText, personLinks = LinkedTravellers(questText or line, bindings, evidence,
                        sealed and not sealed.claimsComplete, resolveItem)
                end
                local itemText, itemLinks = ItemLinks.Render(travellerText or questText or (chapter and line or linked), evidence)
                local linkedText, copySource = itemText or travellerText or questText, nil
                if fact then
                    local function InsertSource() return fact.text .. " " end
                    line = line:gsub(sourceMarker, InsertSource)
                    if linkedText then linkedText = linkedText:gsub(sourceMarker, InsertSource) end
                    copySource = ns.ReadingSources.Ref(fact.id)
                end
                local row = { text = chapter and line or linked, font = storyFont,
                    linked = linkedText, quests = quests, itemLinks = itemLinks, personLinks = personLinks, copySource = copySource,
                    readKey = (detail and "detail:" or "passage:") .. phase.from .. ":" .. block,
                    readBlock = block, readAt = phase.from, readPassage = phaseRef, readSourceAt = episode and episode.at,
                    expandedDetail = detail, detailEvidence = detail and claims and detailEvidence(line, claims[i]),
                    detailAt = detail and DetailTime(claims and claims[i], times and times[i]),
                    encounter = (not group or #group == 1) and StoryEncounter(episode),
                    publishedBlock = sealed or nil,
                    height = Measure(storyFont, line) + (detail and ENTRY.para or ENTRY.storyGap) }
                if trace then
                    row.decisionSources = { moments = detail and trace:DetailMoments(phase, block)
                            or group or paragraph and paragraph.group or episode and { episode },
                        origin = origins and origins[i], claims = detail and claims and claims[i] or paragraph and paragraph.claims }
                end
                if not detail and #people > 0 then
                    row.readingPeople, row.readingSources = people, ReadingSources(paragraph, writtenBlock, resolve)
                end
                put(row, detail and claims and claims[i])
                if not detail then
                    previousScene = scene
                    local anchor = story.lineNotes and story.lineNotes[i]
                    if anchor and not displayed[anchor.ref] then
                        displayed[anchor.ref] = true
                        EncounterNote(put, owner, anchor, FONT.secondary)
                    end
                    for _, member in ipairs(group or (episode and { episode }) or {}) do
                        local encounter = StoryEncounter(member)
                        if encounter and not (displayed[encounter.ref] or datedNotes[encounter.ref]) then
                            displayed[encounter.ref] = true
                            local note = notes.GetEncounterNote(owner, encounter.ref)
                            if note and note.at >= phase.from and note.at < phase.to then
                                EncounterNote(put, owner, encounter, FONT.secondary, note)
                            elseif not note then
                                OfferNote(encounter, member.title)
                            end
                        end
                    end
                end
                for _, person in ipairs(people) do
                    local guid = person.guid
                    if (chapter or guid == story.person) and not seenPeople[guid] and ns.UI.Journal.Route(guid) then
                        seenPeople[guid] = true
                        peopleHere[#peopleHere + 1] = person
                    end
                end
            end
            for i, line in ipairs(lines) do WriteLine(i, line) end
            for _, person in ipairs(peopleHere) do
                local guid = person.guid
                local label = Fmt(L["Read about %s"], person.name)
                AddRelated({ text = label, readAt = phase.from, readPassage = phaseRef,
                    chapterKey = "chapter-person:" .. guid, personLink = true,
                    action = function()
                        local history = YourDiary.MemoryHistory
                        if not history.Open(function() return history.Person(guid, outing.from) end) then ToPerson(guid) end
                    end })
            end
        end
        if chapter and chapter.multiDate and day and day ~= previousDay then
            local label = Text.Day(day, now)
            AddPassage({ text = label, font = FONT.small, height = Measure(FONT.small, label) + ENTRY.para,
                readKey = "chapter-date:" .. phase.from, readBlock = "chapter-date", readAt = phase.from, readPassage = phaseRef })
            previousDay = day
        end
        local levelBounds
        if chapter and not chapter.estimateSlice then
            local low, high = ns.ChronicleBridge.EstimatedLevels(owner, phase.from, phase.to)
            if not low then
                local evidence = page.days and page.days.levelEvidence
                local dateEntry = evidence and day and page.days.dates[day]
                local dated = dateEntry and recorded and dateEntry.chapterDates[recorded]
                if not (dated and evidence.first and dated.to > evidence.first) then
                    levelBounds = ns.ChronicleBridge.ReconstructedLevels(evidence, phase.from, phase.to)
                    if levelBounds then low, high = levelBounds.low, levelBounds.high end
                end
            end
            if low then
                local label = EstimatedLabel(low, high, levelBounds)
                AddPassage({ text = label, font = FONT.small, height = Measure(FONT.small, label) + ENTRY.para,
                    readAt = phase.from, readPassage = phaseRef, copyContext = levelBounds ~= nil })
            end
        end
        if chapter and story.chapterFrom and story.chapterTo
            and ns.DayStart(story.chapterFrom) ~= ns.DayStart(story.chapterTo) then
            local label = Fmt(L["%1$s – %2$s"], Text.Day(story.chapterFrom, now), Text.Day(story.chapterTo, now))
            AddPassage({ text = label, font = FONT.small, height = Measure(FONT.small, label) + ENTRY.para,
                readKey = "chapter-dates:" .. phase.from, readBlock = "chapter-dates", readAt = phase.from, readPassage = phaseRef })
        end
        Write(AddPassage, story.lines, story.keys)
        WriteStudiesThrough(math.huge)
        WriteNotesThrough(math.huge)
        if context and context.at >= phase.from and context.at < phase.to then
            local date = ns.UI.Format.DayMonth(context.at, now)
            local caption = Fmt(L["%1$s, %2$s"], Text.Written(context.name), date)
            local font = NoteHand(caption)
            AddPassage({ text = caption, font = font, study = context, studyTexture = context.texture,
                readKey = "study:" .. context.key, readAt = phase.from, readPassage = phaseRef, readSourceAt = context.at,
                height = STUDY_PANORAMA.height + STUDY_ART_GAP + Measure(font, caption) + ENTRY.storyGap })
            context = nil
        end
        if day and not placeLinked then
            local label, destination = EarlierStop(page.days, phase, day, now)
            if destination then
                placeLinked = true
                if not SameRecallOuting(recall, destination.day, destination.outingRef) then
                    AddRelated({ text = label, readAt = phase.from, readPassage = phaseRef,
                        outingLink = "earlier-place:" .. phase.from, action = function()
                            return YourDiary.OpenOutingDestination(destination)
                        end })
                end
            end
        end
        local sources, sourceKeys, sourceClaims, sourceTimes, shown = {}, {}, {}, {}, {}
        local deathDetails = {}
        for _, death in ipairs(deaths) do
            local encounter = { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }
            Remember(encounter)
            local words, claims
            if expanded then
                words, claims = DeathWords(death, true)
                deathDetails[encounter.ref] = words
            end
            moments[#moments + 1] = { encounter = encounter, words = words, claims = claims }
        end
        for _, line in ipairs(story.lines) do shown[line] = true end
        for _, line in ipairs(story.details) do shown[line] = true end
        local function AddSource(line, record, claims)
            local key = record or line
            if line ~= "" and not shown[key] then
                shown[key] = true
                local at = #sources + 1
                sources[at], sourceKeys[at] = line, "source:" .. at
                sourceClaims[at], sourceTimes[at] = claims, record and (record.t or record.time)
            end
        end
        for _, episode in ipairs(#candidates > 0 and candidates or { story }) do
            local at = episode.relatedAt
            local linkKey = at and (episode.id or episode.relatedLabel or "") .. ":" .. at
            local destination = linkKey and not episodeLinks[linkKey] and episode.relatedLabel
                and YourDiary.OutingDestination(at, true)
            if destination then
                episodeLinks[linkKey] = true
                AddRelated({ text = episode.relatedLabel, readAt = phase.from, readPassage = phaseRef,
                    outingLink = "earlier-episode:" .. phase.from .. ":" .. at, action = function()
                        if episode.relatedAvailable and not episode.relatedAvailable() then return false end
                        return YourDiary.OpenOutingDestination(destination)
                    end })
            end
            if episode.item and episode.itemAction then
                local action = episode.itemAction({ episode.item })
                if action then
                    AddRelated({ text = action.label, chapterKey = "passage-item:" .. (#candidates > 1 and (episode.id or phase.from) or phase.from),
                        readPassage = phaseRef, readBlock = "item-link", readAt = phase.from,
                        itemStory = true, action = action.press })
                end
            end
            for i, line in ipairs(episode.sources or {}) do
                -- The timestamped death row already gives this fight's fatal spell.
                for _, event in ipairs(episode.events or {}) do
                    local detail = event.noteAnchor and deathDetails[event.noteAnchor.ref]
                    if detail and detail:find(line, 1, true) then shown[line] = true end
                end
                local record = episode.sourceRecords and episode.sourceRecords[i]
                AddSource(line, record, episode.sourceClaims and episode.sourceClaims[i])
            end
        end
        if expanded then
            for _, episode in ipairs(plan.options and plan.options[phase] or {}) do
                local prior = episode.earlierHandInDetail
                if prior then AddSource(prior.text, prior.record) end
            end
        end
        for _, spec in ipairs({ { "combatEncounters", "fight:", "combat-evidence" },
            { "closeCalls", "close:", "close" }, { "fights", "pvp:" } }) do
            local kind = ns.JourneyRecap.MOMENTS[spec[3]]
            for _, record in ipairs(phase[spec[1]] or {}) do
                if record.diaryRecordID and type(record.t) == "number" then
                    local name = record.name
                    if not chapter and kind and kind.encounterName then name = kind.encounterName(record) end
                    name = type(name) == "string" and name:find("%S") and name
                    -- Raw intervals without an opponent add no readable detail here. Story
                    -- evidence and existing notes are rendered through their own paths.
                    local routine = kind and kind.contextOnly and kind.contextOnly(record)
                    local encounter = (chapter or name or not routine)
                        and Remember({ ref = spec[2] .. record.diaryRecordID, at = record.t, mapID = record.mapID })
                    if encounter then
                        local title = name and Fmt(L["A fight with %s"], Text.Written(name)) or L["A fight"]
                        local words = Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(record.t), title)
                        local claim = Text.Narrative.Claim("combat.fought", "recorded-combat-detail", record.t, words,
                            { { record = record, fields = { "t", "name", "npcID", "mapID" } } },
                            { map = record.mapID, creature = record.npcID })
                        local place = not chapter and routine and name and record.mapID and FightPlace(phase, record)
                        local fight = place and { name = Text.Written(name), map = record.mapID, place = place }
                        moments[#moments + 1] = { encounter = encounter, words = words, claims = { claim }, fight = fight }
                    end
                end
            end
        end
        local detailedRecords = {}
        if expanded then
            local function Cover(record)
                local original = Text.Narrative.Source(record)
                if original then detailedRecords[original] = true end
            end
            for _, record in pairs(story.detailOrigins or {}) do Cover(record) end
            for _, claims in pairs(story.detailClaims or {}) do
                for _, claim in ipairs(claims) do
                    for _, source in ipairs(claim.sources or {}) do Cover(source.record) end
                end
            end
        end
        local function AddMoment(episode)
            local encounter = StoryEncounter(episode)
            if encounter and Remember(encounter) then
                local record = Text.Narrative.Source(episode.records and episode.records[1])
                if record and detailedRecords[record] then
                    if not displayed[encounter.ref] and not notes.GetEncounterNote(owner, encounter.ref) then
                        OfferNote(encounter, episode.title)
                    end
                    return
                end
                local detail = recordedDetails[episode.id]
                local words, claims = detail or episode.title, episode.titleClaims
                local name = record and (record.title or record.name)
                if not claims and type(name) == "string" and words == Text.Written(name) then
                    claims = { Text.Narrative.Claim("outing.named-moment", "recorded-moment-name", encounter.at, words,
                        { { record = record, fields = { record.title and "title" or "name" } } }) }
                end
                moments[#moments + 1] = { encounter = encounter, words = words, claims = claims, recordedDetail = detail ~= nil }
            end
        end
        for _, episode in ipairs(plan.options and plan.options[phase] or {}) do AddMoment(episode) end
        for _, episode in ipairs(plan.hidden and plan.hidden[phase] or {}) do AddMoment(episode) end
        table.sort(moments, function(a, b)
            if a.encounter.at ~= b.encounter.at then return a.encounter.at < b.encounter.at end
            return a.encounter.ref < b.encounter.ref
        end)
        hasDetails = hasDetails or levelBounds ~= nil or #story.details > 0 or #sources > 0 or #moments > 0 or #detailActions > 0
        hasDetails = hasDetails or Text.HasCombatDetails(phase.combatEncounters)
        if expanded then
            routine[#routine + 1] = function()
                -- Each note stays with its own detail. Summaries spanning
                -- several events keep their original order after dated facts.
                local rows = {}
                local function Detail(item, claims)
                    item.dateAnchor = item.detailAt or (item.encounter and item.encounter.at) or passageAnchor
                    rows[#rows + 1] = { item = item, at = item.detailAt, order = #rows + 1, claims = claims }
                end
                if levelBounds then
                    local words = LevelEvidenceLabel(levelBounds)
                    Detail({ text = words, font = FONT.secondary, height = Measure(FONT.secondary, words) + ENTRY.para,
                        copyContext = true, expandedDetail = true, detailAt = phase.from, readPassage = phaseRef })
                end
                for _, detail in ipairs(studyDetails) do Detail(detail) end
                Write(Detail, story.details, story.detailKeys, true, story.detailClaims, story.detailTimes, story.detailOrigins)
                for _, combat in ipairs(Text.CombatDetails(phase.combatEncounters)) do
                    Write(Detail, { combat.text }, { combat.key }, true, { combat.claims })
                end
                Write(Detail, sources, sourceKeys, true, sourceClaims, sourceTimes)
                for _, link in ipairs(detailActions) do
                    Detail({ text = link.text, font = FONT.secondary,
                        height = math.max(18, Measure(FONT.secondary, link.text) + 5),
                        chapterKey = link.key, readAt = phase.from, readPassage = phaseRef,
                        detailAt = DetailTime(nil, link.at), expandedDetail = true, action = link.action })
                end
                for _, item in ipairs(moments) do
                    if item.encounter.death or not displayed[item.encounter.ref] then
                        local words = item.words
                        Detail({ text = words, font = storyFont, readKey = "encounter-detail:" .. item.encounter.ref,
                            height = Measure(storyFont, words) + ENTRY.para, expandedDetail = true,
                            readBlock = item.recordedDetail and ("encounter-detail:" .. item.encounter.ref) or nil,
                            detailAt = DetailTime(nil, item.encounter.at),
                            detailEvidence = detailEvidence(words, item.claims), encounter = item.encounter,
                            copyContext = item.encounter.death and deathAnchors[item.encounter.ref] ~= words })
                        if not (displayed[item.encounter.ref] or datedNotes[item.encounter.ref]) then
                            local row = rows[#rows]
                            local function AddNote(note)
                                note.expandedDetail = true
                                if note.note then row.item.readBlock = row.item.readKey end
                                row.notes = row.notes or {}
                                row.notes[#row.notes + 1] = note
                            end
                            EncounterNote(AddNote, owner, item.encounter, FONT.secondary)
                            if row.at and not row.item.readBlock then row.fight = item.fight end
                        end
                    end
                end
                table.sort(rows, function(a, b)
                    local first, second = a.at or math.huge, b.at or math.huge
                    if first ~= second then return first < second end
                    return a.order < b.order
                end)
                local function RenderGroup(words, claims, first)
                    local rendered
                    Write(function(item)
                        if item.detailEvidence and item.detailEvidence.claimsComplete then
                            item.detailAt, item.readSourceAt, item.dateAnchor = first.at, first.at, first.at
                            rendered = { item = item, at = first.at }
                        end
                    end, { words }, { first.item.readBlock }, true, { claims })
                    return rendered
                end
                for _, writer in ipairs(Text.Paragraphs()) do
                    if writer.groupDetails then
                        rows = writer.groupDetails(rows, story, phase, journey, owner, savedNotes, RenderGroup)
                    end
                end
                if not chapter then rows = GroupLevelFights(rows, page, detailScope, savedNotes) end
                local detailDate = chapter and chapter.multiDate and day and Text.Day(day, now)
                if #rows > 0 and detailDate and day ~= previousDetailDay then
                    add({ text = detailDate, font = FONT.small, height = Measure(FONT.small, detailDate) + ENTRY.para,
                        readKey = "detail-date:" .. phase.from, expandedDetail = true })
                    previousDetailDay = day
                end
                for _, row in ipairs(rows) do
                    row.item.detailDate = detailDate
                    add(row.item)
                    for _, note in ipairs(row.notes or {}) do
                        note.detailDate = detailDate
                        add(note)
                    end
                end
            end
        end
    end
    hasDetails = hasDetails or #deferredNotes > 0
    if not hasDetails and #related == 0 then return end
    return function()
        if hasDetails then
            local label = expanded and L["Hide details"] or (#deferredNotes > 0 and L["Notes and details"] or L["Show details"])
            add({ text = label, font = chapter and FONT.secondary or FONT.body,
                height = Measure(chapter and FONT.secondary or FONT.body, label) + ENTRY.para,
                chapterKey = "outing-details", detailScope = detailScope,
                noteChoices = not expanded and #deferredNotes > 0 and deferredNotes or nil,
                action = function() YourDiary.ToggleOutingDetails(detailScope) end })
        end
        for _, write in ipairs(routine) do write() end
        if expanded then
            for _, item in ipairs(deferredNotes) do add(item) end
        end
        for _, link in ipairs(related) do add(link) end
    end
end

local function ChapterIndex(entry, at)
    if type(at) ~= "number" then return nil end
    for i, outing in ipairs(entry.outings) do
        local dated = ns.JourneyDays.ChapterDate(entry, outing)
        if dated.from <= at and at < dated.to then return i end
    end
end

function YourDiary.HistoryItems(page, index, current, currentChapter)
    if #index.entries == 0 and not page.daily then
        local text = L["No dated entries yet."]
        return { { text = text, font = FONT.body, height = Measure(FONT.body, text) + ENTRY.para } }
    end
    local items, month = {}, nil
    local function ManageRow()
        local label = L["Manage this page"]
        return { text = label, font = FONT.secondary, height = Measure(FONT.secondary, label) + ENTRY.para,
            memoryKey = "manage-page", action = YourDiary.ManageReadingPage }
    end
    if page.daily and YourDiary.MemorySearchItems(page, function(text, key, action)
        items[#items + 1] = { text = text, font = FONT.body, height = Measure(FONT.body, text) + ENTRY.para,
            memoryKey = key, action = action }
    end) then
        table.insert(items, 1, ManageRow())
        return items
    end
    if page.daily then
        local today = L["Write about today"]
        items[#items + 1] = { text = today, font = FONT.body, height = Measure(FONT.body, today) + ENTRY.para,
            memoryKey = "write-today", action = YourDiary.WriteToday }
        local histories = L["Histories"]
        items[#items + 1] = { text = histories, font = FONT.body, height = Measure(FONT.body, histories) + ENTRY.para,
            memoryKey = "subject-histories", action = YourDiary.MemoryHistory.OpenIndex }
        local milestones = L["Milestones"]
        items[#items + 1] = { text = milestones, font = FONT.body, height = Measure(FONT.body, milestones) + ENTRY.para,
            memoryKey = "milestones", action = YourDiary.MemoryHistory.OpenMilestones }
        local memoir = L["Memoir"]
        items[#items + 1] = { text = memoir, font = FONT.body, height = Measure(FONT.body, memoir) + ENTRY.para,
            memoryKey = "memoir", action = YourDiary.MemoryHistory.OpenMemoir }
    end
    local bookmarks = YourDiary.DateBookmarks()
    local Format = ns.UI.Format
    for i = #index.entries, 1, -1 do
        local entry = index.entries[i]
        local group = date("%Y-%m", entry.day)
        if month ~= group then
            month = group
            local text = ns.Fmt(L["%1$s %2$s"], Format.Month(entry.day), date("%Y", entry.day))
            items[#items + 1] = { text = text, font = FONT.faded, height = Measure(FONT.faded, text) + ENTRY.para }
        end
        local selected = entry == current
        local k = selected and currentChapter or ChapterIndex(entry, bookmarks[entry.day])
        local text = Format.DayLabel(entry.day, page.now)
        local place = entry.preview
        local name = place and (place.subZone ~= "" and place.subZone or ns.MapName(place.mapID))
        if name then text = text .. "\n" .. Text.Written(name) end
        local status
        if #entry.outings > 1 and k and k > 0 then
            status = ns.Fmt(selected and L["Reading chapter %1$d of %2$d"] or L["Last read chapter %1$d of %2$d"], k, #entry.outings)
        elseif selected then
            status = L["Reading"]
        end
        if status then text = text .. "\n" .. status end
        local index = i
        items[#items + 1] = { text = text, font = FONT.body, height = Measure(FONT.body, text) + ENTRY.para,
            chapterKey = "day:" .. entry.day, current = selected, action = function() YourDiary.OpenHistoryDay(index) end }
        if selected and page.daily then
            items[#items + 1] = ManageRow()
        end
        for _, link in ipairs(page.daily and entry.continuations or {}) do
            local label = Fmt(L["Continued from %s"], Format.DayLabel(link.day, page.now))
            local destination = YourDiary.OutingDestination(link.from)
            items[#items + 1] = { text = label, font = FONT.small, height = Measure(FONT.small, label) + ENTRY.para,
                chapterKey = "continued:" .. entry.day .. ":" .. link.from,
                action = function() YourDiary.OpenContinuedOuting(link, destination) end }
        end
    end
    return items
end

local function CurrentPlaceRecall(page)
    if page.tourReading or page.history or (page.mode ~= "plates" and page.mode ~= "full") then return end
    local place = ns.JourneyCapture.RecallPlace()
    local e = place and page.recap.entries[page.open]
    if not e or place.at < e.from or place.at > e.to
        or (page.mode == "full" and page.fullMap ~= place.mapID) then return end
    local scope = OpenPieceOf(e)
    if scope and (place.at < scope.from or place.at > scope.to) then return end
    local index = YourDiary.RecallIndex()
    if not index then return end
    local Days = ns.JourneyDays
    local entry, k = Days.OutingAt(index, place.at)
    place.day = entry and entry.day or Days.DateOf(index, place.at)
    place.excludeRef = entry and Days.OutingRef(entry.outings[k])
    return ns.DiaryRecall.Place(index, place)
end

-- History opens the tools for the page the reader left. Reuse the same
-- chapter plan and memory callbacks as the reading and writing surfaces.
function YourDiary.ManagementItems(page, entry)
    local items = {}
    local function Add(item) items[#items + 1] = item end
    local function Line(text, font, key, action)
        if not text then return end
        Add({ text = text, font = font, height = Measure(font, text) + ENTRY.para,
            memoryKey = key, action = action })
    end
    local chapter, chapterIndex = YourDiary.OpenPieceOf(entry)
    local place = page.mode == "full" and page.fullMap and ns.MapName(page.fullMap)
    local heading = entry.chapterHeadings and entry.chapterHeadings[chapterIndex]
    local title = place or chapter and ChapterLabel(chapter, false, heading) or ns.UI.Format.DayLabel(entry.day, page.now)
    Line(title, FONT.strong)
    if not ns.dbReadOnly and ns.DiaryRecall.HasHidden() then
        Line(L["Restore hidden suggestions"], FONT.body, "restore-suggestions", function()
            if ns.DiaryRecall.Restore() then YourDiary.RefreshMemoryItems() end
        end)
    end
    local function Published(item)
        local font = item.heading and FONT.strong or FONT.body
        Add({ text = item.text, font = font, height = Measure(font, item.text) + ENTRY.para,
            memoryKey = item.key, action = item.action, bookPreview = item.preview })
    end
    for _, kit in ipairs(YourDiary.KitPages.Items(page, entry, true)) do
        Line(kit.text, FONT.body, kit.key, kit.action)
    end
    if YourDiary.PublishedBookItems(page, entry, Published, true) then return items end
    for _, memory in ipairs(YourDiary.MemoryItems(page, entry, CurrentPlaceRecall(page))) do
        if memory.action then Line(memory.text, FONT.body, memory.key, memory.action) end
    end
    for _, memory in ipairs(YourDiary.OutingKeepsakeItems(page, entry)) do
        if memory.action then Line(memory.text, FONT.body, memory.key, memory.action) end
    end
    local copy = YourDiary.OutingCopyItem(page, entry)
    if copy then Line(copy.text, FONT.body, copy.key, copy.action) end
    local export = YourDiary.OutingExportItem(page, entry)
    if export then Line(export.text, FONT.body, export.key, export.action) end
    local letter = YourDiary.OutingCopyItem(page, entry, true)
    if letter then Line(letter.text, FONT.body, letter.key, letter.action) end
    YourDiary.PublishedBookItems(page, entry, Published)
    if chapter then
        local journey = ns.Journey.For(page.ctx.me)
        local phases = ns.JourneyDays.Passages(chapter, journey, page.ctx)
        local plan, key, preferences = YourDiary.BookText.ChapterPlan(page, chapter, journey, phases)
        for _, phase in ipairs(phases) do
            local story = Text.OutingStory(phase, page.now, page.fights, plan)
            local choices = {}
            StoryChoices(function(item) choices[#choices + 1] = item end,
                key, phase, ns.JourneyDays.PassageRef(chapter, phase), story, plan, preferences)
            if #choices > 0 then
                local label = ChapterLabel(phase)
                if label ~= title then Line(label, FONT.secondary) end
                -- A choice can shorten or lengthen the preview. Keep the controls above it.
                for _, choice in ipairs(choices) do Add(choice) end
                for _, line in ipairs(story.lines) do Line(line, FONT.reading) end
            end
        end
    end
    return items
end

local function AddPlaceRecall(page, add)
    local function Find() return CurrentPlaceRecall(page) end
    local recall = Find()
    if not recall then return end
    local history = YourDiary.MemoryHistory
    local words = history.RecallWords(recall)
    if not words then return end
    local function Link(words, key, font, action)
        add({ text = words, chapterKey = key, font = font, action = action,
            height = math.max(18, Measure(font, words) + ENTRY.para) })
    end
    Link(words, "recall-place", FONT.secondary, function()
        return history.FollowRecall(recall, Find, L["Back to the diary"])
    end)
    if not ns.dbReadOnly then
        Link(L["Hide suggestion"], "recall-place-hide", FONT.secondary, function()
            history.HideRecall(recall, Find)
            YourDiary.Rebuild(true)
        end)
    end
    return recall
end

-- The recap as list items: the prologue, then per entry its rubric. Only
-- the open entry says more (journey-revamp-plan §3): its opening, its sittings
-- and their runs where it is not spliced (SITTINGS), its paragraphs, the
-- player's note in their hand, the hindsight lines, then its ledger of
-- zones. A closed entry is its rubric and faces alone, so wherever the
-- list stands, the first thing under the character is a rubric, never
-- another level's zone rows. Returns the items and the index of each
-- entry's rubric.
-- With the pad in hand (Solo) the open entry alone, from its rubric down:
-- no prologue and no closed rubrics (rubrics holds the open one's only),
-- the rubric `solo`, with whether a level lies `older` and `newer` for
-- its chevrons (SOLO).
local function EntryItems(recap, now, fights, copyDate, trace)
    local page = YourDiary.page
    local storyFont = Style.FontVariant(FONT.reading, ns.Setting("largeStoryText") and 20 or 18)
    local items, rubrics = {}, {}
    local solo = Solo()
    local reading = page.daily and page.piece and page.piece > 0 and not page.history
    local single = solo or reading
    local function Add(item)
        item.itemLinks = item.itemLinks or ItemLinks.Existing(item.text)
        items[#items + 1] = item
    end
    local currentMatch = ns.Arathi.Live()
    local function CurrentMatchLink()
        if not currentMatch then return end
        local label = L["Current match"]
        Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
            chapterKey = "current-match", action = function() YourDiary.OpenMatch(currentMatch.id) end })
    end
    if #recap.entries == 0 then CurrentMatchLink() end
    local prologue = not single and Text.Prologue(recap.prologue) or nil
    if prologue then
        Add({ text = prologue, font = FONT.faded, height = Measure(FONT.faded, prologue) + ENTRY.prologue })
    end
    for i, e in ipairs(recap.entries) do
        -- Closed rubrics close up; the open entry stands apart.
        local open = i == page.open
        if open and e.kind == "day" then PiecesOf(e) end
        if single then
            -- (one level at a time: the others are a D-pad press away)
        elseif open and (i > 1 or prologue) then
            Add({ height = ENTRY.open })
        elseif i > 1 and i - 1 == page.open then
            Add({ height = ENTRY.after })
        end
        if open or not single then
            local title, aside = Text.Title(e, now), Text.Current(e)
            if e.estimateLow then
                title, aside = Text.Upper(EstimatedLabel(e.estimateLow, e.estimateHigh, e.levelBounds)), ns.UI.Format.DayMonth(e.day, now)
                if e.stageAt then aside = Fmt(L["%1$s, %2$s"], aside, ns.UI.Format.Clock(e.from)) end
            end
            Add({ title = title, aside = aside, paraph = i, entry = i,
                faces = e.faces, e = e, open = open, height = open and ENTRY.title or ENTRY.closed,
                solo = solo and not reading or nil,
                older = solo and not reading and (i > 1 or e.estimateLow and (page.piece or 1) > 1) or nil,
                newer = solo and not reading and (i < #recap.entries or e.estimateLow and (page.piece or 1) < #e.outings) or nil })
            rubrics[i] = #items
        end
        if i == page.open then
            CurrentMatchLink()
            local journal = ns.UI.Journal
            if page.daily and YourDiary.PersonStoryOrigin() then
                local label = L["Back to their story"]
                Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                    chapterKey = "chapter-person-return", action = YourDiary.ReturnToPersonStory })
            end
            local visit = page.mode == "run" and ns.history.instances[page.runVisit]
            local match = page.mode == "match" and ns.history.matches[page.matchId]
            local specialist = visit or match
            if specialist and YourDiary.OutingAt(specialist.startedAt) then
                local label, kind = L["Read this chapter"], page.mode
                Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                    chapterKey = "specialist-chapter", action = function()
                        return YourDiary.FromSpecialist(specialist.startedAt, kind, specialist.id)
                    end })
            end
            if page.mode == "match" and journal.MatchStoryReturn(page.matchId) then
                local label = L["Back to their story"]
                Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                    chapterKey = "person-story-return", action = function() journal.ReturnToSharedStory(page.matchId) end })
            end
            local opening = Text.Opening(e, now)
            if opening then
                Add({ text = opening, font = FONT.faded, height = Measure(FONT.faded, opening) + ENTRY.para })
            end
            local piece, at = OpenPieceOf(e)
            -- An ordinary full map keeps the complete account available.
            -- A map opened from a passage stays with that outing's prose.
            local scope = page.mode == "full" and not (page.passageMap or page.history) and e or (piece or e)
            if e.kind ~= "day" and type(scope.from) == "number" then
                local place, _, named = ChapterTitle(scope, false)
                local date = Text.Day(ns.JourneyRecap.SittingDay(scope.at or scope.from), now)
                Add({ text = date, font = CHRONICLE_DATE, readKey = "reading-dateline",
                    height = Measure(CHRONICLE_DATE, date) + (named and 3 or ENTRY.storyGap) })
                if named then
                    Add({ text = place, font = CHRONICLE_TITLE, readKey = "reading-place",
                        height = Measure(CHRONICLE_TITLE, place) + ENTRY.storyGap })
                end
            end
            local pieces = PiecesOf(e)
            local chapter = (reading or e.estimateLow) and pieces[page.piece]
            local lateSittings = e.kind ~= "day" and page.mode == "plates"
            local details = (chapter or lateSittings) and {} or items
            local function Detail(item) details[#details + 1] = item end
            local dayOverview = e.kind == "day" and page.piece == 0 and page.mode == "plates"
            if (chapter or dayOverview) and page.outingTrail then
                local from = page.outingTrail[#page.outingTrail]
                local label = from.returnLabel or L["Back to chapter"]
                Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                    chapterKey = "related-back", action = YourDiary.ReturnToOuting })
            end
            for _, kit in ipairs(YourDiary.KitPages.Items(page, e)) do
                Add({ text = kit.text, font = FONT.body, height = Measure(FONT.body, kit.text) + ENTRY.para,
                    chapterKey = kit.key, action = kit.action })
            end
            if chapter then
                local publishedTitle, titleSupport
                if not chapter.estimateSlice then
                    publishedTitle, titleSupport = YourDiary.BookText.Title(chapter, page.ctx.me, true)
                end
                local heading = e.chapterHeadings and e.chapterHeadings[page.piece]
                local place, _, named = ChapterTitle(heading or chapter, false)

                local focus = not chapter.estimateSlice
                    and (#pieces > 1 or chapter.focusKind == "world-event" or heading)
                    and ChapterFocusTitle(heading or chapter)
                local usePublished = not focus and not heading and publishedTitle ~= nil
                local title = focus or (usePublished and publishedTitle) or (named and place) or Text.Day(e.day, now)
                Add({ text = title, font = CHRONICLE_TITLE, readKey = "chapter-heading",
                    publishedHeading = usePublished, titleSupport = usePublished and titleSupport or nil,
                    dateAnchor = chapter.from,
                    height = Measure(CHRONICLE_TITLE, title) + (#pieces > 1 and 5 or ENTRY.storyGap) })
                if #pieces > 1 then
                    local position = ns.Fmt(L["Chapters (%1$d of %2$d)"], page.piece, #pieces)
                    Add({ text = position, font = FONT.secondary, height = math.max(18, Measure(FONT.secondary, position) + ENTRY.para),
                        chapterKey = "chapter-contents", action = YourDiary.ToggleChapters })
                    if page.showChapters then
                        for k, p in ipairs(pieces) do
                            local label, index, entry = ChapterLabel(p, false, e.chapterHeadings and e.chapterHeadings[k]), k, i
                            Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                                chapterKey = "chapter:" .. p.from, current = k == page.piece,
                                action = function() YourDiary.OpenChapter(entry, index) end })
                        end
                    end
                end
            end
            local placeRecall = AddPlaceRecall(page, Add)
            if dayOverview then
                for _, link in ipairs(e.continuations or {}) do
                    local label = Fmt(L["Continued from %s"], ns.UI.Format.DayLabel(link.day, now))
                    local destination = YourDiary.OutingDestination(link.from)
                    Add({ text = label, font = FONT.body, height = Measure(FONT.body, label) + ENTRY.para,
                        chapterKey = "continued:" .. link.day .. ":" .. link.from,
                        action = function() YourDiary.OpenContinuedOuting(link, destination) end })
                end
            end
            if page.mode == "full" then
                local earlier = YourDiary.EarlierPlace()
                local label
                if page.history then label = L["Back to the place you were reading"] end
                if earlier and not SameRecallOuting(placeRecall, earlier.entry.day, earlier.outingRef) then
                    label = Text.EarlierVisit(earlier, page.fullMap, now)
                end
                if label then
                    local source = ReadingSources(nil, nil, nil, nil, earlier and earlier.fact and earlier.fact.record)
                    local linked, itemLinks = ItemLinks.Render(label, source)
                    Add({ placeLink = true, text = label, font = FONT.body, linked = linked, itemLinks = itemLinks,
                        height = Measure(FONT.body, label) + ENTRY.para })
                end
                if page.daily and not page.history then
                    local history = YourDiary.MemoryHistory
                    local map, day, subZone = page.fullMap, e.day, earlier and earlier.subZone
                    local function Read() return history.Place(map, day, subZone) end
                    local place = Read()
                    if place and #place.rows > (earlier and 1 or 0) then
                        local words = L["More about this place"]
                        Add({ text = words, font = FONT.body, height = Measure(FONT.body, words) + ENTRY.para,
                            chapterKey = "place-history", action = function() history.Open(Read) end })
                    end
                end
            end
            -- The sittings, oldest first, each one's runs under it.
            local outingLinks = {}
            if e.kind == "day" then
                for _, source in ipairs(outingLinkSources) do source(e, outingLinks) end
            end
            if at or e.kind == "day" then
                local first, last = chapter and at or 1, chapter and at or #pieces
                for k = first, last do
                    local p = pieces[k]
                    local label = e.kind == "day" and ns.UI.Format.Clock(p.at) or Text.SittingLabel(p, now)
                    if not chapter then
                        Detail({ sitting = k, label = label, aside = Text.Current(p), entry = i,
                            chosen = k == at, current = k == at and page.mode == "plates", height = SITTINGS.row })
                    end
                    if dayOverview then
                        local line = Text.DayPassage(p, now, fights)
                        if line and p.passage.kind ~= "death" and p.passage.kind ~= "death_stop" then
                            local font = p.passage.kind == "note" and FONT.noteWritten or storyFont
                            local source = ReadingSources(nil, nil, nil, nil, p.passage.record)
                            local linked, itemLinks = ItemLinks.Render(line, source)
                            Add({ passage = k, entry = i, text = line, font = font, linked = linked, itemLinks = itemLinks,
                                height = Measure(font, line) + ENTRY.para })
                        end
                    end
                    for _, link in ipairs(outingLinks[k] or {}) do
                        Detail({ outingLink = link.key, action = link.action, text = link.text, font = FONT.body,
                            height = Measure(FONT.body, link.text) + ENTRY.para })
                    end
                    -- Its runs and its battlegrounds together, in the order
                    -- they began (battleground-page.md §3): a session of three
                    -- matches or more one line (its overview), else a line a
                    -- match (its page).
                    local subs = {}
                    for _, visit in ipairs(YourDiary.RunsOf(p)) do subs[#subs + 1] = { t = visit.startedAt or 0, visit = visit } end
                    for _, session in ipairs(p.battlegrounds or {}) do
                        if ns.Matches.HasOverview(session) then
                            subs[#subs + 1] = { t = session.startedAt or 0, session = session }
                        else
                            for _, m in ipairs(session.matches) do
                                subs[#subs + 1] = { t = m.startedAt or 0, session = session, match = m }
                            end
                        end
                    end
                    table.sort(subs, function(a, b) return a.t < b.t end)
                    for _, sub in ipairs(subs) do
                        local visit, session, m = sub.visit, sub.session, sub.match
                        if visit then
                            Detail({ run = visit, label = visit.name or L["An instance"], entry = i, height = SITTINGS.runRow,
                                current = page.mode == "run" and page.runVisit == visit.id })
                        elseif m then
                            Detail({ bg = session, match = m, label = Text.MatchLine(m), entry = i,
                                height = SITTINGS.runRow, current = page.mode == "match" and page.matchId == m.id })
                        else
                            local open = page.mode == "matches" and page.session == session.key
                            if page.mode == "match" then
                                for _, x in ipairs(session.matches) do open = open or x.id == page.matchId end
                            end
                            Detail({ bg = session, label = Text.EveningLine(#session.matches), entry = i,
                                height = SITTINGS.runRow, current = open })
                        end
                    end
                end
                if not chapter then Detail({ height = SITTINGS.after }) end
            end
            local addOutingDetails
            if visit or specialist and not chapter then
                SpecialistDetails(page, Add, visit and "run" or "match", specialist, chapter)
            end
            if chapter or e.kind ~= "day" then
                addOutingDetails = ReadOuting(scope, chapter, now, fights, Add, storyFont, placeRecall, trace)
            elseif not specialist and not dayOverview then
                local names = NamesOf(scope)
                for _, line in ipairs(Text.Lines(scope, now, fights, true)) do
                    Add({ text = Linked(line, names), font = storyFont, height = Measure(storyFont, line) + ENTRY.para })
                end
            end
            -- Dated notes and hindsight belong to the same stretch as
            -- the prose. Other sittings keep their own words, and the
            -- full map keeps the level-wide account; nothing is removed.
            local source = scope
            if copyDate then
                -- The chapter's first quote may belong to a different date.
                -- Choose the first quote on the copied date before formatting it.
                source = { notes = {} }
                for _, note in ipairs(scope.notes or {}) do
                    if copyDate.Contains(note.time) then source.notes[#source.notes + 1] = note end
                end
            end
            local quote, more = Text.Note(source)
            if quote then
                local hand = NoteHand(quote)
                Add({ text = quote, font = hand, note = true, readKey = "quote", dateAnchor = source.notes[1].time,
                    height = Measure(hand, quote, STORY_WIDTH - NOTE_INSET) + (more and ENTRY.more or ENTRY.storyGap) })
                if more then
                    Add({ text = more, font = FONT.small, height = Measure(FONT.small, more) + ENTRY.para })
                end
            end
            -- The name in each is a link to them (the user's decision 5 on
            -- the stranger-glimpse proposal, 5 Nov 2026): their page, or a
            -- stranger's glimpse, through ToPerson as every name here.
            for _, f in ipairs(scope.hindsight or {}) do
                local line = Text.Hindsight(f)
                local short = Text.Short(f.guid)
                local hand = NoteHand(line)
                -- (`text` the words as read, `linked` as written on the row.)
                Add({ text = line, linked = short and Linked(line, { { name = short, guid = f.guid } }) or nil,
                    font = hand, later = f, height = Measure(hand, line) + ENTRY.later })
            end
            local function AddMemories(memories)
                for _, memory in ipairs(memories) do
                    if memory.note or not memory.action then
                        local text = memory.card and (L["Your card"] .. "\n" .. memory.text) or memory.text
                        local font = memory.note and NoteHand(text) or FONT.body
                        local pad = memory.card and NOTE_CARD_PAD or 0
                        local height = memory.note and Measure(font, text, STORY_WIDTH - NOTE_INSET - 2 * pad)
                            + ENTRY.storyGap + 2 * pad or Measure(font, text) + ENTRY.para
                        Add({ text = text, font = font, note = memory.note, noteCard = memory.card, dateAnchor = memory.copyAt,
                            memoryKey = memory.key, height = height })
                    end
                end
            end
            -- Whole-chapter notes and excerpts belong to the Date chapter.
            -- The stage already reads encounter notes in its own time window.
            if not e.stageAt then
                if YourDiary.MemoryItems then AddMemories(YourDiary.MemoryItems(page, e)) end
                if YourDiary.OutingKeepsakeItems then AddMemories(YourDiary.OutingKeepsakeItems(page, e)) end
                if YourDiary.Sources then
                    for _, source in ipairs(YourDiary.Sources.OutingItems(page, e)) do
                        local text = source.text:gsub("|", "||")
                        local font = source.authored and NoteHand(text) or FONT.secondary
                        Add({ text = text, font = font, height = Measure(font, text) + ENTRY.para,
                            chapterKey = source.key, action = source.action })
                    end
                end
            end
            if chapter or lateSittings then
                for _, detail in ipairs(details) do Add(detail) end
            end
            if addOutingDetails then addOutingDetails() end
            local places = not chapter and (e.kind == "day" and scope.places or e.places) or {}
            if #(places or {}) > 0 then Add({ height = ENTRY.ledger }) end
            for _, place in ipairs(places or {}) do
                local mapID = place.mapID or (place.dungeon and place.dungeon.seg.mapID)
                Add({ zone = place, mapID = mapID, entry = i, height = ENTRY.zone,
                    current = (page.mode == "full" and place.mapID ~= nil and place.mapID == page.fullMap)
                    or (page.mode == "run" and place.dungeon ~= nil and place.dungeon.visit ~= nil
                        and place.dungeon.visit.id == page.runVisit) })
            end
        end
    end
    return items, rubrics
end

-- A face at a rubric's end: the class circle on its dark edge, ringed in
-- rubric for a rival; its tooltip says who and what happened, and a click
-- opens their page.
local function Face(row)
    local face = CreateFrame("Button", nil, row)
    face:SetSize(FACES.size, FACES.size)
    face.ring = face:CreateTexture(nil, "ARTWORK", nil, 0)
    face.ring:SetSize(FACES.size + FACES.edge + FACES.ring, FACES.size + FACES.edge + FACES.ring)
    face.ring:SetPoint("CENTER")
    local R = Style.RUBRIC
    Style.Disc(face.ring, R[1], R[2], R[3], FACES.ringAlpha)
    face.edge = face:CreateTexture(nil, "ARTWORK", nil, 1)
    face.edge:SetSize(FACES.size + FACES.edge, FACES.size + FACES.edge)
    face.edge:SetPoint("CENTER")
    local S = Style.INK_STRONG
    Style.Disc(face.edge, S[1], S[2], S[3], 0.9)
    face.icon = face:CreateTexture(nil, "ARTWORK", nil, 2)
    face.icon:SetAllPoints()
    Style.Tooltip(face, function(self) return self.tip end, "ANCHOR_TOP")
    face:SetScript("OnClick", function(self) ToPerson(self.guid) end)
    return face
end

local function SetFace(face, f, e)
    local record = ns.history.characters[f.guid]
    face.guid = f.guid
    face.tip = Text.Face(f, e)
    if not Style.SetClassIcon(face.icon, record and record.class) then
        local INK = Style.INK
        face.icon:SetTexCoord(0, 1, 0, 1)
        Style.Disc(face.icon, INK[1], INK[2], INK[3], 0.6)
    end
    face.ring:SetShown(f.rival == true)
end

-- The chevrons either side of the level shown with the pad (SOLO): made
-- on a rubric's row the first time it shows one, so a book read with the
-- mouse never makes them. Each is a frame of two pen strokes, its point
-- outward: "<" before the paraph, ">" at the line's end.
local function Chevron(row, dir)
    local c = CreateFrame("Frame", nil, row)
    c:SetSize(SOLO.w, SOLO.h)
    c.dir = dir
    local S = Style.INK_STRONG
    local tip, back = dir == "LEFT" and 0 or SOLO.w, dir == "LEFT" and SOLO.w or 0
    -- (the nib a hair past the tip on the way in, as a hand makes a "<")
    Style.Stroke(c, "ARTWORK", back, 0, tip, SOLO.h / 2 + 0.3, S, 1, SOLO.thick)
    Style.Stroke(c, "ARTWORK", tip, SOLO.h / 2 - 0.3, back, SOLO.h, S, 1, SOLO.thick)
    c:Hide()
    return c
end

-- `shift` px further out than its place.
local function PlaceChevron(c, shift)
    local row = c:GetParent()
    c:ClearAllPoints()
    if c.dir == "LEFT" then
        c:SetPoint("CENTER", row.paraph, "CENTER", -SOLO.out - shift, 0)
    else
        c:SetPoint("RIGHT", row, "RIGHT", -2 + shift, 0)
    end
end

local function Nudging(c, elapsed)
    c.t = c.t + elapsed
    local p = math.min(c.t / SOLO.nudge, 1)
    PlaceChevron(c, SOLO.travel * math.sin(math.pi * p))
    if p >= 1 then c:SetScript("OnUpdate", nil) end
end

-- A D-pad press toward `dir` ("LEFT" / "RIGHT"): its chevron on the level
-- shown gives a little outward and back, live or faded (at an end it says
-- the press was heard, and that nothing lies that way).
local function NudgeChevron(dir)
    local page = YourDiary.page
    local at = page and page.rubrics and page.rubrics[page.open]
    local row = at and page.entries:RowOf(at)
    local c = row and row.chevrons and row.chevrons[dir]
    if not (c and c:IsShown()) then return end
    c.t = 0
    c:SetScript("OnUpdate", Nudging)
end

local function Chevrons(row, item)
    if not row.chevrons then
        row.chevrons = { LEFT = Chevron(row, "LEFT"), RIGHT = Chevron(row, "RIGHT") }
    end
    local left, right = row.chevrons.LEFT, row.chevrons.RIGHT
    for _, c in pairs(row.chevrons) do
        c:SetScript("OnUpdate", nil)
        PlaceChevron(c, 0)
    end
    left:SetAlpha(item.older and SOLO.alpha or SOLO.dead)
    right:SetAlpha(item.newer and SOLO.alpha or SOLO.dead)
    left.live, right.live = item.older == true, item.newer == true
    left:Show()
    right:Show()
end

local Marked

-- The ledger's dot leaders: as many LEDGER.dot as fit `room` px, by the
-- width of one measured once (on the page's own measure, at a run of
-- twenty for a true average). Nothing where the client gave no width yet:
-- it is measured again next time.
local function Dots(room)
    local page = YourDiary.page
    if not page.dotW then
        local m = page.measure
        m:SetFontObject(FONT.small)
        m:SetText(LEDGER.dot:rep(20))
        local w = (m:GetUnboundedStringWidth() or 0) / 20
        page.dotW = w > 0 and w or nil
    end
    if not page.dotW or room < page.dotW then return "" end
    return LEDGER.dot:rep(math.floor(room / page.dotW))
end

-- A zone's row as it stands (LEDGER.mark): under the mouse (`row.hot`)
-- its name darker and a pencil line under it; while its map is on the
-- right page, darker and the line in ink.
function Marked(row, item)
    local M = LEDGER.mark
    local current = item.current == true
    local on = current or row.hot == true
    local ink = on and Style.INK_STRONG or Style.INK
    row.zone:SetTextColor(ink[1], ink[2], ink[3], 1)
    if current then
        local S = Style.INK_STRONG
        row.underline:SetColorTexture(S[1], S[2], S[3], M.inkAlpha)
    else
        local G = M.colour
        row.underline:SetColorTexture(G[1], G[2], G[3], M.alpha)
    end
    row.underline:SetShown(on)
    -- Laid flat ("Flat paper only"), the line alone: no light on it.
    row.lip:SetShown(on and ns.Setting("flatSheets") ~= true)
end

-- The run going on now that `item` is the row of, where it has a map to
-- trace on (UI/Dungeon/Way.lua), or nil.
local function LiveRun(item)
    local visit = item.run or (item.zone and item.zone.dungeon and item.zone.dungeon.visit)
    local current = visit and ns.Instances.Current()
    if not (current and current.id == visit.id) then return nil end
    local floors = ns.Dungeons.Floors(visit.instanceID, ns.UI.DungeonPage.Wing(visit))
    return floors and #floors > 0 and visit or nil
end

-- What a click on a row of `item` does (the pad's A too, UI/Journey/Pad.lua):
-- the run being played lays out its map; a rubric opens its level, a
-- sitting's line that sitting, a run's line its page; a zone's row its
-- map. True where it did something.
local function OpenItem(item)
    if not item then return false end
    local live = LiveRun(item)
    if live then
        Style.PlaySound("pageTurn")
        ns.UI.OpenVisit(live.id, "journey")
    elseif item.reading then
        YourDiary.ToggleOrder()
    elseif item.action then
        if item.outingLink then YourDiary.FollowOutingLink(item.action) else item.action() end
    elseif item.placeLink then
        if not YourDiary.ReturnPlace() then YourDiary.FollowEarlierPlace() end
    elseif item.title then
        Style.PlaySound("pageTurn")
        YourDiary.OpenLevel(item.entry)
    elseif item.sitting or item.passage then
        Style.PlaySound("pageTurn")
        YourDiary.OpenPiece(item.entry, item.sitting or item.passage, item.passage ~= nil)
    elseif item.run then
        Style.PlaySound("pageTurn")
        YourDiary.OpenRun(item.run.id, item.entry)
    elseif item.bg then
        -- A battleground's line: its match's page, or the evening's overview
        -- (UI/Journey/Match.lua).
        Style.PlaySound("pageTurn")
        if item.match then
            YourDiary.OpenMatch(item.match.id, item.entry)
        else
            YourDiary.OpenMatches(item.bg.key, item.entry)
        end
    elseif item.zone and item.zone.dungeon and ns.JourneyRecap.HasRunPage(item.zone.dungeon.visit) then
        -- A run that earned a page opens it (UI/Journey/Run.lua); any
        -- other dungeon's row, its map as a zone's does.
        Style.PlaySound("pageTurn")
        YourDiary.OpenRun(item.zone.dungeon.visit.id, item.entry)
    elseif item.zone and item.mapID then
        Style.PlaySound("pageTurn")
        YourDiary.OpenFull(item.mapID, item.entry)
    else
        return false
    end
    return true
end

-- Whether a click on `item`'s row does something (OpenItem), asked
-- without doing it.
local function Opens(item)
    if not item then return false end
    if item.title or item.sitting or item.passage or item.run or item.bg or item.placeLink or item.reading
        or item.action then return true end
    return item.zone ~= nil and (item.mapID ~= nil or LiveRun(item) ~= nil)
end

local entryLinkTip

local function HideEntryLinkTip(row)
    ItemLinks.Hide(row)
    if entryLinkTip ~= row then return end
    entryLinkTip = nil
    if not GameTooltip.GetOwner or GameTooltip:GetOwner() == row then GameTooltip:Hide() end
end

local function EntryItemLink(link)
    return ItemLinks.Payload(link:match("^sditem:(.*)$"))
end

local function EntryQuestLink(row, link)
    local id = tonumber(link:match("^sdquest:(%d+)$"))
    if not id then return end
    for _, quest in ipairs(row.item and row.item.quests or {}) do
        if quest.id == id then return quest end
    end
end

local QUEST_TIP_TEXT_LIMIT = 500

local function SetQuestTip(quest)
    GameTooltip:SetText(quest.title, nil, nil, nil, 1, true)
    local page = YourDiary.page
    local owner = page and page.ctx and page.ctx.me or ns.ownGUID
    local brief = ns.Journey.QuestBrief(ns.Journey.For(owner), quest.id)
    if not brief then return end

    local objectives = brief.objectives or {}
    local overview = brief.summary or (#objectives == 0 and brief.description)
    if overview then
        GameTooltip:AddLine(Text.Cut(Text.Written(overview), QUEST_TIP_TEXT_LIMIT), 1, 1, 1, true)
    end
    if #objectives == 0 then return end
    if overview then GameTooltip:AddLine(" ") end
    GameTooltip:AddLine(L["Objectives"], 1, 0.82, 0, true)
    for _, objective in ipairs(objectives) do
        local words = objective.required and objective.required > 1
            and Fmt(L["%1$s (%2$d required)"], objective.text, objective.required) or objective.text
        GameTooltip:AddLine(Text.Written(words), 1, 1, 1, true)
    end
end

local function EntryEnemyLink(link)
    local id, kind, ref = link:match("^sdrunenemy:(%d+):(%a+):(%d+)$")
    local visitID, recordID = ns.JourneyID(tonumber(id)), ns.JourneyID(tonumber(ref))
    local visit = visitID and ns.history.instances[visitID]
    local page = YourDiary.page
    local owner = page and page.ctx and page.ctx.me
    if not (visit and recordID and owner and visit.me == owner) then return end
    if kind == "pull" then
        local pull = visit.pulls and visit.pulls[recordID]
        if pull and not pull.secret and ns.Instances.PullOutcome(pull) == "success"
            and type(pull.name) == "string" and pull.name ~= "" then
            return visit, pull.name, L["Killed on this run"], pull.stop
        end
    elseif kind == "death" then
        -- Removing another party member can compact the saved log.
        local death
        for _, row in ipairs(visit.deathLog or {}) do
            if row.guid == owner and row.deathID == recordID then
                if death then return end
                death = row
            end
        end
        local killer = death and death.killer
        if type(killer) == "table" and killer.source == "recap"
            and type(killer.name) == "string" and killer.name ~= "" then
            return visit, killer.name, L["Killed you here"], death.time
        end
    end
end

local function ShowEntryLinkTip(row, link, label)
    HideEntryLinkTip(row)
    if type(link) ~= "string" then return end
    local item = EntryItemLink(link)
    if item then
        return ItemLinks.Show(row, { payload = item, label = type(label) == "string" and Text.Written(label) })
    end
    local quest = EntryQuestLink(row, link)
    local visit, name, result, at = EntryEnemyLink(link)
    if quest then
        GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
        SetQuestTip(quest)
    elseif visit then
        GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
        GameTooltip:SetText(Text.Written(name))
        GameTooltip:AddLine(result, 1, 1, 1, true)
        if type(at) == "number" then GameTooltip:AddLine(ns.UI.Format.Clock(at)) end
    else
        local guid = link:match("^sdperson:(.+)$")
        if not guid then return end
        local full = ns.Characters.FullName(guid) or ns.Characters.Name(guid) or ""
        local person = ns.Diary.Get(guid)
        local list = person and { { full }, { Text.Written(person.relationship or L["In your diary"]), 1, 1, 1, true } }
            or ns.UI.PersonText.GlimpseTip(full)
        GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
        GameTooltip:SetText(unpack(list[1]))
        for i = 2, #list do GameTooltip:AddLine(unpack(list[i])) end
    end
    entryLinkTip = row
    GameTooltip:Show()
end

local function BuildEntryRow(list)
    local row = CreateFrame("Button", nil, list)

    row.noteCard = row:CreateTexture(nil, "BACKGROUND")
    local ink = Style.INK
    row.noteCard:SetColorTexture(ink[1], ink[2], ink[3], 0.13)
    row.noteRule = row:CreateTexture(nil, "ARTWORK")
    row.noteRule:SetPoint("TOPLEFT", ENTRY.indent + 1, -2)
    row.noteRule:SetWidth(1)
    row.noteRule:SetColorTexture(Style.GRAPHITE[1], Style.GRAPHITE[2], Style.GRAPHITE[3], 0.55)
    row.text = Style.Text(row, FONT.body)
    row.text:SetWidth(STORY_WIDTH)
    row.text:SetWordWrap(true)
    row.text:SetNonSpaceWrap(true)
    row.text:SetSpacing(ENTRY.leading)
    row.readingMark = row:CreateTexture(nil, "ARTWORK")
    row.readingMark:SetSize(2, 11)
    row.readingMark:SetColorTexture(unpack(Style.GRAPHITE))
    row.readingMark:Hide()
    if row.SetHyperlinksEnabled then row:SetHyperlinksEnabled(true) end
    row:SetScript("OnHyperlinkClick", function(self, link, label)
        if type(link) ~= "string" then return end
        local quest = EntryQuestLink(self, link)
        if quest then
            HideEntryLinkTip(self)
            YourDiary.MemoryHistory.OpenSubject(quest)
            return
        end
        local guid = link:match("^sdperson:(.+)$")
        if guid then ToPerson(guid); return end
        local visit = EntryEnemyLink(link)
        if visit and YourDiary.OpenRun(visit.id) then Style.PlaySound("pageTurn"); return end
        ShowEntryLinkTip(self, link, label)
    end)
    row:SetScript("OnHyperlinkEnter", ShowEntryLinkTip)
    row:SetScript("OnHyperlinkLeave", HideEntryLinkTip)
    row:SetScript("OnHide", HideEntryLinkTip)

    -- The rubric: paraph, red capitals, "so far", a red rule fading out to
    -- the faces.
    row.header = Style.Text(row, FONT.headingRubric)
    row.header:SetPoint("BOTTOMLEFT", ENTRY.indent, ENTRY.base)
    row.paraph = row:CreateTexture(nil, "ARTWORK")
    row.paraph:SetSize(ENTRY.paraph, ENTRY.paraph)
    row.paraph:SetRotation(math.pi / 4)
    row.paraph:SetPoint("CENTER", row.header, "LEFT", -ENTRY.indent / 2 - 1, 0)
    row.aside = Style.Text(row, FONT.small)
    row.aside:SetPoint("LEFT", row.header, "RIGHT", 7, 0)
    row.rule = row:CreateTexture(nil, "ARTWORK")
    row.rule:SetHeight(1)
    row.more = Style.Text(row, FONT.small)
    row.more:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row.more:SetJustifyH("RIGHT")
    row.faces = {}

    -- A zone in the ledger (LEDGER): its name in small type, dot leaders
    -- out to its time at the right in faded ink, and a dungeon's doorway
    -- in the margin.
    row.zone = Style.Text(row, FONT.small)
    row.zone:SetPoint("LEFT", ENTRY.indent, 0)
    row.zone:SetWordWrap(false)
    row.time = Style.Text(row, FONT.small)
    row.time:SetPoint("RIGHT", -LEDGER.right, 0)
    row.time:SetJustifyH("RIGHT")
    row.dots = Style.Text(row, FONT.small)
    row.dots:SetPoint("RIGHT", row.time, "LEFT", -LEDGER.gap, 0)
    row.dots:SetJustifyH("RIGHT")
    row.dots:SetWordWrap(false)
    row.dots:SetAlpha(LEDGER.dotAlpha)
    -- The doorway: the plates' arch, its body then its round head (y up
    -- here, down in DOOR). A run's line under a sitting has the same
    -- doorway, hung before its name further in (PlaceDoor).
    local D, A = LEDGER.door, Plate.DOOR
    local s, I = D.size, D.ink
    local body = row:CreateTexture(nil, "ARTWORK")
    body:SetSize(s * A.body.w, s * A.body.h)
    body:SetColorTexture(I[1], I[2], I[3], D.alpha)
    body.dy = -s * A.body.y
    local head = row:CreateTexture(nil, "ARTWORK")
    head:SetSize(s * A.head.size, s * A.head.size)
    head.dy = -s * A.head.y
    Style.Disc(head, I[1], I[2], I[3], D.alpha)
    row.door = { body, head }
    -- A battleground's line has a pennant where a run's has its doorway
    -- (BATTLE): a pole, and its flag in pieces narrowing to the point.
    local B = BATTLE
    row.pennant = {}
    local pole = row:CreateTexture(nil, "ARTWORK")
    pole:SetSize(B.pole, B.h)
    pole:SetColorTexture(I[1], I[2], I[3], D.alpha)
    pole.dx, pole.dy = 0, 0
    row.pennant[1] = pole
    for k = 1, B.pieces do
        local piece = row:CreateTexture(nil, "ARTWORK")
        local w = B.w * (1 - (k - 1) / B.pieces)
        piece:SetSize(w, B.flag / B.pieces + 0.3)
        piece:SetColorTexture(I[1], I[2], I[3], D.alpha)
        piece.dx = B.pole / 2 + w / 2
        piece.dy = B.h / 2 - (k - 0.5) * B.flag / B.pieces
        row.pennant[#row.pennant + 1] = piece
    end

    -- A sitting's "so far", and the tick in the margin at the sitting
    -- open (SITTINGS): the paraph's lozenge, smaller, in rubric.
    row.so = Style.Text(row, FONT.small)
    row.so:SetPoint("LEFT", row.zone, "RIGHT", SITTINGS.aside, 0)
    row.tick = row:CreateTexture(nil, "ARTWORK")
    row.tick:SetSize(SITTINGS.tick, SITTINGS.tick)
    row.tick:SetRotation(math.pi / 4)
    local R = Style.RUBRIC
    row.tick:SetColorTexture(R[1], R[2], R[3], 1)

    -- The reader's mark under a zone's name (LEDGER.mark): the pencil
    -- line, and the light on its groove's lower side.
    local M = LEDGER.mark
    row.underline = row:CreateTexture(nil, "ARTWORK")
    row.underline:SetHeight(M.width)
    row.underline:SetPoint("TOPLEFT", row.zone, "BOTTOMLEFT", 0, -M.under)
    row.lip = row:CreateTexture(nil, "ARTWORK")
    row.lip:SetHeight(1)
    row.lip:SetPoint("TOPLEFT", row.underline, "BOTTOMLEFT", 0, 0)
    row.lip:SetColorTexture(M.lip[1], M.lip[2], M.lip[3], M.lipAlpha)

    row:SetScript("OnClick", function(self) YourDiary.OpenItem(self.item) end)
    -- Under the mouse, a rubric's rule darkens: it opens its level. A
    -- zone's row that opens its map, a sitting's and a run's line are
    -- marked (LEDGER.mark).
    local function Hot(self, on)
        local item = self.item
        if item and (item.placeLink or item.passage or item.action) then
            self.actionLine:Show()
            return
        end
        if item and (item.sitting or item.run or item.bg) then
            self.hot = on
            Marked(self, item)
            return
        end
        if item and item.zone then
            self.hot = on and (item.mapID ~= nil or LiveRun(item) ~= nil)
            Marked(self, item)
            return
        end
        if not (item and item.title) then return end
        local R = Style.RUBRIC
        Style.Shade(self.rule, "HORIZONTAL", R[1], R[2], R[3], on and ENTRY.ruleHot or ENTRY.ruleAlpha, 0)
    end
    row:SetScript("OnEnter", function(self) Hot(self, true) end)
    row:SetScript("OnLeave", function(self) HideEntryLinkTip(self); Hot(self, false) end)
    row.actionLine = row:CreateTexture(nil, "ARTWORK")
    row.actionLine:SetHeight(1)
    row.actionLine:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
    row.actionLine:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], Style.HAIRLINE)
    return row
end

-- A battleground's pennant hung `at` px in from the row's left: its pole
-- centred there.
local function PlacePennant(row, at)
    for _, piece in ipairs(row.pennant) do
        piece:ClearAllPoints()
        piece:SetPoint("CENTER", row, "LEFT", at - BATTLE.w / 4 + piece.dx, piece.dy)
    end
end

-- The doorway hung `at` px in from the row's left, centred there.
local function PlaceDoor(row, at)
    for _, piece in ipairs(row.door) do
        piece:ClearAllPoints()
        piece:SetPoint("CENTER", row, "LEFT", at, piece.dy)
    end
end

local function MarkReadingRow(row, item, reading)
    row.readingMark:Hide()
    if not (reading and item and item.readingSources) then return end
    local mentioned
    for _, person in ipairs(item.readingPeople) do
        if person.guid == reading.guid then mentioned = true; break end
    end
    if not mentioned then return end
    for source in pairs(reading.records) do
        if item.readingSources[source] then
            row.readingMark:SetPoint("TOPLEFT", row, "TOPLEFT", ENTRY.indent - 6, -(item.topPad or 0) - 4)
            row.readingMark:Show()
            return
        end
    end
end

local function ShowMarginReading(page, reading)
    page.marginReading = reading
    for _, row in ipairs(page.entries.rows) do MarkReadingRow(row, row.item, reading) end
end

function YourDiary.HighlightMarginReading(strip, guid, moments, stories)
    local page = YourDiary.page
    if not page then return end
    local records = {}
    local function Add(value)
        local record = Text.Narrative.Source(value)
        if type(record) == "table" then records[record] = true end
    end
    for _, moment in ipairs(moments or {}) do
        Add(moment.session)
        Add(moment.mark)
        Add(moment.note)
        Add(moment.first)
    end
    for _, story in ipairs(stories or {}) do
        Add(story.record)
        Add(story.join)
    end
    ShowMarginReading(page, { strip = strip, guid = guid, records = records })
end

function YourDiary.ClearMarginReading(strip)
    local page = YourDiary.page
    local reading = page and page.marginReading
    if reading and reading.strip == strip then ShowMarginReading(page, nil) end
end

local function UpdateEntryRow(row, item)
    MarkReadingRow(row, item, YourDiary.page.marginReading)
    if row.inkWords ~= item.text or row.inkLinks ~= item.linked then HideEntryLinkTip(row) end
    row.inkWords = item.text
    row.inkLinks = item.linked
    if item.studyTexture and not row.studyArt then
        row.studyArt = row:CreateTexture(nil, "ARTWORK")
    end
    if row.studyArt then row.studyArt:SetShown(item.studyTexture ~= nil) end
    local isTitle, isZone = item.title ~= nil, item.zone ~= nil
    local isSitting, isRun, isBg = item.sitting ~= nil, item.run ~= nil, item.bg ~= nil
    -- (a battleground's line is set as a run's, its pennant for the door)
    local isSub = isSitting or isRun or isBg
    for _, piece in ipairs(row.pennant) do piece:SetShown(isBg) end
    if isBg then isRun = true end
    row.header:SetShown(isTitle)
    row.paraph:SetShown(isTitle)
    row.rule:SetShown(isTitle)
    row.aside:SetShown(isTitle)
    row.more:SetShown(false)
    row.noteRule:SetShown(not not item.note and not item.noteCard)
    row.noteCard:SetShown(not not item.noteCard)
    if item.storyCheck and not row.storyTick then
        row.storyTick = Style.Tick(row)
        row.storyTick:SetPoint("TOPLEFT", ENTRY.indent, -2)
    end
    if row.storyTick then
        row.storyTick:SetShown(not not item.storyCheck)
        row.storyTick:SetChecked(item.storyChecked == true)
    end
    row.text:SetShown(item.text ~= nil)
    row.zone:SetShown(isZone or isSub)
    row.time:SetShown(isZone)
    row.dots:SetShown(isZone)
    row.so:SetShown(isSitting and item.aside ~= nil)
    local marked = (item.routeKey or item.chapterKey) and item.current == true
    row.tick:SetShown((isSitting and item.chosen == true) or marked or false)
    for _, piece in ipairs(row.door) do piece:SetShown((isRun and not isBg) or (isZone and item.zone.dungeon ~= nil)) end
    row.underline:SetShown(false)
    row.lip:SetShown(false)
    row.actionLine:SetShown(false)
    if not (isSub or (isZone and (item.mapID or LiveRun(item)))) then row.hot = nil end
    for _, face in ipairs(row.faces) do face:Hide() end
    if row.chevrons then
        row.chevrons.LEFT:Hide()
        row.chevrons.RIGHT:Hide()
    end
    if marked then
        row.tick:ClearAllPoints()
        row.tick:SetPoint("TOPLEFT", row, "TOPLEFT", ENTRY.indent - SITTINGS.tickX, -5)
    end
    -- A ledger's name lines up with the prose; a sitting's and a run's
    -- hang further in under the rubric (SITTINGS).
    if isZone or isSub then
        local x = ENTRY.indent
        if isSub then x = x + SITTINGS.indent + (isRun and SITTINGS.run or 0) end
        row.zone:ClearAllPoints()
        row.zone:SetPoint("LEFT", x, 0)
        if isRun or isZone then PlaceDoor(row, isRun and x - SITTINGS.tickX or ENTRY.indent / 2 - 1) end
        if isBg then PlacePennant(row, x - SITTINGS.tickX) end
        if isSitting then
            row.tick:ClearAllPoints()
            row.tick:SetPoint("CENTER", row, "LEFT", x - SITTINGS.tickX, 0)
        end
    end

    if isSub then
        -- A sitting's date in body type, a run's name in small; "so far"
        -- beside the one being played; cut short at the row's end.
        row.zone:SetFontObject(isSitting and FONT.body or FONT.small)
        row.zone:SetWidth(0)
        row.zone:SetText(item.label)
        row.so:SetText(item.aside or "")
        local x = ENTRY.indent + SITTINGS.indent + (isRun and SITTINGS.run or 0)
        local most = LEFT_W - SCROLLBAR_WIDTH - 2 - x - LEDGER.right
        if isSitting and item.aside then
            most = most - SITTINGS.aside - (row.so:GetUnboundedStringWidth() or 0)
        end
        local nameW = row.zone:GetUnboundedStringWidth() or 0
        if nameW > most then
            row.zone:SetWidth(most)
            nameW = most
        end
        row.underline:SetWidth(math.max(1, nameW))
        row.lip:SetWidth(math.max(1, nameW))
        Marked(row, item)
        return
    end

    if isTitle then
        -- A closed rubric's words sit lower in its shorter row.
        row.header:SetPoint("BOTTOMLEFT", ENTRY.indent, item.open and ENTRY.base or ENTRY.closedBase)
        row.header:SetText(item.title)
        local paraph = PARAPHS[item.paraph % 2 == 1 and 1 or 2]
        row.paraph:SetColorTexture(paraph[1], paraph[2], paraph[3], 1)
        row.aside:SetText(item.aside or "")
        local R = Style.RUBRIC
        Style.Shade(row.rule, "HORIZONTAL", R[1], R[2], R[3], ENTRY.ruleAlpha, 0)

        -- The faces, from the right: "+n" past the most, then the circles
        -- in the order met; the rule runs out to the first of them.
        local faces = item.faces or {}
        local shown = math.min(#faces, FACES.most)
        -- (the pad's level shown: its chevrons, the faces in from the end)
        local edge = -2
        if item.solo then
            Chevrons(row, item)
            edge = -2 - SOLO.reserve
        end
        local to, point, x = row, "RIGHT", edge
        row.more:ClearAllPoints()
        row.more:SetPoint("RIGHT", row, "RIGHT", edge, 0)
        if #faces > FACES.most then
            row.more:SetText("+" .. (#faces - FACES.most))
            row.more:Show()
            to, point, x = row.more, "LEFT", -FACES.gap
        end
        for k = shown, 1, -1 do
            local face = row.faces[k] or Face(row)
            row.faces[k] = face
            SetFace(face, faces[k], item.e)
            face:ClearAllPoints()
            face:SetPoint("RIGHT", to, point, x, 0)
            face:Show()
            to, point, x = face, "LEFT", -FACES.gap
        end
        row.rule:ClearAllPoints()
        row.rule:SetPoint("LEFT", row.aside, "RIGHT", ENTRY.rule, 0)
        row.rule:SetPoint("RIGHT", to, point, to == row and edge or -ENTRY.rule, 0)
    elseif isZone then
        local place = item.zone
        row.zone:SetFontObject(FONT.small)
        row.zone:SetWidth(0)
        row.zone:SetText(place.dungeon and (place.name or L["An instance"]) or Text.ZoneName(place))
        row.time:SetText((place.seconds or 0) >= 60 and Text.LedgerTime(place.seconds) or "")
        -- The name never crowds out the leaders: past its share of the row
        -- it is cut short (the client adds the ellipsis).
        local rowW = LEFT_W - SCROLLBAR_WIDTH - 2
        local nameW = row.zone:GetUnboundedStringWidth() or 0
        local most = math.floor(LEDGER.nameMax * (rowW - ENTRY.indent))
        if nameW > most then
            row.zone:SetWidth(most)
            nameW = most
        end
        local timeW = row.time:GetUnboundedStringWidth() or 0
        row.dots:SetText(Dots(rowW - ENTRY.indent - nameW - timeW - LEDGER.right - 2 * LEDGER.gap))
        -- The mark under the name, as long as the name.
        row.underline:SetWidth(math.max(1, nameW))
        row.lip:SetWidth(math.max(1, nameW))
        Marked(row, item)
    elseif item.text then
        local pad = item.noteCard and NOTE_CARD_PAD or 0
        local inset = item.note and NOTE_INSET or item.storyCheck and STORY_CHECK_INSET or 0
        local top = item.topPad or 0
        if item.studyTexture then
            local art = item.study.kind == "context" and STUDY_PANORAMA or STUDY_ART
            row.studyArt:ClearAllPoints()
            row.studyArt:SetPoint("TOPLEFT", row, "TOPLEFT", ENTRY.indent, -top)
            row.studyArt:SetTexture(item.studyTexture)
            row.studyArt:SetSize(STORY_WIDTH, art.height)
            row.studyArt:SetTexCoord(0, 1, art.top, art.bottom)
            row.studyArt:SetAlpha(art.alpha)
            top = top + art.height + STUDY_ART_GAP
        end
        row.text:SetPoint("TOPLEFT", ENTRY.indent + inset + pad, -top - pad)
        row.text:SetWidth(STORY_WIDTH - inset - 2 * pad)
        row.text:SetFontObject(item.font or FONT.body)
        row.text:SetText(item.linked or item.text)
        if item.noteCard then
            row.noteCard:ClearAllPoints()
            row.noteCard:SetPoint("TOPLEFT", row, "TOPLEFT", ENTRY.indent + inset, -top)
            row.noteCard:SetPoint("BOTTOMRIGHT", row.text, "BOTTOMRIGHT", pad, -pad)
        end
        if item.note then row.noteRule:SetHeight(math.max(1, row.text:GetStringHeight() - 3)) end
        if item.placeLink or item.passage or item.action then
            local width = math.min(row.text:GetUnboundedStringWidth() or 0, row.text:GetWidth())
            row.actionLine:SetWidth(math.max(1, width))
            row.actionLine:Show()
        end
    end
end

YourDiary.FillHeader, YourDiary.ToPerson, YourDiary.EntryItems = FillHeader, ToPerson, EntryItems
YourDiary.BuildEntryRow, YourDiary.UpdateEntryRow = BuildEntryRow, UpdateEntryRow
YourDiary.PiecesOf, YourDiary.OpenPieceOf = PiecesOf, OpenPieceOf
YourDiary.ChapterTitle, YourDiary.ChapterLabel, YourDiary.ChapterIndex = ChapterTitle, ChapterLabel, ChapterIndex
YourDiary.Solo, YourDiary.OpenItem, YourDiary.Opens, YourDiary.NudgeChevron = Solo, OpenItem, Opens, NudgeChevron
