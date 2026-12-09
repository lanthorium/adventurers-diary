-- Notes and keepsakes are offered with the day or place being read. The
-- journal's existing left-page list handles clicks and controller focus.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Memories = ns.JournalMemories
local YourDiary = ns.UI.YourDiary

local function Refresh()
    ns.UI.RefreshJourneyPage(false)
end

local NOTE = "ADVENTURERS_DIARY_JOURNEY_NOTE"
local function EditBox(dialog) return dialog.EditBox or dialog.editBox end

local function Save(dialog, context)
    context = context or dialog.data
    if context then context.save(EditBox(dialog):GetText()) end
end

StaticPopupDialogs[NOTE] = {
    text = "%s",
    button1 = L["Save"],
    button2 = L["Cancel"],
    hasEditBox = true,
    maxLetters = Memories.NOTE_BYTES,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnShow = function(self) ns.UI.Pad.Aside(self, true) end,
    OnHide = function(self) ns.UI.Pad.Aside(self, nil) end,
    OnAccept = Save,
    OnAlt = function(dialog, context)
        context = context or dialog.data
        if context and context.alternate then
            context.alternate.action(EditBox(dialog):GetText())
        elseif context and context.delete then
            local prompt = context.marked and L["Delete this mark and any note on it? This cannot be undone."]
                or L["Delete this note? This cannot be undone."]
            ns.UI.Dialog.Confirm(prompt, context.delete)
        end
    end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        Save(dialog)
        dialog:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
}

local function Input(prompt, text, accept, save, delete, marked, alternate, maxLetters)
    local spec = StaticPopupDialogs[NOTE]
    spec.maxLetters = maxLetters or Memories.NOTE_BYTES
    spec.button1 = accept
    spec.button3 = alternate and alternate.label or delete and (marked and L["Delete mark"] or L["Delete this note"]) or nil
    local dialog = StaticPopup_Show(NOTE, prompt, nil, { save = save, delete = delete, marked = marked, alternate = alternate })
    if dialog then
        local box = EditBox(dialog)
        box:SetText(text or "")
        box:SetFocus()
    end
end

local function Write(me, day, mapID, outing, nextTime, entryRef)
    local field = nextTime and "nextNote" or "note"
    local function Get()
        local memory
        if outing then memory = Memories.GetOuting(me, day, outing, entryRef) else memory = Memories.Get(me, day, mapID) end
        return memory and memory[field]
    end
    local text = Get()
    local diary, generation = ns.db, ns.wipeGeneration
    local title = nextTime and L["Note for next time"] or outing and L["Note for this outing"]
        or mapID and L["Note for this place"] or L["Note for this day"]
    local Format = ns.UI.Format
    local when = Format.DayMonth(day, ns.Now())
    if outing then when = Fmt(L["%1$s at %2$s##entry time"], when, Format.Clock(outing)) end
    local place = mapID and ns.MapName(mapID)
    if place then when = Fmt(L["%1$s, %2$s##entry time and place"], when, place) end
    local function Set(value)
        if ns.db ~= diary or generation ~= ns.wipeGeneration or ns.ownGUID ~= me or Get() ~= text then return end
        if outing then
            local known
            if entryRef then
                local page = YourDiary.page
                local entry = page and ns.JourneyDays.ResolveOuting(page.recap, entryRef)
                known = entry ~= nil
            else
                local entry, k = YourDiary.OutingAt(outing)
                known = entry and entry.day == day and entry.outings[k].from == outing
            end
            if Get() == nil and not known then return end
            Memories.SetOutingNote(me, day, outing, value, entryRef)
        elseif nextTime then
            Memories.SetNextNote(me, day, mapID, value)
        else
            Memories.SetNote(me, day, mapID, value)
        end
        Refresh()
    end
    Input(title .. "\n" .. when:gsub("|", "||"), text, L["Save"], Set, text and function() Set("") end)
end

function YourDiary.WriteToday()
    if ns.ownGUID then Write(ns.ownGUID, ns.DayStart(ns.Now())) end
end

function YourDiary.WritePlaceNote(me, day, mapID)
    if me == ns.ownGUID and not ns.dbReadOnly then Write(me, day, mapID) end
end

