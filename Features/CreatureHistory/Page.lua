-- The creature index and dated records, laid across a spread in the book.
local _, ns = ...
local J, Style = ns.UI.Journal, ns.Style
local FONT, CONTENT = Style.FONT, J.CONTENT
local Format, ItemBox, Pad, Surface = ns.UI.Format, ns.UI.ItemBox, ns.UI.Pad, ns.UI.Surface
local L, Fmt = ns.L, ns.Fmt
local Lower = strlower or string.lower

local PRINT = { width = 72, height = 77, inset = 7, top = 8, bottom = 94 }
local MOUNTS = {
    { kind = "pockets", x = 4, y = 9, tilt = 4.5, side = 1 },
    { kind = "tape", x = 5, y = 11, tilt = 4.0, side = -1 },
    { kind = "pockets", x = 3, y = 10, tilt = -3.0, side = -1 },
    { kind = "tape", x = 4, y = 8, tilt = -4.5, side = 1 },
    { kind = "pockets", x = 5, y = 9, tilt = 3.0, side = -1 },
    { kind = "brass", x = 3, y = 8, tilt = -3.5, side = 1 },
    { kind = "brass", x = 5, y = 10, tilt = 4.0, side = -1 },
}
local INDEX_TEXT_INSET = 7
local HEADER_GAP, RANK_GAP, NOTE_GAP, HISTORY_GAP = 12, 4, 5, 8
-- Use the portrait camera with a little extra distance for the whole head.
local MODEL = { zoom = 1, distance = 1.34, timeout = 1.5 }
local DEVELOP = { warmupFrames = 2, veilDuration = 0.36, colorStart = 0.14, duration = 0.52, startTone = 0.90 }
local ICON, GAP = 34, 7
local SCROLLBAR_SPACE = ns.UI.SCROLLBAR_WIDTH + 2
local ROW_WIDTH = CONTENT.RIGHT_W - SCROLLBAR_SPACE
local ITEM_NAME_WIDTH = ROW_WIDTH - ICON - GAP - 58
local COLUMNS = math.floor((ROW_WIDTH + GAP) / (ICON + GAP))
local INK = Style.INK
local QUESTION_MARK = Style.Glyph("unknown")
local outcome = { kill = L["Defeated"], attempt = L["Fought"], loot = L["Loot"] }
local rank = { elite = L["Elite"], rare = L["Rare"], rareelite = L["Rare elite"],
    worldboss = L["Boss"], boss = L["Boss"] }
local SORTS = {
    { key = "lastEncounter", label = L["Last encounter"] },
    { key = "firstEncounter", label = L["First encounter"] },
    { key = "name", label = L["Name"] },
}

local Creatures = { lootStep = ICON + GAP }
J.Creatures = Creatures
local page, container, tipOwner

local function ProfileKey(profile)
    return profile.key or profile.npcID
end

local function Name(profile)
    return profile.name or L["Unknown creature"]
end

local function SavedSort()
    return J.ByKey(SORTS, ns.Setting("creatureSort")) or SORTS[1]
end

