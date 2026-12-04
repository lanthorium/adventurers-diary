-- A loose card over the upgrade it was opened from. Follow its trade and
-- replacement, or the two outings a piece of gear connects.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Upgrades, Style = ns.Upgrades, ns.Style
local J, Pad, Format = ns.UI.Journal, ns.UI.Pad, ns.UI.Format
local Diary = ns.UI.YourDiary
local Font = Style.FONT

local Story = { label = L["Item story"] }
Upgrades.Story = Story
local Memories = ns.JournalMemories

local WIDTH, INSET, GAP = 420, 26, 12
local RECENT_WEAR = 128
local view, paper

local function SameBook(j, owner)
    return j == view.journey and owner == view.owner and ns.db == view.book
        and ns.wipeGeneration == view.generation
end

local function Solo(rec)
    rec = rec and (rec.customOf or rec)
    if not (rec and rec.soloOrigin == true and rec.from ~= "trade" and type(rec.found) == "number"
        and type(rec.t) == "number" and rec.found < rec.t) then return end
    local visible = ns.Custom.Read(rec)
    if not visible then return end
    local found, from = Diary.OutingAt(rec.found)
    local worn, to = Diary.OutingAt(rec.t)
    if found and worn and (found ~= worn or from ~= to) then
        return { item = rec, name = Upgrades.Name(visible), found = found, from = from, worn = worn, to = to }
    end
end
Story.OutingOrigin = Solo

-- The item sheet can describe a past receipt even if the diary can no
-- longer recognise its copy in the player's gear. The native tooltip
-- uses these same words only after it can identify the item on screen.
function Upgrades.ProvenanceLine(source)
    if not (source and type(source.title) == "string" and source.title ~= "") then return end
    if source.kind == "quest" then
        return Fmt(source.inferred and L["Likely a reward for “%s”."] or L["You received it for “%s”."], source.title)
    end
    if source.boss then
        return Fmt(source.won and L["You won it after %s fell."] or L["You looted it after %s fell."], source.boss)
    end
    local place = source.kind == "dungeon" and ns.DungeonIn(source.instanceID, source.title)
        or ns.ZoneIn(source.mapID, source.title)
    if source.inferred then
        return Fmt(L["The diary noted one %1$s on %2$s.##zone"], place, Format.DayMonth(source.time, ns.Now()))
    end
    if source.kind == "loot" then return Fmt(L["You had it %s.##zone"], place) end
    return Fmt(source.won and L["You won it %s.##zone"] or L["You looted it %s.##zone"], place)
end

local function Acquired(journey, rec)
    local outing = Solo(rec)
    local source = Upgrades.Provenance and Upgrades.Provenance(journey, rec)
    if not Upgrades.ProvenanceLine(source) then return outing end
    local story = outing or { item = rec, name = Upgrades.Name(rec) or Story.label }
    story.source = source
    return story
end

local function Origin(journey, rec, old)
    if old or rec.from == "trade" then
        return Upgrades.TradeStory(journey, rec, old)
    end
    if rec.kind == "enchant" and rec.itemGUID then
        for _, earlier in ipairs(Upgrades.List(journey)) do
            if earlier.itemGUID == rec.itemGUID and earlier.t <= rec.t then
                local story = earlier.from == "trade" and Upgrades.TradeStory(journey, earlier) or Acquired(journey, earlier)
                if story then return story end
            end
        end
    end
    return Acquired(journey, rec)
end

local function Resolve(rec, old, detail, firstWear)
    local journey = ns.Journey.Mine()
    if not (journey and rec) then return end
    if firstWear then
        if Upgrades.LegacyRecord(journey, rec) then
            return { item = rec, name = Upgrades.Name(rec) or Story.label, firstWear = true }
        end
        return
    end
    if detail then return Upgrades.ItemStory(journey, rec, old) end
    return Origin(journey, rec, old) or Upgrades.ItemStory(journey, rec, old) or Upgrades.TradeStory(journey, rec, old)
end

local function Matches(story, rec)
    local item = story and (story.item or story.gift)
    return item and (item.customOf or item) == (rec.customOf or rec)
end

function Story.Has(rec, exact)
    if exact then
        return Matches(Resolve(rec), rec) or Matches(Resolve(rec, nil, true), rec)
            or Matches(Resolve(rec, nil, nil, true), rec)
    end
    return Resolve(rec) ~= nil or Resolve(rec, true) ~= nil or Resolve(rec, nil, nil, true) ~= nil