function YourDiary.MarkMoment(photo)
    if not Memories.MarkMoment(photo) then
        ns.Print(L["could not mark this moment."])
    elseif not photo then
        ns.Print(L["moment marked in Your Diary."])
    else
        -- Results identify neither the request nor its source. Only the
        -- deliberate mark, captured before this call, belongs to the outing.
        local status = ns.PersonPortraits.RequestDiaryPhoto()
        if status == "busy" then
            ns.Print(L["moment marked in Your Diary. Close the portrait sheet to take a diary screenshot."])
        elseif status == "requested" then
            ns.Print(L["moment marked in Your Diary. Screenshot requested. Check your Screenshots folder."])
        else
            ns.Print(L["moment marked in Your Diary. Couldn’t request a screenshot. Try your screenshot key."])
        end
    end
end

function YourDiary.WriteItemNote(me, day, ref, exact, changed)
    if me ~= ns.ownGUID or (exact and not exact()) then return end
    local existing = Memories.GetItemNote(me, ref)
    if not existing and not exact then return end
    local book, generation = ns.db, ns.wipeGeneration
    local function Set(value)
        if me ~= ns.ownGUID or book ~= ns.db or generation ~= ns.wipeGeneration
            or Memories.GetItemNote(me, ref) ~= existing or (exact and not exact()) then return end
        if Memories.SetItemNote(me, ref, day, value) then
            Refresh()
            if changed then changed() end
        end
    end
    local text = existing and existing.note
    Input(L["Note for this item"], text, L["Save"], Set, text and function() Set("") end)
end

function YourDiary.WriteKitNote(me, id, changed)
    local kits = ns.KitKeepsakes
    local kit = kits.Get(me, id)
    if not kit or me ~= ns.ownGUID or ns.dbReadOnly then return end
    local book, generation, text = ns.db, ns.wipeGeneration, kit.note
    local function Set(value)
        if me ~= ns.ownGUID or book ~= ns.db or generation ~= ns.wipeGeneration
            or kits.Get(me, id) ~= kit or kit.note ~= text then return end
        if kits.SetNote(me, id, value) then changed() end
    end
    Input(L["Note for this kit"], text, L["Save"], Set, text and function() Set("") end)
end

local function KeepEncounterEditor(me, ref, existing)
    local book, generation = ns.db, ns.wipeGeneration
    return function()
        return me == ns.ownGUID and not ns.dbReadOnly and book == ns.db and generation == ns.wipeGeneration
            and Memories.GetEncounterNote(me, ref) == existing
    end
end

function YourDiary.RenamePlace(me, mark)
    local current = KeepEncounterEditor(me, mark.ref, mark)
    if not mark.placeName or not current() then return end
    local title = L["Rename place"]
    if Memories.NativePlaceName(mark) then title = title .. "\n" .. L["Leave blank to use the area’s name."] end
    Input(title, mark.placeName, L["Save"], function(name)
        if current() and Memories.RenamePlace(me, mark, name) then Refresh() end
    end, nil, nil, nil, Memories.PLACE_NAME_BYTES)
end

function YourDiary.WriteEncounterNote(me, encounter, changed, available)
    if not encounter or not encounter.ref or me ~= ns.ownGUID or ns.dbReadOnly then return end
    local existing = Memories.GetEncounterNote(me, encounter.ref)
    if encounter.marker and existing ~= encounter then return end
    local Current = KeepEncounterEditor(me, encounter.ref, existing)
    local function Set(value)
        if not Current() or (available and not available()) then return end
        if Memories.SetEncounterNote(me, encounter, value) then
            Refresh()
            if changed then changed() end
        end
    end
    local text = existing and existing.note
    local title, delete = L["Note for this moment"], text and function() Set("") end
    if encounter.boss then
        title = (text and L["Edit pinned note"] or L["Pin to this boss"]) .. "\n" .. encounter.boss:gsub("|", "||")
    end
    local marked = existing and existing.marker
    if marked then
        local when = Fmt(L["%1$s at %2$s##entry time"],
            ns.UI.Format.DayMonth(existing.at, ns.Now()), ns.UI.Format.Clock(existing.at))
        if existing.placeName then
            title = L["Note for this place"]
            when = Fmt(L["%1$s, %2$s##entry time and place"], when, existing.placeName)
        end
        title = title .. "\n" .. when:gsub("|", "||")
        delete = function()
            if Current() and Memories.RemoveMoment(me, existing) then Refresh() end
        end
    end
    Input(title, text, L["Save"], Set, delete, marked)
end