local function SortIndex(data, key)
    local latest = key == "lastEncounter"
    if latest then
        -- The encounter index arrives sorted. Only a dated statistics
        -- profile can add a new date to the default order.
        local added = false
        for _, item in ipairs(data) do if item.profile.statsAt then added = true; break end end
        if not added then return end
    end
    for _, item in ipairs(data) do
        item.sortName = Lower(item.name)
        if latest then
            local history = item.profile.encounters
            local last = history[#history]
            item.sortTime = math.max(last and last.time or -math.huge, item.profile.statsAt or -math.huge)
        elseif key == "firstEncounter" then
            local first = item.profile.encounters[1]
            item.sortTime = first and first.time or math.huge
        end
    end
    table.sort(data, function(a, b)
        if a.sortTime ~= b.sortTime then
            if latest then return a.sortTime > b.sortTime end
            return a.sortTime < b.sortTime
        end
        if a.sortName ~= b.sortName then return a.sortName < b.sortName end
        return tostring(a.key) < tostring(b.key)
    end)
end

local function Rule(parent, y, width)
    local rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", 0, -y)
    rule:SetSize(width, 1)
    Style.Shade(rule, "HORIZONTAL", INK[1], INK[2], INK[3], 0.32, 0)
    return rule
end

local function Words(parent, font, width)
    local words = Style.Text(parent, font)
    words:SetWidth(width)
    words:SetWordWrap(true)
    words:SetNonSpaceWrap(true)
    return words
end

local function ShowPortrait(texture, shown)
    if page.portrait ~= texture then page.portrait:Hide() end
    page.portrait = texture
    texture:SetShown(shown)
    page.SetPortraitScene(false)
    page.SetPortraitCover(false)
end

-- Native faces belong to their texture regions. Keep a small set alive
-- for this session, in least-recently-used order, and reuse the regions
-- when full rather than treating their generated handles as file IDs.
local PORTRAIT_CACHE = 12
local function NativePortrait(display, cachedOnly)
    local generate = SetPortraitTextureFromCreatureDisplayID
    if type(generate) ~= "function" then return end
    page.portraitCache = page.portraitCache or {}
    local cache = page.portraitCache
    local empty
    for i, slot in ipairs(cache) do
        if slot.display == display then
            table.remove(cache, i)
            cache[#cache + 1] = slot
            return slot.texture
        end
        if not slot.display and not empty then empty = i end
    end
    if cachedOnly then return end

    local slot
    if empty or #cache >= PORTRAIT_CACHE then slot = table.remove(cache, empty or 1) end
    slot = slot or { texture = page.NewPortrait(true) }
    cache[#cache + 1] = slot
    slot.display = nil
    local texture = slot.texture
    texture:SetTexture(nil)
    local ok, result = pcall(generate, texture, display)
    if not ok or result == false then return end
    if type(texture.GetTexture) == "function" then
        local got, current = pcall(texture.GetTexture, texture)
        current = got and ns.Plain(current) or nil
        if (type(current) == "string" and current ~= "") or (type(current) == "number" and current > 0) then
            slot.display = display
        end
    end
    return texture
end

-- The generated texture already contains opaque black. A model on the
-- paper gives us the same creature display with its own silhouette.
local function DrawModel(request, display, fallback)
    if page.portraitModel == nil then
        local ok, model = pcall(page.NewPortraitModel)
        page.portraitModel = ok and model or false
    end
    local model = page.portraitModel
    if not model then return false end

    local prepared = false
    local function Prepare()
        if page.portraitRequest ~= request or request.drawn ~= display or not model:IsShown() then return false end
        if prepared then return true end
        local ok, ready = pcall(function()
            if ns.Plain(model:GetDisplayInfo()) ~= display then return false end
            local file = ns.Plain(model:GetModelFileID())
            if type(file) ~= "number" or file <= 0 then return false end
            model:SetPortraitZoom(MODEL.zoom)
            model:SetCamDistanceScale(MODEL.distance)
            model:FreezeAnimation(0, 0, 0)
            return true
        end)
        if not ok or not ready then return false end
        prepared = true
        page.RotatePortraitModel(model)
        pcall(function() model:SetParticlesEnabled(false) end)
        page.SetPortraitScene(true)
        model:SetAlpha(1)
        page.DevelopPortrait()
        return true
    end

    page.SetPortraitCover(true)
    model:SetAlpha(0)
    local ok, accepted = pcall(function()
        model:ClearModel()
        if model:HasScript("OnModelLoaded") then model:SetScript("OnModelLoaded", Prepare) end
        model:Show()
        return model:SetDisplayInfo(display)
    end)
    if ok and accepted ~= false then
        if Prepare() then return true end
        C_Timer.After(MODEL.timeout, function()
            if page.portraitRequest ~= request or request.drawn ~= display or Prepare() then return end
            model:Hide()
            page.SetPortraitScene(false)
            fallback(display)
        end)
        return true
    end
    model:Hide()
    page.SetPortraitScene(false)
    page.SetPortraitCover(false)
    return false
end

local function UpdatePortrait(profile)
    local key, npc, supplied, art = ProfileKey(profile), profile.npcID, profile.displayID, profile.portrait
    local request = page.portraitRequest
    if not request or request.key ~= key or request.npc ~= npc or request.supplied ~= supplied or request.art ~= art then
        request = { key = key, npc = npc, supplied = supplied, art = art }
        page.portraitRequest = request
        if page.portraitModel then page.portraitModel:Hide() end
        page.filePortrait = page.filePortrait or page.portrait
        request.hasArt = page.filePortrait:SetTexture(art) ~= false and art ~= nil
        ShowPortrait(page.filePortrait, request.hasArt)
    end
    if request.hasArt then return end

    local function DrawPrint(display)
        local texture = NativePortrait(display)
        request.drawn = texture and display or nil
        if texture then
            ShowPortrait(texture, true)
        else
            page.SetPortraitCover(false)
        end
    end

    local function Draw(display)
        if page.portraitRequest ~= request or request.drawn == display
            or type(display) ~= "number" or display <= 0 then return end
        request.drawn = display
        local cached = NativePortrait(display, true)
        if cached then
            ShowPortrait(cached, true)
        else
            page.portrait:Hide()
            page.SetPortraitScene(false)
        end
        if not DrawModel(request, display, DrawPrint) and not cached then DrawPrint(display) end
    end

    if supplied then
        Draw(supplied)
    elseif npc and ns.Deaths and ns.Deaths.CardDisplay then
        local lookup = ns.Deaths.CardDisplay
        if request.looked then
            Draw(lookup(npc))
        else
            request.looked = true
            local display = lookup(npc)
            if not display then display = lookup(npc, Draw) end
            Draw(display)
        end
    end
end

local function BuildCreatureRow(list)
    local row = CreateFrame("Button", nil, list)
    local fill = row:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(unpack(Style.RUBRIC))
    row.fill = fill
    row.name = Style.Text(row, FONT.body)
    row.name:SetPoint("TOPLEFT", INDEX_TEXT_INSET, -3)
    row.name:SetPoint("BOTTOMRIGHT", -INDEX_TEXT_INSET, 3)
    row.name:SetMaxLines(2)
    row.name:SetWordWrap(true)
    row.name:SetNonSpaceWrap(true)
    local function Paint(self)
        fill:SetAlpha(self.item and page.selected == self.item.key and 0.14 or self:IsMouseOver() and 0.07 or 0)
    end
    row:SetScript("OnEnter", Paint)
    row:SetScript("OnLeave", Paint)
    row:SetScript("OnClick", function(self)
        if self.item then Creatures.Select(self.item.key) end
    end)
    row.paint = Paint
    return row
end

local function BuildLootIcon(row, column)
    local icon = CreateFrame("Frame", nil, row)
    icon:SetSize(ICON, ICON)
    icon:SetPoint("TOPLEFT", (column - 1) * (ICON + GAP), -2)
    icon:EnableMouse(true)
    icon:EnableMouseWheel(true)
    icon:SetScript("OnMouseWheel", row:GetParent().Wheel)
    icon.edge = icon:CreateTexture(nil, "BACKGROUND")
    icon.edge:SetAllPoints()
    icon.art = icon:CreateTexture(nil, "ARTWORK")
    icon.art:SetPoint("TOPLEFT", 1, -1)
    icon.art:SetPoint("BOTTOMRIGHT", -1, 1)
    icon.art:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    icon.count = Style.Text(icon, FONT.small)
    icon.count:SetPoint("BOTTOMRIGHT", -2, 1)
    icon.count:SetTextColor(1, 1, 1)
    icon.count:SetShadowColor(0, 0, 0, 1)
    icon.count:SetShadowOffset(1, -1)
    icon:SetScript("OnEnter", function(self)
        local item = self.item
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, item.link) then
            GameTooltip:SetText(item.link:match("|h(.-)|h") or item.link)
        end
        tipOwner = self
        GameTooltip:Show()
    end)
    local function HideTip(self)
        if tipOwner ~= self then return end
        tipOwner = nil
        if not GameTooltip.GetOwner or GameTooltip:GetOwner() == self then GameTooltip:Hide() end
    end
    icon:SetScript("OnLeave", HideTip)
    icon:SetScript("OnHide", HideTip)
    return icon
end

local function BuildHistoryRow(list)
    local row = CreateFrame("Frame", nil, list)
    row.copy, row.icons = CreateFrame("Frame", nil, row), {}
    row.copy:SetAllPoints()
    row.rule = Rule(row.copy, 1, ROW_WIDTH)
    row.day = Words(row.copy, FONT.headingRubricLarge, ROW_WIDTH - 110)
    row.day:SetPoint("TOPLEFT", 0, -7)
    row.clock = Style.Text(row.copy, FONT.small)
    row.clock:SetPoint("TOPRIGHT", -2, -7)
    row.clock:SetJustifyH("RIGHT")
    row.outcome = Words(row.copy, FONT.body, ROW_WIDTH)
    row.outcome:SetPoint("TOPLEFT", row.day, "BOTTOMLEFT", 0, -5)
    row.detail = Words(row.copy, FONT.secondary, ROW_WIDTH)
    row.detail:SetPoint("TOPLEFT", row.outcome, "BOTTOMLEFT", 0, -3)
    row.groupLabel = Words(row, FONT.small, ROW_WIDTH)
    row.groupLabel:SetPoint("TOPLEFT", 0, -3)
    row.itemName = Words(row, FONT.body, ITEM_NAME_WIDTH)
    row.itemName:SetPoint("TOPLEFT", ICON + GAP, -7)
    row.itemQuantity = Style.Text(row, FONT.secondary)
    row.itemQuantity:SetPoint("TOPRIGHT", -2, -7)
    row.disclosure = Style.Link(row, FONT.body, function() Creatures.ToggleLoot() end)
    row.disclosure:SetPoint("TOPLEFT", 0, 0)
    row.disclosure:SetHeight(24)
    row.disclosure:EnableMouseWheel(true)
    row.disclosure:SetScript("OnMouseWheel", function(self, delta) list.Wheel(self, delta) end)
    row.statTitle = Words(row, FONT.body, ROW_WIDTH)
    row.statTitle:SetPoint("TOPLEFT", 0, -6)
    row.statDetail = Words(row, FONT.secondary, ROW_WIDTH)
    return row
end

local function UpdateHistoryRow(row, line)
    row.copy:SetShown(line.day ~= nil)
    if line.day then
        row.day:SetText(line.day)
        row.clock:SetText(line.clock)
        row.outcome:SetText(line.outcome)
        row.detail:SetText(line.detail)
        row.detail:SetShown(line.detail ~= nil)
    end
    row.groupLabel:SetText(line.groupLabel)
    row.groupLabel:SetShown(line.groupLabel ~= nil)
    row.itemName:SetText(line.itemName)
    row.itemName:SetShown(line.itemName ~= nil)
    row.itemQuantity:SetText(line.itemQuantity)
    row.itemQuantity:SetShown(line.itemQuantity ~= nil)
    row.disclosure:SetShown(line.disclosure ~= nil)
    if line.disclosure then row.disclosure:SetText(line.disclosure) end
    row.statTitle:SetFontObject(line.statHeading and FONT.headingRubricLarge or FONT.body)
    row.statTitle:SetText(line.statTitle)
    row.statTitle:SetShown(line.statTitle ~= nil)
    row.statDetail:ClearAllPoints()
    if line.statTitle then
        row.statDetail:SetPoint("TOPLEFT", row.statTitle, "BOTTOMLEFT", 0, -4)
    else
        row.statDetail:SetPoint("TOPLEFT", 0, -6)
    end
    row.statDetail:SetText(line.statDetail)
    row.statDetail:SetShown(line.statDetail ~= nil)
    local last = line.lootCount or 0
    for column = 1, last do
        local icon = row.icons[column]
        if not icon then
            icon = BuildLootIcon(row, column)
            row.icons[column] = icon
        end
        local item = line.loot[line.lootStart + column - 1]
        if icon.item ~= item and tipOwner == icon then icon:GetScript("OnLeave")(icon) end
        icon.item = item
        icon.art:SetTexture(ItemBox.KnownIcon(item.icon) or ItemBox.Icon(item.link) or QUESTION_MARK)
        local rgb = ItemBox.Edge(ItemBox.Quality(item.link))
        icon.edge:SetColorTexture(rgb[1], rgb[2], rgb[3], 0.9)
        icon.count:SetText(not line.itemName and (item.count or 1) > 1 and tostring(item.count) or "")
        icon:Show()
    end
    for column = last + 1, #row.icons do row.icons[column]:Hide() end
end

local function Place(entry)
    local zone = entry.zone or (entry.mapID and ns.MapName(entry.mapID))
    local sub = entry.subZone
    if not zone or sub == zone then return zone or sub end
    if not sub then return zone end
    return ns.Fmt(L["%1$s, %2$s##place"], sub, zone)
end

-- All rows are available to the reader. Long loot lists use several rows,
-- so even a large boss's loot window fits within the virtual list.
local function ReaderRows()
    local lines, byRowKey, y = {}, {}, 0
    local measure = page.measure
    local function Height(font, text, width)
        if not text then return 0 end
        measure:SetFontObject(font)
        measure:SetWidth(width)
        measure:SetText(text)
        return math.ceil(measure:GetStringHeight())
    end
    local function Add(line, key, height)
        line.key, line.index, line.top, line.height = key, #lines + 1, y, height
        lines[line.index] = line
        byRowKey[key] = line
        y = y + height
    end
    return lines, byRowKey, Height, Add
end

local function HistoryLines(profile, victims)
    local records = {}
    local History = ns.CreatureHistory
    local lines, byRowKey, Height, Add = ReaderRows()
    local function AddLoot(record, groups, named)
        for _, group in ipairs(groups) do
            local base = record.key .. ":loot:" .. (group.key or group.label)
            Add({ groupLabel = group.label }, base, 5 + Height(FONT.small, group.label, ROW_WIDTH) + 4)
            local columns = named and 1 or COLUMNS
            for start = 1, #group.items, columns do
                local line = { loot = group.items, lootStart = start, lootCount = math.min(columns, #group.items - start + 1) }
                local height, key = ICON + GAP, base .. ":" .. start
                if named then
                    local item = group.items[start]
                    line.itemName = History.LootName(item.link) or item.link
                    line.itemQuantity = tostring(item.count or 1)
                    height = math.max(height, 14 + Height(FONT.body, line.itemName, ITEM_NAME_WIDTH))
                    key = base .. ":" .. item.link
                end
                Add(line, key, height)
                record.lootRows[#record.lootRows + 1] = line
            end
        end
    end
    local history = profile.encounters
    local disclosure
    for _, entry in ipairs(history) do
        if entry.loot and #entry.loot > 0 then
            disclosure = { disclosure = page.lootExpanded and L["Hide loot"] or L["See loot"], lootRows = {} }
            Add(disclosure, "loot-disclosure", 27)
            if page.lootExpanded then AddLoot(disclosure, History.LootDetails(profile), true) end
            break
        end
    end
    page.lootDisclosure = disclosure
    local now = ns.Now()
    for i = #history, 1, -1 do
        local entry = history[i]
        local base = tostring(entry.diaryRecordID or entry.id or i) .. ":" .. tostring(entry.time)
        local result = entry.kind == "death" and History.DeathOutcome(victims[entry]) or outcome[entry.kind]
        local record = {
            day = Style.Upper(Format.DayLabel(entry.time, now)), clock = Format.Clock(entry.time),
            outcome = result, detail = Place(entry), lootRows = {},
        }
        local height = 7 + Height(FONT.headingRubricLarge, record.day, ROW_WIDTH - 110)
            + 5 + Height(FONT.body, record.outcome, ROW_WIDTH)
            + (record.detail and 3 + Height(FONT.secondary, record.detail, ROW_WIDTH) or 0) + 8
        Add(record, base, height)
        records[#records + 1] = record
        AddLoot(record, History.EncounterLoot(entry), false)
    end
    return lines, records, byRowKey
end

local function StatisticsLines(stats, hasEncounters)
    local lines, byRowKey, Height, Add = ReaderRows()
    local Text = ns.UI.JourneyText
    local function Row(key, title, detail, heading)
        local titleFont = heading and FONT.headingRubricLarge or FONT.body
        local height = 13 + Height(titleFont, title, ROW_WIDTH) + Height(FONT.secondary, detail, ROW_WIDTH)
        if title and detail then height = height + 4 end
        Add({ statTitle = title, statDetail = detail, statHeading = heading }, key, height)
    end
    local function Heading(key, title, detail)
        Row(key, Style.Upper(title), detail, true)
    end
    local function Day(record)
        return record.t and Format.At(record.t)
    end
    local function Key(record, index)
        return tostring(record.key or record.ref or record.diaryRecordID or index)
    end
    if stats.complete == false then
        Row("stats-partial", nil, L["Some archived records are unavailable."])
    end
    if #stats.quests > 0 then
        Heading("stats-quests", L["Quest kills"])
        for i, record in ipairs(stats.quests) do
            local result = ns.Plural(record.kills, L["%d recorded kill|%d recorded kills##plural"])
            if record.personalKills and record.partyKills then
                result = Fmt(L["%1$s (%2$d mine, %3$d by party members)"], result, record.personalKills, record.partyKills)
            end
            local detail = { result }
            if record.kind == "hunt" and record.item and record.need then
                detail[#detail + 1] = Fmt(L["Collected %1$d %2$s"], record.need,
                    Text.ItemWord(record.need, Text.Written(record.item)))
            elseif record.kind == "objective" and record.need then
                if record.objective then detail[#detail + 1] = Text.Written(record.objective) end
                detail[#detail + 1] = ns.Plural(record.need, L["Objective required %d kill|Objective required %d kills##plural"])
                if record.done then detail[#detail + 1] = L["Objective complete"] end
            end
            if record.partial then detail[#detail + 1] = L["Some kills may be missing."] end
            detail[#detail + 1] = Day(record)
            Row("stats-quest:" .. Key(record, i),
                Text.Written(record.title or L["Unnamed quest"]), table.concat(detail, "\n"))
        end
    end
    local loot = stats.loot
    if loot.samples > 0 or hasEncounters then
        Heading("stats-loot", L["Personal loot"], loot.samples > 0
            and ns.Plural(loot.samples, L["%d recorded solo corpse|%d recorded solo corpses##plural"])
            or L["Rates need confirmed solo loot."])
        for _, item in ipairs(loot.items) do
            local share = Format.Decimal(100 * item.corpses / loot.samples, 1)
            local average = Format.Decimal(item.count / loot.samples, 2)
            local rate = Fmt(L["Looted from %1$d of %2$d (%3$s%%)"], item.corpses, loot.samples, share)
            local amount = Fmt(L["%1$d received, %2$s per corpse"], item.count, average)
            if item.count < loot.samples then
                amount = amount .. "\n" .. Fmt(L["One piece per %s corpses checked on average"],
                    Format.Decimal(loot.samples / item.count, 1))
            end
            Row("stats-item:" .. tostring(item.id or item.link), ns.CreatureHistory.LootName(item.link) or item.link,
                rate .. "\n" .. amount)
        end
        if loot.samples > 0 and #loot.items == 0 then
            Row("stats-no-items", nil, L["No item rates available for these loots."])
        end
    end
    if #stats.milestones > 0 then
        Heading("stats-milestones", L["Milestones"])
        local titles = { training = L["Learned %s"], questAccepted = L["Accepted “%s”"], questTurnIn = L["Turned in “%s”"] }
        for i, record in ipairs(stats.milestones) do
            local label = Text.Written(record.title)
            local title, detail = Fmt(titles[record.kind], label), { Day(record) }
            if record.cost then detail[#detail + 1] = Fmt(L["Paid %s"], Format.Money(record.cost)) end
            if record.elapsed then detail[#detail + 1] = Fmt(L["%s from acceptance to hand-in"], Format.Duration(record.elapsed)) end
            if record.moneyReward then detail[#detail + 1] = Fmt(L["Received %s"], Format.Money(record.moneyReward)) end
            if record.xpReward then detail[#detail + 1] = Fmt(L["%d XP"], record.xpReward) end
            for _, item in ipairs(record.items or {}) do
                detail[#detail + 1] = Fmt(L["Received %s"], Text.Items(item.quantity, Text.Written(item.name)))
            end
            Row("stats-milestone:" .. Key(record, i), title, #detail > 0 and table.concat(detail, "\n") or nil)
        end
    end
    for _, section in ipairs(stats.sections or {}) do
        Heading("stats-section:" .. section.key, section.title, section.detail)
        for _, record in ipairs(section.rows) do
            Row("stats-section:" .. section.key .. ":" .. record.key, record.title, record.detail)
        end
    end
    return lines, byRowKey
end

local function ScreenTop(list)
    if list.pos <= 0 then return end
    for _, line in ipairs(list.data) do
        if line.top + line.height > list.pos then return line.key, list.pos - line.top end
    end
end

local function FillHistory(profile, preserve, toggleStats)
    local list = page.history
    local anchor, offset
    if preserve then anchor, offset = ScreenTop(list) end
    local previousView = page.showingStats
    if not preserve then
        page.lootExpanded, page.showingStats = false, false
        page.readingPositions = {}
    elseif toggleStats then
        page.showingStats = not previousView
    end
    page.profile = profile
    page.detail:SetShown(profile ~= nil)
    if not profile then
        page.portraitRequest = nil
        if page.portraitModel then page.portraitModel:Hide() end
        page.portrait:Hide()
        page.SetPortraitCover(false)
        page.records, page.lootDisclosure = {}, nil
        list:SetData({})
        return
    end
    page.name:SetText(Style.Upper(Name(profile)))
    local title = rank[profile.rank]
    page.rank:SetText(title)
    page.rank:SetShown(title ~= nil)
    page.SetPortraitMount(ProfileKey(profile))
    page.SetPortraitBackdrop(Creatures.Backdrop(profile.encounters))
    UpdatePortrait(profile)
    local stats = ns.CreatureHistory.Statistics(ns.ownGUID, ProfileKey(profile))
    local height = math.ceil(page.name:GetStringHeight())
    if title then height = height + RANK_GAP + math.ceil(page.rank:GetStringHeight()) end
    local victims = ns.CreatureHistory.DeathVictims(profile)
    local note = stats.memory or ns.CreatureHistory.FieldNote(profile, ns.ownGUID, victims)
    page.note:ClearAllPoints()
    page.note:SetPoint("TOPLEFT", title and page.rank or page.name, "BOTTOMLEFT", 0, -NOTE_GAP)
    page.note:SetText(note)
    page.note:SetShown(note ~= nil)
    if note then height = height + NOTE_GAP + math.ceil(page.note:GetStringHeight()) end
    local textTop = PRINT.top + math.max(0, math.floor((PRINT.height - height) / 2))
    page.name:SetPoint("TOPLEFT", PRINT.width + HEADER_GAP, -textTop)
    local top = math.max(PRINT.bottom, textTop + height) + HISTORY_GAP
    local authored = ns.CreatureHistory.Note(ProfileKey(profile))
    page.noteAction:SetShown(not ns.dbReadOnly)
    page.noteAction:SetText(authored and authored ~= "" and L["Edit note"] or L["Add a note"])
    page.noteAction:ClearAllPoints()
    page.noteAction:SetPoint("TOPLEFT", 0, -top)
    local hasEncounters = #profile.encounters > 0
    local hasStats = #stats.quests > 0 or stats.loot.samples > 0 or #stats.milestones > 0
        or (stats.sections and #stats.sections > 0)
    if not hasEncounters then
        page.showingStats = hasStats or stats.complete == false
    elseif not preserve then
        page.showingStats = hasStats
    end
    page.statsAction:SetShown(hasEncounters)
    page.statsAction:SetText(page.showingStats and L["See encounters"] or L["See statistics"])
    page.statsAction:ClearAllPoints()
    page.statsAction:SetPoint("TOPRIGHT", -SCROLLBAR_SPACE, -top)
    if page.noteAction:IsShown() or page.statsAction:IsShown() then
        top = top + page.noteAction:GetHeight() + NOTE_GAP
    end
    page.noEncounters:SetShown(not hasEncounters and not page.showingStats and not stats.memory)
    page.noEncounters:ClearAllPoints()
    page.noEncounters:SetPoint("TOPLEFT", 0, -top)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", 0, -top)
    list:SetSmooth(math.max(ICON + GAP, CONTENT.RIGHT_H - top))
    local lines, byRowKey
    if page.showingStats then
        page.records, page.lootDisclosure = {}, nil
        lines, byRowKey = StatisticsLines(stats, hasEncounters)
    else
        lines, page.records, byRowKey = HistoryLines(profile, victims)
    end
    local switched = preserve and previousView ~= page.showingStats
    if switched then
        page.readingPositions[previousView and "stats" or "encounters"] = { anchor, offset, list.pos }
        local prior = page.readingPositions[page.showingStats and "stats" or "encounters"]
        anchor, offset = prior and prior[1], prior and prior[2]
        list:SetData(lines)
        if prior and not (anchor and byRowKey[anchor]) then list:SetPosition(prior[3]) end
    else
        list:SetData(lines, preserve)
    end
    if anchor and byRowKey[anchor] then list:SetPosition(byRowKey[anchor].top + offset) end
end

local function Refresh(keepIndex, changed)
    local data, selected, index = {}, nil, page.index
    local oldTop = keepIndex and index.offset > 0 and index.data[index.offset + 1]
    local oldTopKey = oldTop and ns.CreatureHistory.Key(oldTop.key)
    local previous = ns.CreatureHistory.Key(page.selected)
    local profiles = ns.CreatureHistory.StatisticsProfiles(ns.ownGUID, ns.CreatureHistory.List())
    local sort = SavedSort()
    local filter = page.search:GetText():lower()
    for _, profile in ipairs(profiles) do
        local name = Name(profile)
        if filter == "" or name:lower():find(filter, 1, true) then
            local key = ProfileKey(profile)
            data[#data + 1] = { key = key, name = name, profile = profile }
            if key == previous then selected = profile end
        end
    end
    SortIndex(data, sort.key)
    selected = selected or (data[1] and data[1].profile)
    local key = selected and ProfileKey(selected)
    local preserve = previous ~= nil and key == previous
    page.selected = key
    page.search.holder:SetShown(#profiles > 0 or filter ~= "")
    local sortLabel = ns.Locale.grammar.PeopleSortLabel or string.lower
    page.sortButton:SetText(sortLabel(sort.label))
    page.sortedBy:SetShown(#profiles > 0)
    page.sortButton:SetShown(#profiles > 0)
    page.empty:SetShown(#profiles == 0)
    page.noMatches:SetShown(#profiles > 0 and #data == 0)
    index:SetData(data, keepIndex)
    if oldTopKey then
        for i, item in ipairs(data) do
            if item.key == oldTopKey then index:SetOffset(i - 1); break end
        end
    end
    if not preserve or changed == nil or changed == key then FillHistory(selected, preserve) end
    Pad.Refresh()
end

Creatures.SortMenu = Style.ChoiceGenerator(L["Sort by"], SORTS, function() return SavedSort().key end,
    function(key)
        if key == SavedSort().key then return end
        ns.SetSetting("creatureSort", key)
        Refresh(true, false)
    end)

local function BuildPortrait(parent)
    local card = CreateFrame("Frame", nil, parent)
    local plane = Surface.New(card)
    local w, h, inset = PRINT.width, PRINT.height, PRINT.inset
    local imageSize = w - 2 * inset
    local imageY = inset + (imageSize - h) / 2
    card:SetSize(w, h)
    local flat = ns.Setting("flatSheets") == true
    local mount, seed = MOUNTS[1], nil
    local viewportSize, angle = imageSize, 0

    local function Place(texture, x, y, width, height)
        local left, top = x - width / 2, y - height / 2
        local right, bottom = left + width, top + height
        if not plane.Quad(texture, left, top, right, top, right, bottom, left, bottom) then
            plane.Place(texture, x, y, width, height)
        end
    end

    local function PlaceExposure(texture)
        Place(texture, 0, imageY, imageSize, imageSize)
    end

    local function PlaceUpright(region, size)
        local x, y = plane.Screen(0, imageY)
        region:ClearAllPoints()
        region:SetPoint("CENTER", card, "CENTER", x, y)
        region:SetSize(size, size)
    end

    local art = Style.JOURNAL_ART
    local paperColor = { 0.89, 0.80, 0.64, 1 }
    local shadow = card:CreateTexture(nil, "BACKGROUND", nil, -3)
    if shadow:SetTexture(art.portraitParchment) ~= false then
        shadow:SetVertexColor(INK[1], INK[2], INK[3], 0.28)
    else
        shadow:SetColorTexture(INK[1], INK[2], INK[3], 0.24)
    end
    local stock = card:CreateTexture(nil, "BACKGROUND", nil, -2)
    local hasStock = stock:SetTexture(art.portraitParchment) ~= false
    if not hasStock then stock:SetColorTexture(unpack(paperColor)) end
    stock:Show()
    local photo = card:CreateTexture(nil, "BACKGROUND", nil, -1)
    local defaultPhoto = art.creatureFieldPrint
    local backdrop, hasPhoto

    local scene, crop = false, {}
    local function PaintPhoto()
        photo:SetShown(scene and hasPhoto and not flat)
        shadow:SetShown(not flat)
        for _, edge in ipairs(crop) do edge:SetShown(scene and angle ~= 0) end
    end
    function page.SetPortraitScene(shown)
        scene = shown
        PaintPhoto()
    end
    function page.SetPortraitBackdrop(path)
        path = path or defaultPhoto
        if path == backdrop then return end
        backdrop = path
        hasPhoto = photo:SetTexture(path) ~= false
        if not hasPhoto and path ~= defaultPhoto then
            hasPhoto = photo:SetTexture(defaultPhoto) ~= false
        end
        PaintPhoto()
    end
    page.SetPortraitBackdrop()

    -- Draw the full-opacity model behind an opaque exposure. A generated face,
    -- when cached, can sit on that layer and dissolve with it.
    local development = CreateFrame("Frame", nil, card)
    development:SetAllPoints(card)
    development:SetFrameLevel(card:GetFrameLevel() + 2)
    development:Hide()
    local emulsion = development:CreateTexture(nil, "BACKGROUND")
    emulsion:SetColorTexture(0.97, 0.92, 0.81, 1)
    emulsion:Hide()
    local haze = development:CreateTexture(nil, "BACKGROUND", nil, 1)
    Style.Shade(haze, "VERTICAL", 0.96, 0.89, 0.73, 0.52, 0.02)
    haze:Hide()

    -- Generated 2D faces keep the game's round crop on their own layer.
    local circle, iconMask = Style.Art("circle")
    if circle and development.CreateMaskTexture then
        iconMask = development:CreateMaskTexture()
        if iconMask:SetTexture(circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") == false then
            iconMask = nil
        end
    end

    local function ToneMethod(region)
        local ok, method = pcall(function() return region.SetDesaturation end)
        if ok and type(method) == "function" then return method end
    end

    local photoTone = ToneMethod(photo)
    local modelTone, tone = nil, 0
    local function SetFilmTone(strength)
        if not modelTone or tone == strength then return end
        local model = page.portraitModel
        if not pcall(modelTone, model, strength) or not pcall(photoTone, photo, strength) then
            pcall(modelTone, model, 0)
            pcall(photoTone, photo, 0)
            modelTone, strength = nil, 0
        end
        tone = strength
    end

    function page.SetPortraitCover(covered)
        development:SetScript("OnUpdate", nil)
        development:SetAlpha(1)
        SetFilmTone(0)
        modelTone = nil
        emulsion:SetShown(covered)
        haze:SetShown(covered and not flat)
        local picture = page.portrait
        development:SetShown(covered or (picture:GetParent() == development and picture:IsShown()))
    end

    local function Progress(elapsed, duration)
        local t = math.max(0, math.min(1, elapsed / duration))
        return t * t * (3 - 2 * t)
    end

    function page.DevelopPortrait()
        local warmup, elapsed = DEVELOP.warmupFrames, 0
        modelTone = photoTone and ToneMethod(page.portraitModel)
        if not flat then SetFilmTone(DEVELOP.startTone) end
        development:SetScript("OnUpdate", function(self, dt)
            if warmup > 0 then
                warmup = warmup - 1
                return
            end
            elapsed = elapsed + dt
            if flat or elapsed >= DEVELOP.duration then
                page.portrait:Hide()
                page.SetPortraitCover(false)
            else
                -- The image gains definition while the color is still developing.
                self:SetAlpha(1 - Progress(elapsed, DEVELOP.veilDuration))
                local color = Progress(elapsed - DEVELOP.colorStart, DEVELOP.duration - DEVELOP.colorStart)
                SetFilmTone(DEVELOP.startTone * (1 - color))
            end
        end)
    end

    local fasteners = CreateFrame("Frame", nil, card)
    fasteners:SetAllPoints(card)
    fasteners:SetFrameLevel(card:GetFrameLevel() + 3)
    -- Sample only the opaque interior of the same stock above the live viewport.
    local opaqueInset = 1.5
    local cropWidth, cropHeight = w / 2 - opaqueInset, h / 2 - opaqueInset
    local half = imageSize / 2
    local openingTop, openingBottom = imageY - half, imageY + half
    local borders = {
        { -cropWidth, -cropHeight, cropWidth, openingTop }, { -cropWidth, openingBottom, cropWidth, cropHeight },
        { -cropWidth, openingTop, -half, openingBottom }, { half, openingTop, cropWidth, openingBottom },
    }
    for i = 1, #borders do
        local edge = fasteners:CreateTexture(nil, "BACKGROUND")
        if not hasStock or edge:SetTexture(art.portraitParchment) == false then
            edge:SetColorTexture(unpack(paperColor))
        end
        edge:Hide()
        crop[i] = edge
    end
    local primary = fasteners:CreateTexture(nil, "OVERLAY", nil, 2)
    local secondary = fasteners:CreateTexture(nil, "OVERLAY", nil, 2)
    local lipShadow = fasteners:CreateTexture(nil, "OVERLAY", nil, 1)
    local hasLip = lipShadow:SetTexture(art.photoClip) ~= false
    lipShadow:SetVertexColor(INK[1], INK[2], INK[3], 0.28)

    local function Pocket(texture, side, top)
        texture:SetShown(texture:SetTexture(art.photoCorner) ~= false)
        Place(texture, side * (w / 2 - 4), (top and -1 or 1) * (h / 2 - 4), 12, 12)
        texture:SetTexCoord(side < 0 and 0 or 1, side < 0 and 1 or 0, top and 0 or 1, top and 1 or 0)
    end

    local function Fasten()
        local side = mount.side
        secondary:Hide()
        lipShadow:Hide()
        primary:SetVertexColor(1, 1, 1, 1)
        primary:SetTexCoord(0, 1, 0, 1)
        if mount.kind == "pockets" then
            Pocket(primary, side, true)
            Pocket(secondary, -side, false)
        elseif mount.kind == "tape" then
            primary:SetShown(primary:SetTexture(art.photoTape) ~= false)
            primary:SetVertexColor(0.90, 0.83, 0.73, 0.94)
            Place(primary, side * 13, -h / 2, 31, 10)
        else
            local x = side * 5
            local hasClip = primary:SetTexture(art.photoClip) ~= false
            primary:SetShown(hasClip)
            Place(primary, x, -h / 2 - 2, 9.5, 18)
            Place(lipShadow, x + 0.4, -h / 2 + 6.5, 9.5, 3)
            lipShadow:SetTexCoord(0, 1, 0.84, 1)
            lipShadow:SetShown(hasClip and hasLip and not flat)
        end
    end

    function page.RotatePortraitModel(model)
        pcall(function()
            local setRoll = model.SetCameraRoll
            if type(setRoll) ~= "function" then return end
            if not model:HasCustomCamera() then
                if angle == 0 then return end
                model:MakeCurrentCameraCustom()
            end
            -- Roll the lens opposite the print's turn so the subject follows it.
            setRoll(model, -angle)
        end)
    end

    local function Layout()
        local canTurn = not flat and stock.SetVertexOffset ~= nil
        angle = canTurn and math.rad(mount.tilt + ((seed or 0) % 11 - 5) * 0.1) or 0
        plane.Set(angle, 0, 0, canTurn)
        -- The viewport fills the opening's bounding box. Foreground paper
        -- trims it back to the same tilted edges as the scenery.
        viewportSize = imageSize * (math.cos(angle) + math.abs(math.sin(angle)))
        card:SetPoint("TOPLEFT", parent, "TOPLEFT", mount.x, -mount.y)
        Place(shadow, 0.8, 1.5, w, h)
        Place(stock, 0, 0, w, h)
        PlaceExposure(photo)
        PlaceExposure(emulsion)
        PlaceExposure(haze)
        for i, edge in ipairs(crop) do
            local x1, y1, x2, y2 = unpack(borders[i])
            Place(edge, (x1 + x2) / 2, (y1 + y2) / 2, x2 - x1, y2 - y1)
            edge:SetTexCoord(x1 / w + 0.5, x2 / w + 0.5, y1 / h + 0.5, y2 / h + 0.5)
        end
        if iconMask then PlaceUpright(iconMask, imageSize) end
        local file = page.filePortrait or page.portrait
        if file then PlaceExposure(file) end
        for _, slot in ipairs(page.portraitCache or {}) do PlaceExposure(slot.texture) end
        if page.portraitModel then PlaceUpright(page.portraitModel, viewportSize) end
        Fasten()
    end

    function page.SetPortraitMount(key)
        local nextSeed = Surface.Seed(key)
        if seed == nextSeed then return end
        seed = nextSeed
        mount = MOUNTS[seed % #MOUNTS + 1]
        Layout()
    end
    function page.NewPortrait(generated)
        local picture = (generated and development or card):CreateTexture(nil, "ARTWORK")
        PlaceExposure(picture)
        if generated and iconMask then picture:AddMaskTexture(iconMask) end
        picture:Hide()
        return picture
    end
    function page.NewPortraitModel()
        local model = CreateFrame("PlayerModel", nil, card)
        model:Hide()
        if not (type(model.SetPortraitZoom) == "function" and type(model.SetCamDistanceScale) == "function"
            and type(model.FreezeAnimation) == "function") then
            return false
        end
        model:EnableMouse(false)
        model:EnableMouseWheel(false)
        model:SetFrameLevel(card:GetFrameLevel() + 1)
        pcall(function() model:SetKeepModelOnHide(true) end)
        PlaceUpright(model, viewportSize)
        return model
    end
    function page.LayoutPortrait()
        local nextFlat = ns.Setting("flatSheets") == true
        if nextFlat == flat then return end
        flat = nextFlat
        if flat then SetFilmTone(0) end
        haze:SetShown(not flat and emulsion:IsShown())
        Layout()
        local model = page.portraitModel
        if model and model:IsShown() and model:GetAlpha() > 0 then page.RotatePortraitModel(model) end
        PaintPhoto()
    end
    page.portraitCard, page.portraitFasteners, page.portraitPhoto = card, fasteners, photo
    page.portraitDevelopment = development
    Layout()
    page.portrait = page.NewPortrait()
end

local function Build(parent)
    page = {}
    local _, title = J.PageHeading(parent, L["Creatures"])
    page.title = title
    local searchTop = CONTENT.TOP + 26
    page.search = Style.PageSearch(parent, CONTENT.LEFT_X, -searchTop, CONTENT.LEFT_W, L["Search creatures"],
        function() Refresh(false, false) end, Style.STATIONERY.field)
    local sortCenter = searchTop + page.search.holder:GetHeight() + 12
    page.sortedBy = Style.Text(parent, FONT.faded)
    page.sortedBy:SetPoint("LEFT", parent, "TOPLEFT", CONTENT.LEFT_X, -sortCenter)
    page.sortedBy:SetText(L["Sorted by"])
    page.sortButton = Style.Link(parent, FONT.body, function(self)
        MenuUtil.CreateContextMenu(self, Creatures.SortMenu)
    end)
    page.sortButton:SetPoint("LEFT", page.sortedBy, "RIGHT", 5, 0)
    local indexTop = sortCenter + page.sortButton:GetHeight() / 2 + 6
    local rowHeight = 35
    page.index = J.List(parent, rowHeight, math.floor((CONTENT.FOOT - indexTop) / rowHeight),
        BuildCreatureRow, function(row, item)
            row.name:SetText(item.name)
            row:paint()
        end, CONTENT.LEFT_W + SCROLLBAR_SPACE, "TOPLEFT", CONTENT.LEFT_X, -indexTop)
    page.empty = Words(parent, FONT.body, CONTENT.RIGHT_W)
    page.empty:SetPoint("TOPLEFT", CONTENT.RIGHT_X, -CONTENT.TOP)
    page.empty:SetText(L["Creatures you fight or remember will appear here."])
    page.noMatches = Words(parent, FONT.body, CONTENT.LEFT_W - 2 * INDEX_TEXT_INSET)
    page.noMatches:SetPoint("TOPLEFT", CONTENT.LEFT_X + INDEX_TEXT_INSET, -indexTop - 8)
    page.noMatches:SetText(L["No matches."])
    page.detail = CreateFrame("Frame", nil, parent)
    local detail = page.detail
    detail:SetSize(CONTENT.RIGHT_W, CONTENT.RIGHT_H)
    detail:SetPoint("TOPLEFT", CONTENT.RIGHT_X, -CONTENT.RIGHT_TOP)
    BuildPortrait(detail)
    local headingWidth = ROW_WIDTH - PRINT.width - HEADER_GAP
    page.name = Words(detail, FONT.titleSmall, headingWidth)
    page.rank = Words(detail, FONT.secondary, headingWidth)
    page.rank:SetPoint("TOPLEFT", page.name, "BOTTOMLEFT", 0, -RANK_GAP)
    page.note = Words(detail, FONT.noteWritten, headingWidth)
    page.noteAction = Style.Link(detail, FONT.body, function() Creatures.OpenNote(page.profile) end)
    page.noteAction:SetHeight(24)
    page.statsAction = Style.Link(detail, FONT.body, function() Creatures.ToggleStatistics() end)
    page.statsAction:SetHeight(24)
    page.noEncounters = Words(detail, FONT.body, ROW_WIDTH)
    page.noEncounters:SetText(L["No encounters yet."])
    page.measure = Words(detail, FONT.body, ROW_WIDTH)
    page.measure:Hide()
    local rowStride = ICON + GAP
    page.history = J.List(detail, rowStride, math.ceil(CONTENT.RIGHT_H / rowStride) + 2,
        BuildHistoryRow, UpdateHistoryRow, CONTENT.RIGHT_W)
    page.history:SetSmooth(CONTENT.RIGHT_H)
    page.history.pos = 0
end

function Creatures.Page() return page end

function Creatures.ToggleLoot()
    if not page or not page.lootDisclosure then return end
    page.lootExpanded = not page.lootExpanded
    FillHistory(page.profile, true)
    Pad.Refresh()
end

function Creatures.ToggleStatistics()
    if not page or not page.profile or not page.statsAction:IsShown() then return end
    FillHistory(page.profile, true, true)
    Pad.Refresh()
end

function Creatures.Select(key)
    if not page or key == page.selected then return end
    for _, item in ipairs(page.index.data) do
        if item.key == key then
            page.selected = key
            page.index:Refresh()
            FillHistory(item.profile, false)
            Pad.Refresh()
            return
        end
    end
end

J.RegisterPage("creatures", {
    order = 25, ribbon = { colour = "amber", label = L["Creatures"] }, leaf = -3,
    build = function(parent) container = parent end,
    refresh = function()
        if not page then Build(container) end
        Refresh(true)
    end,
    title = function() return page and page.title end,
})

ns.On("SD_CREATURE_HISTORY_CHANGED", function(_, key)
    if page and ns.UI.JournalShowing("creatures") then Refresh(true, key) end
end)

local statDomains = { hunts = true, questObjectiveObservations = true, questEpisodes = true, npcTraining = true,
    tames = true, upgrades = true, levels = true }
ns.On("SD_DIARY_FACTS_CHANGED", function(_, owner, sources)
    if owner ~= ns.ownGUID or not page or not ns.UI.JournalShowing("creatures") then return end
    for _, source in pairs(sources or {}) do
        if source == false or type(source) == "table" and statDomains[source.domain] then Refresh(true); return end
    end
end)

ns.On("SD_DIARY_VIEW_INVALIDATED", function(_, owner)
    if (not owner or owner == ns.ownGUID) and page and ns.UI.JournalShowing("creatures") then Refresh(true) end
end)

ns.On("SD_SETTING_CHANGED", function(_, key)
    if page and key == "flatSheets" then page.LayoutPortrait() end
end)
