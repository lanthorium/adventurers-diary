-- The creature index, its reading, and the item tooltips are the stops on
-- this spread. The book handles the ribbons and the final Back.
local _, ns = ...
local UI, L = ns.UI, ns.L
local J, Pad = UI.Journal, UI.Pad
local Creatures = J.Creatures
local lootStep = Creatures.lootStep

local scope = {
    layer = 20, parent = "journal",
    host = function() return J.journal end,
    active = function() return UI.JournalShowing("creatures") and Creatures.Page() ~= nil end,
}

local function CreatureKey(key) return "creature:" .. tostring(key) end
local function EncounterKey(record) return "encounter:" .. record.key end

local function Reveal(list, item)
    list:Reveal(item.index)
    return list:RowOf(item.index)
end

local function SeeProfile(key)
    Creatures.Select(key)
    local f = scope.focus
    scope.returnFrom = nil
    f:Remember("index", CreatureKey(key))
    local group = Creatures.Page().showingStats and "stats" or "encounters"
    return f:EnterGroup(group) or f:EnterGroup("note")
end

local function SeeLoot(record)
    scope.loot = record.key
    scope.focus:Remember("loot", nil)
    Pad.Refresh()
    return scope.focus:EnterGroup("loot")
end

local function AddLoot(f, record)
    if record.key ~= scope.loot then return end
    for rowNumber, row in ipairs(record.lootRows) do
        for column = 1, row.lootCount do
            local col, top = column, -rowNumber
            f:Add("loot", {
                key = row.key .. ":" .. col, index = row.index, column = col, ring = true,
                center = function() return col * lootStep, top * lootStep end,
                -- A on an item has no action. Focus uses its native tooltip.
                press = function() end,
            })
        end
    end
end