local function ResultKey(result, index)
    if result.mark then return "found:mark:" .. result.mark end
    local key = "found:" .. result.day
    if result.itemIndex then return key .. ":story:" .. result.itemIndex end
    if result.outing and result.outingRef then
        local ref = "found:outing:" .. result.outingRef
        if ns.JourneyDays.DateOf(index, result.outing) == result.day then return ref end
        return ref .. ":" .. result.day
    end
    if result.outing then return key .. ":" .. result.outing end
    if result.note then return key .. ":note:" .. result.note end
    if result.nextNote then return key .. ":next-note:" .. result.nextNote end
    if result.outingNote and result.outingRef then return "found:outing-note:" .. result.outingRef end
    if result.outingNote then return key .. ":outing-note:" .. result.outingNote end
    if result.itemNote then return key .. ":item-note:" .. result.itemNote end
    if result.keptOuting and result.outingRef then return "found:kept-outing:" .. result.outingRef end
    if result.keptOuting then return key .. ":kept-outing:" .. result.keptOuting end
    return result.clue and key .. ":clue" or key
end

local function Reveal(page, key, field)
    for i, row in ipairs(page.items) do
        if row[field or "memoryKey"] == key then page.entries:Reveal(i); return end
    end
end

function YourDiary.OpenMemorySearchResult(page, result, returnLabel)
    local fromArchive = YourDiary.ArchiveOpen(page)
    local entry = not fromArchive and page.recap.dates[result.day]
    if not fromArchive and not entry and not result.outingRef then return end
    local function OpenDate()
        if fromArchive then return YourDiary.OpenRecallDay(result.day) end
        if not entry then return false end
        YourDiary.OpenLevel(entry.index)
        return true
    end
    return YourDiary.FollowOutingLink(function()
        if result.mark or result.encounter then
            local mark = Memories.GetEncounterNote(page.ctx.me, result.mark or result.encounter)
            local destination = mark and (result.encounter or mark.marker) and YourDiary.OutingDestination(mark.at, true)
            if not destination or not YourDiary.OpenOutingDestination(destination) then return false end
            local anchor = "encounter:" .. mark.ref
            local pad = ns.UI.Pad
            local scope = pad.Input.Active() and pad.Scope("yourdiary")
            if not (scope and scope.focus and scope.focus:Focus(anchor, "left")) then
                Reveal(page, anchor, "readKey")
            end
            return true
        elseif result.outing then
            local at = result.at or result.outing
            return YourDiary.OpenOutingDestination({ outingRef = result.outingRef, passageRef = result.passageRef,
                at = at, start = result.outing })
        elseif result.outingNote then
            local destination = { outingRef = result.outingRef, start = result.outingNote,
                at = not result.outingRef and result.outingNote or nil }
            local key = "outing:" .. Memories.OutingRowRef(result.outingNote, result.outingRef) .. ":note"
            if YourDiary.OpenOutingDestination(destination) then
                Reveal(page, key)
                return true
            end
            if not OpenDate() then return false end
            Reveal(page, key)
        else
            if not OpenDate() then return false end
            if result.note then
                Reveal(page, (result.note == 0 and "day" or tostring(result.note)) .. ":note")
            elseif result.nextNote then
                Reveal(page, tostring(result.nextNote) .. ":next-note")
            elseif result.keptOuting then
                Reveal(page, "outing:" .. Memories.OutingRowRef(result.keptOuting, result.outingRef) .. ":heading")
            elseif result.itemNote then
                Reveal(page, "item:" .. result.itemNote .. ":note")
            end
        end
        return true
    end, returnLabel or L["Back to search results"])
end

local function ActiveSearch(page)
    local search = page.memorySearch
    if search and (search.owner ~= page.ctx.me or search.diary ~= ns.db) then
        page.memorySearch = nil
        return nil
    end
    return search
end

local function SetMemorySearch(page, text, marksOnly)
    local query = ns.Diary.Clean(ns.Plain(text), 100)
    page.memorySearch = (query or marksOnly) and {
        query = query, marksOnly = marksOnly, owner = page.ctx.me, diary = ns.db,
    } or nil
    YourDiary.RefreshMemoryItems()
end

function YourDiary.EditMemorySearch(page)
    local search = ActiveSearch(page)
    local marksOnly = search and search.marksOnly
    local me, diary = page.ctx.me, ns.db
    local function Submit(text, marks)
        if page.readHistory and page.ctx.me == me and ns.db == diary then SetMemorySearch(page, text, marks) end
    end
    local prompt = marksOnly and L["Search personal marks by date, place or note"]
        or L["Search dates, places, people, items or notes"]
    Input(prompt, search and search.query, L["Search"], function(text) Submit(text, marksOnly) end, nil, nil, {
        label = marksOnly and L["All memories"] or L["Personal marks"],
        action = function(text) Submit(text, not marksOnly) end,
    })