end

function Story.Action(list, exact)
    for _, item in ipairs(list) do
        if Story.Has(item.upgrade or item.rec or item, exact) then
            return { label = Story.label, hint = L["Click to read the item's story."],
                press = function() return Story.Open(list, exact) end }
        end
    end
end

local function OutingKey(rec, endpoint)
    return "gear:" .. tostring(rec.key or rec.t) .. ":" .. endpoint
end

local function Follow(rec, endpoint)
    if not Solo(rec) then return end
    local time = endpoint == "found" and rec.found or rec.t
    if not Diary.OpenOutingAt(time) then return end
    local key = OutingKey(rec, endpoint)
    local page = Diary.page
    for i, item in ipairs(page.items) do
        if item.outingLink == key then page.entries:Reveal(i); break end
    end
    local scope = Pad.Top()
    if scope and scope.key == "yourdiary" and scope.focus then scope.focus:Focus(key, "left") end
end

-- Each end of a proven story is a link in that outing's own entry, even
-- when neither outfit nor acquisition opened the lead passage.
local function OutingLinks(entry, rows)
    local function Keep(k, rec, endpoint, target, words)
        rows[k] = rows[k] or {}
        rows[k][#rows[k] + 1] = {
            key = OutingKey(rec, endpoint), text = words, action = function() Follow(rec, target) end,
        }
    end
    for _, rec in ipairs(Upgrades.List(ns.Journey.Mine())) do
        if rec.soloOrigin and ((rec.found and rec.found >= entry.from and rec.found < entry.to)
            or (rec.t >= entry.from and rec.t < entry.to)) then
            local story = Solo(rec)
            local name = story and story.name
            if story and name then
                if story.found == entry then
                    Keep(story.from, rec, "found", "worn", Fmt(L["See when you wore %s"], name))
                end
                if story.worn == entry then
                    Keep(story.to, rec, "worn", "found", Fmt(L["See when %s reached your bags"], name))
                end
            end
        end
    end
end
Diary.RegisterOutingLinks(OutingLinks)

local function Close(quiet)
    if not (view and view:IsShown()) then return false end
    view:Hide(quiet)
    view.stories, view.sourcePerson, view.journey, view.recallCandidate = nil, nil, nil, nil
    view.owner, view.book, view.generation = nil, nil, nil
    Pad.Refresh()
    return true
end

local function Text(frame, font)
    local field = Style.Text(frame, font)
    field:SetWidth(WIDTH - 2 * INSET)
    field:SetWordWrap(true)
    return field
end

-- Position prose by its measured wrapped height, then fit the paper
-- around both it and the links.
local function Current()
    local source = view.stories and view.stories[view.index]
    return source and Resolve(source.record, source.old, source.detail, source.firstWear)
end

local function CopyRecord(story)
    local journey = ns.Journey.Mine()
    local rec = story and (story.item or story.gift)
    if not ns.dbReadOnly and Upgrades.LegacyRecord(journey, rec) then return rec, journey end
end

local function Annotation(story)
    local j = ns.Journey.Mine()
    local rec = story and (story.item or story.gift)
    rec = rec and (rec.customOf or rec)
    local ref = rec and Memories.ItemRef(rec.itemGUID)
    if not (ref and j and ns.Custom.Read(rec)) or type(rec.t) ~= "number" then return end
    local present
    if story.work then
        present = Upgrades.HasStoryCopy(j, ref)
    else
        for _, item in ipairs(Upgrades.List(j)) do
            if item == rec then present = true; break end
        end
    end
    if not present then return end
    local entry = Diary.OutingAt(rec.t)
    return ref, entry and entry.day or ns.DayStart(rec.t)
end