function scope.build(f)
    local page = Creatures.Page()
    if not page then return end
    if scope.profile ~= page.selected then
        scope.profile, scope.loot, scope.returnFrom = page.selected, nil, nil
        f:Remember("encounters", nil)
        f:Remember("loot", nil)
        f:Remember("stats", nil)
    end
    local search = page.search
    local function StopWriting()
        if search:HasFocus() then search:ClearFocus() end
    end
    local sort = page.sortButton
    f:Group("index", { mode = "list", up = "sort", reveal = function(item)
        local row = Reveal(page.index, item)
        item.frame, item.words = row, row and row.name
    end })
    f:Group("search", { mode = "list", down = "sort" })
    f:Group("sort", { mode = "list", up = "search", down = "index" })
    f:Group("note", { mode = "spatial", left = "index", down = page.showingStats and "stats" or "encounters" })
    f:Group("encounters", { mode = "list", left = "index", up = "note", reveal = function(item)
        local row = Reveal(page.history, item)
        if item.disclosure and row then
            item.frame, item.words, item.subhead = row.disclosure, row.disclosure.label, nil
        else
            item.frame, item.words, item.subhead = row, row and row.outcome, row and row.day
        end
    end })
    f:Group("stats", { mode = "list", left = "index", up = "note", reveal = function(item)
        local row = Reveal(page.history, item)
        item.frame = row
        item.words = row and (item.hasTitle and row.statTitle or row.statDetail)
        item.encloses = row and item.hasTitle and item.hasDetail and row.statDetail or nil
    end })
    f:Group("loot", { mode = "spatial", reveal = function(item)
        local row = Reveal(page.history, item)
        item.frame = row and row.icons[item.column]
    end })
    f:Group("title", { mode = "list" })

    local journal = Pad.Scope("journal")
    if journal and journal.held() then
        StopWriting()
        f:Within("index")
        f:Add("title", { key = "title", words = page.title, enter = function() end, leave = function() end })
        return
    end
    if search.holder:IsShown() then
        f:Add("search", { key = "search", frame = search.holder, press = function()
            if search:HasFocus() then search:ClearFocus() else search:SetFocus() end
        end })
    end
    if sort:IsShown() then
        f:Add("sort", { key = "sort", frame = sort, enter = StopWriting,
            press = function() Pad.Menu.Open(sort, Creatures.SortMenu) end })
    end
    for i, item in ipairs(page.index.data) do
        local key = item.key
        local function Open() return SeeProfile(key) end
        f:Add("index", { key = CreatureKey(key), index = i, clip = page.index, enter = StopWriting,
            press = Open, step = function(dir) return dir == "RIGHT" and Open() end })
    end
    if not f.remembered.index and page.selected then f:Remember("index", CreatureKey(page.selected)) end

    if page.profile and page.noteAction:IsShown() then
        f:Add("note", { key = "creature-note", frame = page.noteAction, words = page.noteAction.label,
            center = function() return 0, 0 end, enter = StopWriting, press = function() page.noteAction:Click() end })
    end
    if page.profile and page.statsAction:IsShown() then
        f:Add("note", { key = "creature-statistics", frame = page.statsAction, words = page.statsAction.label,
            center = function() return 1, 0 end, enter = StopWriting, press = function()
                Creatures.ToggleStatistics()
                scope.returnFrom = page.showingStats and "stats" or "encounters"
                f:EnterGroup(scope.returnFrom)
            end })
    end
    if page.showingStats then
        for i, line in ipairs(page.history.data) do
            f:Add("stats", { key = line.key, index = i, clip = page.history, hasTitle = line.statTitle ~= nil,
                hasDetail = line.statDetail ~= nil, enter = StopWriting, press = function() end })
        end
    end

    local disclosure = page.lootDisclosure
    if disclosure then
        local expanded = #disclosure.lootRows > 0
        local function Toggle()
            Creatures.ToggleLoot()
            if not expanded and page.lootDisclosure then SeeLoot(page.lootDisclosure) end
        end
        f:Add("encounters", {
            key = disclosure.key, index = disclosure.index, clip = page.history,
            disclosure = disclosure.disclosure, enter = StopWriting, press = Toggle,
            step = expanded and function(dir) return dir == "RIGHT" and SeeLoot(disclosure) end or nil,
        })
        AddLoot(f, disclosure)
    end
    if scope.loot == "loot-disclosure" and (not disclosure or #disclosure.lootRows == 0) then
        scope.loot = nil
        if f.group == "loot" then f:Within("encounters") end
    end
    for _, record in ipairs(page.records) do
        local hasLoot = #record.lootRows > 0
        local function Open() return SeeLoot(record) end
        f:Add("encounters", {
            key = EncounterKey(record), index = record.index, clip = page.history,
            hasLoot = hasLoot, enter = StopWriting,
            press = hasLoot and Open or nil,
            step = hasLoot and function(dir) return dir == "RIGHT" and Open() end or nil,
        })
        AddLoot(f, record)
    end
    if #page.index.data == 0 and not search.holder:IsShown() then
        f:Add("title", { key = "title", words = page.title, enter = function() end, leave = function() end })
    elseif f.group == "title" then
        f:Within("index")
    end
end

function scope.back()
    local page = Creatures.Page()
    local f = scope.focus
    local item = f and f:Current()
    if not item then return false end
    if page.search:HasFocus() then
        page.search:ClearFocus()
        return true
    end
    if item.group == "loot" then
        scope.loot = nil
        f:EnterGroup("encounters")
        return true
    end
    if item.group == scope.returnFrom and page.statsAction:IsShown() then
        scope.returnFrom = nil
        Creatures.ToggleStatistics()
        return f:Focus("creature-statistics", "note")
    end
    if item.group == "stats" or item.group == "encounters" or item.group == "note" then
        scope.returnFrom = nil
        return f:EnterGroup("index")
    end
    return false
end

local function Direction(key)
    return function()
        local journal = Pad.Scope("journal")
        if journal and journal.held() then
            journal.keys[key]()
            return true
        end
        return false
    end
end

scope.keys = {
    PADDUP = Direction("PADDUP"), PADDDOWN = Direction("PADDDOWN"),
    PADDLEFT = Direction("PADDLEFT"), PADDRIGHT = Direction("PADDRIGHT"),
}

function scope.legend()
    local item = scope.focus and scope.focus:Current()
    if not item then return {} end
    if item.group == "index" then
        local row = Creatures.Page().index.data[item.index]
        local page = Creatures.Page()
        local encounters = page.selected == row.key and not page.showingStats and #row.profile.encounters > 0
        return { { "PAD1", encounters and L["See encounters"] or L["Open"], main = true } }
    end
    if item.group == "note" then return { { "PAD1", item.frame:GetText(), main = true }, { "PAD2", L["Back to the list"] } } end
    if item.group == "sort" then return { { "PAD1", L["Choose"], main = true } } end
    if item.group == "search" then
        if Creatures.Page().search:HasFocus() then
            return { { "PAD1", L["Done writing"], main = true }, { "PAD2", L["Stop writing"] } }
        end
        return { { "PAD1", L["Write"], main = true } }
    end
    if item.group == "encounters" then
        local back = { "PAD2", scope.returnFrom == "encounters" and L["Back to statistics"] or L["Back to the list"] }
        if item.disclosure then return { { "PAD1", item.disclosure, main = true }, back } end
        if item.hasLoot then return { { "PAD1", L["See loot"], main = true }, back } end
        return { back }
    end
    if item.group == "loot" then
        return { { "PAD2", scope.loot == "loot-disclosure" and L["Back to loot"] or L["Back to encounters"] } }
    end
    if item.group == "stats" then
        return { { "PAD2", scope.returnFrom == "stats" and L["Back to encounters"] or L["Back to the list"] } }
    end
    return {}
end

Pad.RegisterScope("creatures", scope)