end

local function OpenPassage(page, hit)
    local edition = ns.PublishedBook.Get(page.ctx.me, hit.scope)
    local block = hit.block
    for _, part in ipairs(edition and edition.parts or {}) do
        for _, saved in ipairs(part.blocks) do
            if saved == block then
                return YourDiary.FollowOutingLink(function()
                    if not YourDiary.OpenOutingDestination({ outingRef = hit.scope, at = block.at }) then return false end
                    for i, row in ipairs(page.items) do
                        if row.publishedBlock == block then page.entries:Reveal(i); return true end
                    end
                    return false
                end, L["Back to search results"])
            end
        end
    end
end

function YourDiary.MemorySearchItems(page, Add)
    local search = ActiveSearch(page)
    if not search then return false end
    if search.marksOnly then Add(L["Personal marks"], "marks-heading") end
    if search.query then Add(Fmt(L["Results for “%s”"], search.query:gsub("|", "||")), "query") end
    Add(search.marksOnly and L["All memories"] or L["Personal marks"], "mark-filter", function()
        if ActiveSearch(page) == search then SetMemorySearch(page, search.query, not search.marksOnly) end
    end)
    if search.query then
        Add(L["Clear search"], "clear", function()
            if ActiveSearch(page) == search then SetMemorySearch(page, nil, search.marksOnly) end
        end)
    end
    local revision = ns.PublishedBook.ViewRevision()
    if search.index ~= page.recap or search.version ~= ns.dataVersion or search.road ~= ns.Journey.version
        or search.published ~= revision then
        search.index, search.version, search.road, search.published = page.recap, ns.dataVersion, ns.Journey.version, revision
        search.results = Memories.Find(page.recap, search.owner, search.query, page.now, search.marksOnly)
        search.passages = search.marksOnly and {} or ns.PublishedBook.FindPassages(search.owner, search.query,
            YourDiary.PlainOutingText)
    end
    if #search.results == 0 and #search.passages == 0 then
        local empty = search.marksOnly and (search.query and L["No matching personal marks."]
            or L["No personal marks yet. Use /sd mark to keep a moment."])
        Add(empty or L["No matching pages."], "no-match")
        return true
    end
    local function Current()
        return page.readHistory and page.memorySearch == search and search.diary == ns.db and search.owner == ns.ownGUID
    end
    if #search.passages > 0 then
        Add(L["Published passages"], "published-results")
        for _, hit in ipairs(search.passages) do
            local label = Fmt(L["%1$s on %2$s"], hit.excerpt:gsub("|", "||"), ns.UI.Format.DayMonth(hit.block.at, page.now))
            Add(label, "published-result:" .. hit.id, function()
                if not Current() then return end
                if search.index ~= page.recap or search.version ~= ns.dataVersion or search.road ~= ns.Journey.version
                    or search.published ~= ns.PublishedBook.ViewRevision() then Refresh(); return end
                return OpenPassage(page, hit)
            end)
        end
    end
    if #search.results > 0 and not search.marksOnly then Add(L["Recorded facts and notes"], "factual-results") end
    local counts = {}
    for _, result in ipairs(search.results) do
        if result.outing and not result.itemIndex then counts[result.day] = (counts[result.day] or 0) + 1 end
    end
    local Format = ns.UI.Format
    local index, version, road = search.index, search.version, search.road
    for _, result in ipairs(search.results) do
        local key, day = ResultKey(result, index), result.day
        local itemAction = result.itemAction and result.itemAction(result.item)
        local label = result.clue and Fmt(L["%1$s on %2$s"], result.clue:gsub("|", "||"), Format.DayMonth(day, page.now))
            or Format.DayLabel(day, page.now)
        if result.mark then
            local when = Fmt(L["%1$s, %2$s##date and time of a personal mark"],
                Format.DayMonth(result.at, page.now), Format.Clock(result.at))
            if result.placeName then
                local context = result.placeContext
                local location = context and Fmt(L["%1$s, %2$s##entry time and place"], when, context:gsub("|", "||")) or when
                label = result.placeName:gsub("|", "||") .. "\n" .. location
            else
                label = result.place and Fmt(L["%1$s, %2$s##entry time and place"], when, result.place:gsub("|", "||")) or when
            end
            if result.photoMark then label = L["Photo mark"] .. "\n" .. label end
            if result.clue then label = label .. "\n" .. result.clue:gsub("|", "||") end
        elseif itemAction then
            label = label .. "\n" .. itemAction.label
        elseif result.outingNote then
            label = label .. "\n" .. Fmt(L["Outing note at %s"], Format.Clock(result.outingNote))
        elseif result.keptOuting then
            label = label .. "\n" .. Fmt(L["Kept excerpt from %s"], Format.Clock(result.keptOuting))
        elseif result.outing and (counts[day] or 0) > 1 then
            local entry, k = ns.JourneyDays.OutingAt(index, result.at or result.outing)
            local dated = entry and ns.JourneyDays.ChapterDate(entry, entry.outings[k])
            label = label .. "\n" .. Fmt(L["Outing at %s"], Format.Clock(dated and dated.from or result.outing))
        end
        Add(label, key, function()
            if not Current() then return end
            if index ~= page.recap or version ~= ns.dataVersion or road ~= ns.Journey.version then
                Refresh()
                return
            end
            if itemAction and itemAction.press() then return end
            YourDiary.OpenMemorySearchResult(page, result)
        end)
    end
    return true