local function Checkpoints(j, story, rec)
    local checkpoints = {}
    local function Add(key, at, words, record)
        if type(at) == "number" then
            checkpoints[#checkpoints + 1] = { key = key, at = at, words = words, record = record }
        end
    end
    if story.work then
        local work = story.work
        Add("made", work.t, work.kind == "enchant" and L["You enchanted it."] or L["You made it."], work)
        if work.wear then Add("worn", work.wear.t, L["You first wore it."]) end
        local recipient = story.person and ns.Characters.FullName(story.person)
        if story.trade and recipient then
            Add("traded", story.trade.time,
                Fmt(story.oneWayTrade and L["You gave it to %s."] or L["You traded it to %s."], recipient))
        end
        local sight = story.seenWearing
        if sight and recipient then
            Add("seenWearing", sight.t, Fmt(sight.certainty == "exact" and L["You saw %s wearing it."]
                or L["You saw %s wearing similar gear."], recipient))
        end
    else
        if rec.tradeId and story.trade and story.trade.context and story.trade.context.tradeId == rec.tradeId then
            Add("received", story.trade.time, L["You received this in a trade."], story.trade)
        elseif story.source and not story.source.inferred then
            Add("found", story.source.time, Upgrades.ProvenanceLine(story.source))
        elseif rec.soloOrigin == true and rec.found then
            Add("found", rec.found, L["It was in your bags."])
        end
        if rec.kind ~= "enchant" then Add("worn", rec.t, L["You first wore it."], rec) end
    end
    local exact = j.gearStories and j.gearStories[rec.itemGUID]
    local boss = exact and exact.boss
    local victory = Upgrades.BossWords(boss)
    if victory then Add("victory", boss.t, victory) end
    if story.replacement and ns.Custom.Read(story.replacement) then
        Add("replaced", story.replacement.t, L["You replaced it."])
    end
    return checkpoints
end

local function Related(source)
    local j = ns.Journey.Mine()
    local story = source and Resolve(source.record, source.old, source.detail, source.firstWear)
    if not (story and j) then return end
    local rec = story.item or story.gift
    local visible = rec and ns.Custom.Read(rec)
    if not (visible and rec.itemGUID) then return end
    if story.item and not story.work then
        local saved = false
        for _, item in ipairs(Upgrades.List(j)) do
            if item == rec then saved = true; break end
        end
        if not saved then return end
    end
    return Diary.MemoryHistory.Item(Upgrades.Name(visible), Checkpoints(j, story, rec))
end

local function LiveRef(owner, record)
    local ref = record and ns.History.RefFor(owner, record)
    local row = ref and ns.History.Resolve(owner, ref)
    if row and row.record == record and not row.hidden and not row.test then return ref end
end

local function RecallReason(point, story)
    if point.key == "found" then
        local source = story.source
        if source and (source.kind == "quest" or source.won) then return "received" end
        return source and source.boss and "found" or "had"
    end
    if point.key == "received" or point.key == "worn"
        or (point.key == "made" and story.work and story.work.kind == "craft") then return point.key end
end

local function FindRecall(story)
    local source = view.stories and view.stories[view.index]
    local j, owner = ns.Journey.Mine(), ns.ownGUID
    if not (source and j and owner and SameBook(j, owner)) or j.test or view.readingTrade then return end
    story = story or Current()
    local rec = story and (story.item or story.gift)
    rec = rec and (rec.customOf or rec)
    local origin = source.record.customOf or source.record
    local ref = LiveRef(owner, rec)
    if not ref or not LiveRef(owner, origin) or type(origin.t) ~= "number" then return end
    local visible = ns.Custom.Read(rec)
    local _, itemID = Upgrades.Key(visible and visible.link)
    itemID = itemID or ns.JourneyID(visible and visible.itemID)
    if not itemID then return end
    local _, recordedID = Upgrades.Key(rec.link)
    if itemID ~= (recordedID or ns.JourneyID(rec.itemID)) then return end
    local checkpoints = {}
    local function Keep(reason, at, from, copy, evidence)
        checkpoints[#checkpoints + 1] = { reason = reason, at = at, key = from,
            itemID = itemID, itemGUID = copy, ref = evidence }
    end
    for _, point in ipairs(Checkpoints(j, story, rec)) do
        local reason = RecallReason(point, story)
        if reason then
            local evidence = LiveRef(owner, point.record)
            if not point.record or evidence then
                Keep(reason, point.at, ref .. ":" .. reason, rec.itemGUID, evidence)
            end
        end
    end
    local index = Diary.RecallIndex()
    if not index then return end
    local context = { owner = owner, at = origin.t, itemID = itemID,
        itemGUID = rec.itemGUID, checkpoints = checkpoints }
    -- Older equipment entries can describe an item type without acquiring
    -- a physical identity. Start at the most recent wear before this card.
    for _, record in ipairs(ns.Journey.Range(j, "upgrades", 0, origin.t, RECENT_WEAR)) do
        local _, id = Upgrades.Key(record.link)
        local visible = id == itemID and ns.Custom.Read(record)
        local _, visibleID = Upgrades.Key(visible and visible.link)
        if visibleID == id and id == itemID and visible.t == record.t and visible.kind ~= "enchant" then
            local evidence = LiveRef(owner, record)
            if evidence then Keep("worn", record.t, evidence .. ":worn", record.itemGUID, evidence) end
        end
    end
    return ns.DiaryRecall.Item(index, context)
end

local function Draw()
    local story = Current()
    if not story then Close(); return end
    if not story.trade then view.readingTrade = false end
    local y = INSET
    local function Put(field, words, gap)
        field:ClearAllPoints()
        field:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", INSET, -y)
        field:SetText(words)
        field:Show()
        y = y + math.ceil(field:GetStringHeight() or 0) + gap
    end
    local function Link(button, words)
        button:SetShown(words ~= nil)
        if not words then return end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", view.sheet, "TOPLEFT", INSET, -y)
        button:SetText(words)
        if button == view.recall then
            local w = math.min(math.ceil(button.label:GetUnboundedStringWidth()), WIDTH - 2 * INSET - 2)
            button.label:SetWidth(w)
            button:SetWidth(w + 2)
            button:SetHeight(math.max(18, math.ceil(button.label:GetStringHeight()) + 2))
        end
        y = y + button:GetHeight() + 6
    end

    local title, lines
    if story.words then title, lines = story.words(story)
    elseif story.source then
        local source, now = story.source, ns.Now()
        title, lines = story.name, { Upgrades.ProvenanceLine(source) }
        if not source.inferred and ns.DayStart(source.time) ~= ns.DayStart(story.item.t) then
            lines[#lines + 1] = Fmt(L["You had it by %s."], Format.DayMonth(source.time, now))
        end
        local wear = source.inferred and source.kind == "loot" and L["You first wore one on %s."] or L["You first wore it on %s."]
        lines[#lines + 1] = Fmt(wear, Format.DayMonth(story.item.t, now))
    elseif story.firstWear then
        title, lines = story.name, { Fmt(L["You first wore it on %s."], Format.DayMonth(story.item.t, ns.Now())) }
    elseif story.item then title, lines = Upgrades.OutingWords(story, ns.Now())
    else title, lines = Upgrades.StoryWords(story) end
    view.sourcePerson = story.person or Upgrades.Trader(story.gift)
    Put(view.title, title, GAP + 4)
    if view.readingTrade then
        local row = story.trade
        local when = Format.At(row.time, ns.Now())
        local where = ns.UI.TimelineText.Place(row)
        if where then when = Fmt(L["%1$s %2$s##encounter and place"], when, where) end
        local _, trade = ns.UI.DescribeItem({ kind = "row", row = row, time = row.time }, view.sourcePerson)
        Put(view.prose[1], when, 5)
        Put(view.prose[2], Style.Inkify(trade or ""), GAP)
        for i = 3, #view.prose do view.prose[i]:Hide() end
    else
        for i = #view.prose + 1, #lines do view.prose[i] = Text(view.sheet, Font.body) end
        for i, field in ipairs(view.prose) do
            if lines[i] then Put(field, lines[i], GAP) else field:Hide() end
        end
    end
    Link(view.trade, view.readingTrade and L["Back to the item"] or story.trade and L["Read the trade"] or nil)
    Link(view.person, J.Route(view.sourcePerson) and L["See their story"] or nil)
    local source = view.stories[view.index]
    local related = Related(source)
    local pages = not view.readingTrade and related and #related.rows > 1
    local recall = FindRecall(story)
    local recallAt = recall and recall.at
    view.recallCandidate = recall
    Link(view.recall, recall and Diary.MemoryHistory.RecallWords(recall, ns.Now()))
    Link(view.hideRecall, recall and not ns.dbReadOnly and L["Hide suggestion"] or nil)
    Link(view.history, pages and L["Related pages"] or nil)
    local rec = story.item
    Link(view.found, not pages and story.found and (not recallAt or recallAt ~= rec.found)
        and L["Read the earlier outing"] or nil)
    Link(view.worn, not pages and story.worn and (not recallAt or recallAt ~= rec.t)
        and L["Read the outing when you wore it"] or nil)
    local ref = not view.readingTrade and Annotation(story)
    local note = ref and Memories.GetItemNote(ns.ownGUID, ref)
    if note then
        Put(view.noteText, note.note:gsub("|", "||"), GAP)
    else
        view.noteText:Hide()
    end
    Link(view.note, ref and (note and L["Edit item note"] or L["Write an item note"]) or nil)
    local rec, journey
    if not view.readingTrade then rec, journey = CopyRecord(story) end
    Link(view.copy, rec and (rec.confirmedCopy and L["Remove manual link"]
        or Upgrades.LinkableCopy(journey, rec) and L["Link equipped copy"]) or nil)
    local current, following = view.stories[view.index], view.stories[view.index % #view.stories + 1]
    local nextLabel = current.record == following.record and current.old == following.old
        and L["More about this item"] or L["Next item"]
    Link(view.nextItem, not view.readingTrade and #view.stories > 1 and nextLabel or nil)
    Link(view.back, L["Put the card away"])
    paper.Reshape(WIDTH, y + INSET - 6)
    paper.Fall("item-story:" .. tostring((story.item or story.gift).t))
    paper.Lay()
end

local function FollowRecall()
    local recall = view.recallCandidate
    if not recall then return end
    local stories, index, journey = view.stories, view.index, view.journey
    local owner, book, generation = ns.ownGUID, ns.db, ns.wipeGeneration
    local function Resume()
        if owner ~= ns.ownGUID or book ~= ns.db or generation ~= ns.wipeGeneration
            or journey ~= ns.Journey.Mine() or not ns.UI.JournalShowing("journey") then return end
        local origin = stories[index].record
        if not LiveRef(owner, origin.customOf or origin) then return end
        view.stories, view.index, view.journey, view.readingTrade = stories, index, journey, false
        view.owner, view.book, view.generation = owner, book, generation
        view:Show()
        Draw()
        Pad.Refresh()
        local scope = Pad.Scope("item-story")
        if scope and scope.focus then scope.focus:Focus("recall", "story") end
    end
    if Diary.MemoryHistory.FollowRecall(recall, FindRecall, L["Back to the item"], Resume) then
        Close(true)
    else
        Draw()
        Pad.Refresh()
    end
end

local function ToggleTrade()
    local story = Current()
    view.readingTrade = story and story.trade and not view.readingTrade or false
    Draw()
    Pad.Refresh()
end

local function ToggleCopy()
    local rec, journey = CopyRecord(Current())
    if not rec then return end
    if rec.confirmedCopy then
        Upgrades.UnlinkLegacyCopy(journey, rec)
        Draw()
        Pad.Refresh()
        return
    end
    local guid = Upgrades.LinkableCopy(journey, rec)
    if not guid then Draw(); Pad.Refresh(); return end
    ns.UI.Dialog.Confirm(L["Is this the same copy you wore then? Link it to show this story in its tooltip."], function()
        if not view:IsShown() or CopyRecord(Current()) ~= rec then return end
        if not Upgrades.LinkLegacyCopy(journey, rec, guid) then
            ns.Print(L["Couldn’t link the equipped copy. Check which item you’re wearing and try again."])
        end
        Draw()
        Pad.Refresh()
    end, L["Link copy"])
end

local function Build(page)
    view, paper = ns.UI.LooseSheet(page.parent, WIDTH, 220, { straight = true, level = 44 })
    local sheet = view.sheet
    view.title = Text(sheet, Font.page)
    view.prose = { Text(sheet, Font.body), Text(sheet, Font.body), Text(sheet, Font.body) }
    view.trade = Style.Link(sheet, Font.body, ToggleTrade)
    view.person = Style.Link(sheet, Font.body, function()
        local person = view.sourcePerson
        if J.Route(person) then
            Close(true)
            ns.UI.YourDiary.ToPerson(person)
        end
    end)
    local function Outing(endpoint)
        local story = Current()
        if story and story.item then
            Close(true)
            Follow(story.item, endpoint)
        end
    end
    view.found = Style.Link(sheet, Font.body, function() Outing("found") end)
    view.worn = Style.Link(sheet, Font.body, function() Outing("worn") end)
    view.recall = Style.Link(sheet, Font.body, FollowRecall)
    view.recall.label:SetWordWrap(true)
    view.hideRecall = Style.Link(sheet, Font.body, function()
        if view.recallCandidate then
            Diary.MemoryHistory.HideRecall(view.recallCandidate, FindRecall)
            Draw()
            Pad.Refresh()
        end
    end)
    view.history = Style.Link(sheet, Font.body, function()
        local source = view.stories and view.stories[view.index]
        if source then Diary.MemoryHistory.Open(function() return Related(source) end, function() Close(true) end) end
    end)
    view.noteText = Text(sheet, Font.noteWritten)
    view.note = Style.Link(sheet, Font.body, function()
        local ref, day = Annotation(Current())
        if not ref then return end
        local function Exact()
            return view:IsShown() and not view.readingTrade and Annotation(Current()) == ref
        end
        Diary.WriteItemNote(ns.ownGUID, day, ref, Exact, function()
            if Exact() then Draw(); Pad.Refresh() end
        end)
    end)
    view.copy = Style.Link(sheet, Font.body, ToggleCopy)
    view.nextItem = Style.Link(sheet, Font.body, function()
        view.index = view.index % #view.stories + 1
        Draw()
        Pad.Refresh()
    end)
    view.back = Style.Link(sheet, Font.body, function() Close() end)
    view.onPutAway = function(button) if button == "LeftButton" then Close() end end
    page.parent:HookScript("OnHide", function() Close(true) end)
    J.journal:HookScript("OnHide", function() Close(true) end)
    view:Hide(true)
end

-- A merged tunic can cover multiple items. Keep every known story a click
-- away and show a traded replacement's story separately from its old item.
function Story.Open(list, exact)
    local page = ns.UI.YourDiary.page
    if not (page and ns.UI.JournalShowing("journey")) then return end
    local stories, seen = {}, {}
    local function Keep(rec, old, detail, firstWear)
        local story = Resolve(rec, old, detail, firstWear)
        local item = story and (story.item or story.gift)
        if not item or seen[item] or (exact and not Matches(story, rec)) then return end
        seen[item] = true
        stories[#stories + 1] = { record = rec, old = old, detail = detail, firstWear = firstWear }
    end
    for _, item in ipairs(list) do
        local rec = item.upgrade or item.rec or item
        Keep(rec)
        Keep(rec, nil, true)
        if not exact then
            Keep(rec, true)
            Keep(rec, true, true)
        end
        Keep(rec, nil, nil, true)
    end
    if #stories == 0 then return end
    if not view then Build(page) end
    GameTooltip:Hide()
    view.stories, view.index, view.readingTrade, view.journey = stories, 1, false, ns.Journey.Mine()
    view.owner, view.book, view.generation = ns.ownGUID, ns.db, ns.wipeGeneration
    Draw()
    view:Show()
    Pad.Refresh()
    return true
end

function Story.View()
    return view
end

ns.On("SD_DIARY_CHANGED", function()
    if view and view:IsShown() then
        if SameBook(ns.Journey.Mine(), ns.ownGUID) then
            Draw()
            Pad.Refresh()
        else
            Close(true)
        end
    end
end)

ns.On("PLAYER_EQUIPMENT_CHANGED", function()
    if view and view:IsShown() then
        Draw()
        Pad.Refresh()
    end
end)

local scope = {
    layer = 34,
    host = function() return J.journal end,
    active = function() return view and view:IsShown() and ns.UI.JournalShowing("journey") end,
}

function scope.build(focus)
    focus:Group("story", { mode = "list" })
    for _, key in ipairs({ "trade", "person", "recall", "hideRecall", "history", "found", "worn", "note", "copy", "nextItem", "back" }) do
        local link = view[key]
        if link:IsShown() then focus:Add("story", { key = key, frame = link, words = link.label }) end
    end
end

function scope.back()
    if view.readingTrade then ToggleTrade(); return true end
    return Close()
end

function scope.legend()
    local at = scope.focus and scope.focus:Current()
    local away = view.readingTrade and L["Back to the item"] or L["Put the card away"]
    local action = at and (at.key == "recall" and L["Read earlier entry"] or at.frame:GetText())
    return action and { { "PAD1", action, main = true }, { "PAD2", away } } or { { "PAD2", away } }
end

Pad.RegisterScope("item-story", scope)