end

local KEPT_ACTIVITY = {
    fighting = L["Spent time fighting."],
    questing = L["Spent time questing."],
    resting = L["Spent time resting."],
}

local function KeptStory(kept)
    local out, maps = {}, {}
    for _, id in ipairs(kept.maps or {}) do
        local name = ns.MapName(id)
        if name then maps[#maps + 1] = name end
    end
    if #maps > 0 then out[#out + 1] = Fmt(L["Kept places: %s"], table.concat(maps, ", ")) end
    if kept.level then out[#out + 1] = Fmt(L["Reached level %d."], kept.level) end
    if kept.activity and KEPT_ACTIVITY[kept.activity] then out[#out + 1] = KEPT_ACTIVITY[kept.activity] end
    for _, fact in ipairs(kept.facts or {}) do
        local text = fact.kind == "quest" and L["Turned in “%s”."] or fact.kind == "rare" and L["You killed %s."]
        if text then out[#out + 1] = Fmt(text, ns.UI.JourneyText.Written(fact.title)) end
    end
    return out
end

function YourDiary.MemoryItems(page, entry, recall)
    local items = {}
    if entry.kind ~= "day" then return items end
    local me, day = page.ctx.me, entry.day
    local mapID = page.mode == "full" and page.fullMap or nil
    local function NoteDate(label, writtenAt, eventAt)
        return ns.UI.Format.DatedNote(label, writtenAt, eventAt, page.now or page.ctx.now)
    end
    local function Add(text, key, action, note, card, copyAt)
        items[#items + 1] = { text = text, key = key, action = action, note = note, card = card, copyAt = copyAt }
    end
    local function AddAuthored(label, key, memory, edit, map, outing, id)
        local card, note = memory.card == true, memory.note
        Add(label, key, edit, true, card, outing or day)
        if me ~= ns.ownGUID or ns.dbReadOnly then return end
        local book, generation = ns.db, ns.wipeGeneration
        Add(card and L["Show as a note"] or L["Keep as a card"], key .. ":card", function()
            if book == ns.db and generation == ns.wipeGeneration
                and Memories.SetMemoryCard(me, day, map, outing, id, note, not card) then Refresh() end
        end)
    end
    local function OutingNote(ref, id, recorded, offer)
        local key = "outing:" .. Memories.OutingRowRef(ref, id) .. ":note"
        if recorded and recorded.note then
            local label = recorded.note:gsub("|", "||")
            if not offer then label = Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(ref), label) end
            AddAuthored(NoteDate(label, recorded.writtenAt, ref), key, recorded,
                function() Write(me, day, nil, ref, nil, id) end, nil, ref, id)
        elseif offer then
            Add(L["Write a note for this outing"], key, function() Write(me, day, nil, ref, nil, id) end)
        end
    end
    local ref = page.piece and page.piece > 0 and Memories.OutingRef(entry, page.piece)
    if page.mode ~= "full" and ref then
        local attachments = Memories.OutingAttachments(me, entry, page.piece)
        for _, scope in ipairs(attachments) do OutingNote(scope.ref, scope.id, scope.memory, #attachments == 1) end
        if #items == 0 and attachments[1] then
            local scope = attachments[1]
            OutingNote(scope.ref, scope.id, scope.memory, true)
        end
        return items
    end
    if page.mode ~= "full" and not (page.mode == "plates" and page.piece == 0) then return items end
    local function Scope(id, offer)
        local memory = Memories.Get(me, day, id) or {}
        local key = tostring(id or "day")
        if memory.note then
            local note = memory.note:gsub("|", "||")
            local place = id and ns.MapName(id)
            if place and not mapID then note = Fmt(L["%1$s: %2$s##place note"], place, note) end
            AddAuthored(NoteDate(note, memory.writtenAt, day), key .. ":note", memory, function() Write(me, day, id) end, id)
        elseif offer then
            Add(id and L["Write a note for this place"] or L["Write a note for this day"],
                key .. ":note", function() Write(me, day, id) end)
        end
        if id and memory.nextNote then
            Add(L["For next time"] .. "\n" .. memory.nextNote:gsub("|", "||"), key .. ":next-note",
                function() Write(me, day, id, nil, true) end, true)
        elseif id and offer then
            local older = Memories.PreviousNextNote(me, day, id)
            if older and not (recall and recall.reason == "nextNote" and recall.mapID == id and recall.day == older) then
                Add(L["Read your note for next time"], key .. ":earlier-note", function() Write(me, older, id, nil, true) end)
            end
            Add(L["Write a note for next time"], key .. ":next-note", function() Write(me, day, id, nil, true) end)
        end
        if memory.kept then
            for i, line in ipairs(KeptStory(memory.kept)) do Add(line, key .. ":kept:" .. i) end
            Add(L["Remove keepsake"], key .. ":keep", function()
                ns.UI.Dialog.Confirm(L["Remove this keepsake? Any note you wrote here will stay."], function()
                    Memories.Unkeep(me, day, id)
                    Refresh()
                end, L["Remove keepsake"])
            end)
        elseif offer and Memories.Snapshot(entry, id) then
            Add(id and L["Keep this place"] or L["Keep this day"], key .. ":keep", function()
                Memories.Keep(me, entry, id)
                Refresh()
            end)
        end
    end
    Scope(mapID, true)
    if not mapID then
        for _, id in ipairs(Memories.Places(me, day)) do Scope(id, false) end
        for _, memory in ipairs(Memories.Outings(me, day)) do OutingNote(memory.ref, memory.entryRef, memory, false) end
        for _, memory in ipairs(Memories.ItemNotes(me, day)) do
            local ref = memory.ref
            local label = L["Item note"] .. "\n" .. memory.note:gsub("|", "||")
            Add(NoteDate(label, memory.writtenAt, day), "item:" .. ref .. ":note",
                function() YourDiary.WriteItemNote(me, day, ref) end, true)
        end
    end
    return items
end

function YourDiary.OutingKeepsakeItems(page, entry)
    local items = {}
    if entry.kind ~= "day" or page.mode ~= "plates" then return items end
    local me, day, book, generation = page.ctx.me, entry.day, ns.db, ns.wipeGeneration
    local function CanWrite()
        return ns.db == book and ns.wipeGeneration == generation
            and page.ctx.me == me and page.recap and page.recap.dates[day] == entry
    end
    local function Add(text, key, action)
        items[#items + 1] = { text = text, key = key, action = action }
    end
    local function Kept(ref, id, kept, heading)
        local key = "outing:" .. Memories.OutingRowRef(ref, id)
        if heading then Add(Fmt(L["Kept excerpt from %s"], ns.UI.Format.Clock(ref)), key .. ":heading") end
        for i, line in ipairs(KeptStory(kept)) do Add(line, key .. ":kept:" .. i) end
        Add(L["Remove keepsake"], key .. ":keep", function()
            ns.UI.Dialog.Confirm(L["Remove this keepsake? Any note you wrote here will stay."], function()
                if CanWrite() then Memories.UnkeepOuting(me, day, ref, id); Refresh() end
            end, L["Remove keepsake"])
        end)
    end

    if page.piece == 0 then
        for _, memory in ipairs(Memories.Outings(me, day)) do
            if memory.kept then Kept(memory.ref, memory.entryRef, memory.kept, true) end
        end
    else
        local index = page.piece
        local attachments = Memories.OutingAttachments(me, entry, index)
        for _, scope in ipairs(attachments) do
            if scope.memory and type(scope.memory.kept) == "table" then Kept(scope.ref, scope.id, scope.memory.kept) end
        end
        local target = attachments[1]
        if #items == 0 and target and Memories.OutingSnapshot(entry, index) then
            Add(L["Keep an outing excerpt"], "outing:" .. Memories.OutingRowRef(target.ref, target.id) .. ":keep", function()
                if CanWrite() and page.piece == index then Memories.KeepOuting(me, entry, index); Refresh() end
            end)
        end
    end
    return items
end
