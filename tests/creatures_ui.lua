local T = ...
local ns, mock = T.Boot(), T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local UI, L = ns.UI, ns.L
local J, Pad = UI.Journal, UI.Pad

mock.modelLacks = { SetPortraitZoom = true }

local profiles, native, resolved, requests, draws, failure = {}, {}, {}, {}, {}, {}
ns.CreatureHistory.List = function() return profiles end
ns.CreatureHistory.StatisticsProfiles = function(_, base) return base end
ns.CreatureHistory.Statistics = function() return { quests = {}, loot = { samples = 0, items = {} }, milestones = {}, complete = true } end
ns.Deaths.CardDisplay = function(id, draw)
    if draw then
        requests[id] = (requests[id] or 0) + 1
        if not resolved[id] then
            native[id] = function(display) resolved[id] = display; draw(display) end
        end
    end
    return resolved[id]
end
_G.SetPortraitTextureFromCreatureDisplayID = function(texture, id)
    draws[id] = (draws[id] or 0) + 1
    -- The game's generated portrait is an opaque region, not a file ID
    -- that can be replayed through SetTexture.
    texture.GetTexture = function(self)
        if self.recorded.calls.SetTexture[1] then return "RTPortrait" .. id end
    end
    if not failure[id] then texture:SetTexture(100000 + id) end
end

Section("the creature page starts empty and selects an observed creature")
UI.ShowJournal(nil, "creatures")
local page = J.Creatures.Page()
Check(page.empty:IsShown(), "an empty creature history has no guidance")
Check(not page.detail:IsShown(), "the empty history shows a creature")
Check(not page.sortButton:IsShown(), "the empty history hides the sort control")
local loot, boss = {}, { key = "boss:97", name = "Briar Sentinel", rank = "worldboss",
    displayID = 234, encounters = {} }
for i = 1, 25 do
    loot[i] = { link = ("|cffffffff|Hitem:%d:0|h[Mire relic %d]|h|r"):format(i, i), icon = 300 + i,
        count = i == 1 and 2 or 1 }
end
for i = 1, 30 do
    boss.encounters[i] = { time = mock.now - (31 - i) * 86400, zone = "Quiet Mire",
        subZone = "Fenwatch Span", kind = "attempt" }
end
boss.encounters[30].me = ns.ownGUID
boss.encounters[31] = { time = mock.now, zone = "Quiet Mire", kind = "kill", loot = loot }
local wisp = { key = 881, npcID = 881, name = "Saltmire Wisp", rank = "rare",
    encounters = {
        { time = mock.now - 15, zone = "Quiet Mire", kind = "death" },
        { time = mock.now - 10, zone = "Quiet Mire", kind = "death", me = T.F.GARRICK.guid },
        { time = mock.now - 5, zone = "Quiet Mire", kind = "death", me = ns.ownGUID },
    } }
ns.Characters.Observe(T.F.GARRICK.guid, { first = "Garrick", surname = "Fallow" })
profiles = { boss, wisp }
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(page.selected, boss.key, "the most recent creature is selected")
Eq(page.name:GetText(), ns.Style.Upper(boss.name), "the selected creature's name is missing")
Eq(page.note:GetText(), "I fought it at Fenwatch Span.",
    "the portrait note credits the observed fight and leaves the group defeat to the history")
Eq(page.portrait.recorded.calls.SetTexture[1], 100234, "the game's portrait is missing")
Eq(page.portrait:GetParent():GetParent(), page.portraitCard, "the generated portrait belongs to the paper print")
Check(not page.portraitCard:IsMouseClickEnabled(),
    "the print leaves the page controls reachable")
local attached = page.portrait
ns.SetSetting("flatSheets", true)
Eq(page.portrait, attached, "flattening the print reuses its portrait")
ns.SetSetting("flatSheets", false)
boss.portrait = 40839
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(page.portrait.recorded.calls.SetTexture[1], boss.portrait, "the native encounter portrait is missing")
Check(page.portrait:GetWidth() < page.portraitCard:GetWidth()
    and page.portrait:GetWidth() == page.portrait:GetHeight(), "file art sits in a square opening inside the mount")
boss.portrait = nil
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(draws[234], 1, "the recent generated portrait is reused after showing recorded art")
Eq(#page.records, 31, "some of a long encounter history was lost")
Eq(page.records[1].outcome, L["Defeated"], "newest encounter is not first")
Eq(page.records[31].outcome, L["Fought"], "the oldest encounter is missing")
Check(page.records[1].day == ns.Style.Upper(UI.Format.DayLabel(mock.now)), "the latest date is missing")
Eq(#page.records[1].lootRows, 3, "all item icons fit on the same line or some were lost")

Section("loot details open inline, retaining the chronology and labelling older drops")
local list = page.history
Check(page.lootDisclosure, "a creature with observed loot offers a disclosure")
Eq(#page.lootDisclosure.lootRows, 0, "loot details start collapsed")
local function ToggleLoot()
    list:Reveal(page.lootDisclosure.index)
    local button = list:RowOf(page.lootDisclosure.index).disclosure
    button:GetScript("OnClick")(button)
end
ToggleLoot()
Eq(#page.lootDisclosure.lootRows, 25, "expanded loot lists each observed item")
Eq(#page.records, 31, "expanding loot retains the dated encounters")
Eq(list.data[2].groupLabel, L["Recipient unknown"], "older loot must keep its unknown recipient")
local summaryItem = page.lootDisclosure.lootRows[1]
list:Reveal(summaryItem.index)
local summaryRow = list:RowOf(summaryItem.index)
Eq(summaryRow.itemName:GetText(), "Mire relic 1", "loot shows the item's readable name")
Eq(summaryRow.itemQuantity:GetText(), "2", "loot shows the total quantity")
ToggleLoot()
Eq(#page.lootDisclosure.lootRows, 0, "loot details can be put away again")

Section("the item art, quantity and tooltip come from the observed loot")
local record = page.records[1]
Eq(list.data[record.index + 1].groupLabel, L["Recipient unknown"], "the dated loot says when its recipient is unknown")
list:Reveal(record.lootRows[1].index)
local first = list:RowOf(record.lootRows[1].index).icons[1]
Eq(first.art.recorded.calls.SetTexture[1], loot[1].icon, "the observed icon is missing")
Eq(first.count:GetText(), "2", "the observed quantity is missing")
first:GetScript("OnEnter")(first)
Eq(GameTooltip.link, loot[1].link, "the item's game link is missing")
list:Reveal(page.records[31].index)
Eq(list:RowOf(page.records[31].index).detail:GetText(), "Fenwatch Span, Quiet Mire",
    "the oldest readable row lost its place")
local old = list.pos
boss.encounters[32] = { time = mock.now + 2, zone = "Quiet Mire", kind = "death" }
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(list.pos, old + page.records[1].height, "a new encounter moved the older history being read")

Section("search finds a creature and a delayed portrait cannot replace the current one")
page.search:SetText("wisp")
page.search:GetScript("OnTextChanged")(page.search, true)
Eq(page.selected, wisp.key, "search did not find the named creature")
Eq(page.records[1].outcome, L["Killed you"], "the other creature's history is missing")
Eq(page.records[2].outcome, "Killed Garrick Fallow", "another character's death names that character")
Eq(page.records[3].outcome, "Killed someone (name unknown)", "an old death without evidence does not imply it was yours")
Check(page.note and page.note:IsShown() and page.note:GetText():find("Quiet Mire", 1, true),
    "the current character's encounter appears in a field note beside the portrait")
Check(not page.lootDisclosure, "a creature with no observed loot has no loot control")
Check(native[wisp.npcID], "its native portrait was not requested")

Section("the creature spread fits complete rows and makes room for taller headers")
local function TopOffset(region) return -region.recorded.points[1].args[2] end
local searchAt = page.search.holder.recorded.points[1].args
local indexAt = page.index.recorded.points[1].args
local detailAt = page.detail.recorded.points[1].args
Check(searchAt[1] >= 42 and TopOffset(page.title) >= 28, "the creature controls crowd the outer parchment")
Eq(indexAt[1], searchAt[1], "the index and search must share a left edge")
Check(indexAt[1] + page.index:GetWidth() <= 348, "the creature scrollbar crowds the binding")
Check(page.index.numRows >= 12, "the index leaves room for a dozen complete creature rows")
Check(TopOffset(page.index) + page.index:GetHeight() <= 536,
    "the index stays within the page foot")
Check(detailAt[1] >= 400 and detailAt[1] + list:GetWidth() <= 852,
    "the creature history reaches the binding or the outside edge")
local sortCenter = -page.sortedBy.recorded.points[1].args[4]
local halfSort = page.sortButton:GetHeight() / 2
Check(sortCenter - halfSort > TopOffset(page.search.holder) + page.search.holder:GetHeight()
    and sortCenter + halfSort < TopOffset(page.index), "the sort control clears the search and the index")
local printAt = page.portraitCard.recorded.points[1].args
local printTop, printHeight = -printAt[4], page.portraitCard:GetHeight()
local textTop = TopOffset(page.name)
Check(textTop > printTop, "a short header is vertically inset beside the print")
Check(printAt[3] >= 0 and printAt[3] + page.portraitCard:GetWidth() < page.name.recorded.points[1].args[1],
    "the print stays in the space beside the heading")
local historyTop = TopOffset(list)
Check(historyTop > printTop + printHeight, "the history clears the print")
local noteHeight = page.note.GetStringHeight
page.note.GetStringHeight = function() return 100 end -- simulate a wrapped note
ns.Fire("SD_CREATURE_HISTORY_CHANGED", wisp.key)
Check(TopOffset(list) > historyTop, "a wrapped field note pushes the history down")
Eq(TopOffset(list) + list:GetHeight(), page.detail:GetHeight(), "the history stays within its viewport")
Check(TopOffset(page.detail) + TopOffset(list) + list:GetHeight() <= 536,
    "the encounter history reaches the bottom edge of the parchment")
page.note.GetStringHeight = noteHeight
ns.Fire("SD_CREATURE_HISTORY_CHANGED", wisp.key)
Eq(TopOffset(list), historyTop, "a shorter header gives the history back its room")

page.search:SetText("")
page.search:GetScript("OnTextChanged")(page.search, true)
J.Creatures.Select(boss.key)
native[wisp.npcID](456)
Eq(page.portrait.recorded.calls.SetTexture[1], 100234, "an old request replaced the current portrait")
J.Creatures.Select(wisp.key)
Eq(page.portrait.recorded.calls.SetTexture[1], 100456, "the already resolved display is available on return")
J.Creatures.Select(boss.key)
J.Creatures.Select(wisp.key)
Eq(draws[456], 1, "returning to a recent creature reuses its generated portrait")
Eq(requests[wisp.npcID], 1, "a known display does not start another asynchronous lookup")
J.Creatures.Select(boss.key)

local encounterKey = boss.key
boss.key, boss.npcID = 997, 997
ns.db.creatureHistory.bossNPC[encounterKey] = boss.npcID
profiles = { wisp, boss }
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(page.selected, boss.key, "joining a boss to its observed NPC keeps that creature selected")

Section("controller reaches every encounter and loot icons without pressing the items")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(J.journal)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
local focus = Pad.Scope("creatures").focus
Check(focus:Focus("creature:" .. boss.key, "index"), "the creature is unreachable on controller")
Press("PAD1")
Eq(focus:Current().key, "loot-disclosure", "A did not reach the creature's loot disclosure")
Press("PAD1")
Check(#page.lootDisclosure.lootRows > 0, "A did not expand the loot details")
Eq(GameTooltip.link, loot[1].link, "the expanded loot is reachable with its tooltip")
Press("PAD1")
Eq(GameTooltip.link, loot[1].link, "A on an item does not activate the item")
Press("PADDDOWN")
local focusedLoot = focus:Current().key
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
Eq(focus:Current().key, focusedLoot, "a refresh retains the focused loot")
Press("PAD2")
Eq(focus:Current().key, "loot-disclosure", "B did not return to the loot disclosure")
Press("PAD1")
Eq(#page.lootDisclosure.lootRows, 0, "A did not collapse the loot details")
Press("PADDDOWN")
Press("PADDDOWN")
Press("PAD1")
Eq(focus:Current().group, "loot", "A did not reach the observed loot")
Eq(GameTooltip.link, loot[1].link, "the focused item has no tooltip")
Press("PADDRIGHT")
Eq(GameTooltip.link, loot[2].link, "right did not go to the next item")
Press("PADDDOWN")
Check(GameTooltip.link ~= loot[2].link, "down did not reach the next loot line")
Press("PAD2")
Eq(focus:Current().group, "encounters", "B did not return to the dated encounter")
Check(not GameTooltip.shown, "the tooltip stayed after returning to the encounter")
Press("PAD2")
Eq(focus:Current().group, "index", "B did not return to the creature's index row")

Section("confirmed recipients stay distinct in both loot views")
local scout = { key = 998, name = "Mire Scout", encounters = { {
    time = mock.now, kind = "kill", me = ns.ownGUID, zone = "Quiet Mire", loot = { loot[1], loot[2] },
    lootReceipts = { { link = loot[1].link, count = 1, recipient = ns.ownGUID },
        { link = loot[2].link, count = 1, recipient = T.F.GARRICK.guid } },
} } }
profiles[#profiles + 1] = scout
ns.Fire("SD_CREATURE_HISTORY_CHANGED", scout.key)
J.Creatures.Select(scout.key)
local function LootLabels(first, last)
    local labels = {}
    for i = first, last do
        local line = list.data[i]
        if line.groupLabel then labels[#labels + 1] = line.groupLabel end
    end
    return table.concat(labels, ", ")
end
local expectedLabels = table.concat({ L["You looted"], L["Party looted"], L["Recipient unknown"] }, ", ")
Eq(LootLabels(page.records[1].index + 1, #list.data), expectedLabels,
    "the encounter credits each recipient and shows the remaining unknown loot")
ToggleLoot()
Eq(LootLabels(2, page.records[1].index - 1), expectedLabels,
    "the expandable details keep the same distinctions")
J.Creatures.Select(boss.key)

Section("blank generated portraits can retry and the recent cache stays bounded")
local temporary = { key = 982, displayID = 830, name = "Mire Tick", encounters = boss.encounters }
profiles[#profiles + 1] = temporary
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
failure[830] = true
J.Creatures.Select(temporary.key)
Check(not page.portrait.recorded.calls.SetTexture[1], "a failed draw cannot show the previous creature")
failure[830] = nil
J.Creatures.Select(boss.key)
J.Creatures.Select(temporary.key)
Eq(draws[830], 2, "a blank draw does not poison the portrait cache")
Eq(page.portrait.recorded.calls.SetTexture[1], 100830, "the retried portrait is displayed")

local regions = {}
for i = 1, 15 do
    profiles[#profiles + 1] = { key = 2000 + i, displayID = 8000 + i,
        name = "Wild Marsh Otter " .. i, encounters = temporary.encounters }
end
ns.Fire("SD_CREATURE_HISTORY_CHANGED", temporary.key)
for i = 1, 15 do
    J.Creatures.Select(2000 + i)
    regions[page.portrait] = true
end
local count = 0
for _ in pairs(regions) do count = count + 1 end
Check(count <= 12, "only the twelve most recent generated regions are retained")
J.Creatures.Select(2001)
Eq(draws[8001], 2, "the oldest generated portrait is redrawn when evicted")

Section("creatures can be sorted while keeping the current reading and search")
local prowler = { key = 999, name = "briar prowler", encounters = { {
    time = mock.now - 4, kind = "attempt", zone = "Quiet Mire",
} } }
profiles = { boss, scout, prowler, wisp }
ns.Fire("SD_CREATURE_HISTORY_CHANGED", boss.key)
J.Creatures.Select(boss.key)
list:Reveal(page.records[#page.records].index)
local reading = list.pos
local function IndexNames()
    local names = {}
    for _, row in ipairs(page.index.data) do names[#names + 1] = row.name end
    return table.concat(names, ", ")
end
local function OpenSort()
    page.sortButton:GetScript("OnClick")(page.sortButton)
end
Check(page.sortButton and page.sortButton:IsShown(), "the creature index offers a sort control")
OpenSort()
Check(mock.MenuSelected(L["Last encounter"]), "the existing latest-first order is selected by default")
Eq(IndexNames(), "Briar Sentinel, Mire Scout, briar prowler, Saltmire Wisp", "the default follows recent encounters")
Check(mock.MenuClick(L["Name"]), "the mouse menu offers name order")
Eq(IndexNames(), "briar prowler, Briar Sentinel, Mire Scout, Saltmire Wisp", "name order ignores letter case")
Eq(page.selected, boss.key, "sorting keeps the selected creature")
Eq(list.pos, reading, "sorting keeps the same place in its encounter history")
UI.SetJournalView("people")
UI.SetJournalView("creatures")
Eq(IndexNames(), "briar prowler, Briar Sentinel, Mire Scout, Saltmire Wisp", "name order survives a page turn")
page.search:SetText("briar")
page.search:GetScript("OnTextChanged")(page.search, true)
OpenSort()
Check(mock.MenuSelected(L["Name"]), "the menu marks the active order")
Check(mock.MenuClick(L["First encounter"]), "the mouse menu offers first-encounter order")
Eq(IndexNames(), "Briar Sentinel, briar prowler", "first encounters are earliest first within the search")
Eq(page.search:GetText(), "briar", "sorting leaves the search in place")
Eq(ns.Setting("creatureSort"), "firstEncounter", "the chosen order is saved")

Section("controller reaches the sort from search and returns after choosing")
Check(focus:Focus("search", "search"), "search is reachable before the sort")
Press("PAD1")
Press("PADDDOWN")
Eq(focus:Current().key, "sort", "down from search reaches the sort control")
Check(not page.search:HasFocus(), "moving to the sort ends writing")
mock.contextMenu = nil
Press("PAD1")
Eq(Pad.Top().key, "menu", "A opens the diary's controller menu")
Eq(mock.contextMenu, nil, "the controller uses the diary's own menu")
Press("PAD2")
Eq(focus:Current().key, "sort", "B returns to the sort control")
Press("PAD1")
Press("PADDDOWN")
Press("PAD1")
Eq(IndexNames(), "briar prowler, Briar Sentinel", "controller chooses name order within the search")
Eq(focus:Current().key, "sort", "choosing an order returns focus to the sort control")
Press("PADDDOWN")
Eq(focus:Current().group, "index", "down from sorting returns to the creature list")

page.search:SetText("no creature by that name")
page.search:GetScript("OnTextChanged")(page.search, true)
Check(page.noMatches:IsShown() and page.search.holder:IsShown() and page.sortButton:IsShown(),
    "an unmatched search keeps both index controls available")
OpenSort()
Check(mock.MenuClick(L["Last encounter"]), "the default order remains selectable with no matches")
Check(page.noMatches:IsShown() and not page.detail:IsShown(), "sorting an empty result leaves it empty")

Section("older creature deaths identify victims from exact diary records")
local killAt = mock.now
local deathAt = killAt - 4 * ns.DAY
local place = "Lantern Rest"
local oldProfile = { key = 987, npcID = 987, name = "Mirebound Revenant", rank = "elite", encounters = {
    { time = deathAt - 3, kind = "death", subZone = place },
    { time = deathAt - 2, kind = "death", subZone = place },
    { time = deathAt - 1, kind = "death", subZone = place },
    { time = deathAt, kind = "death", subZone = place },
    { time = killAt, kind = "kill", me = ns.ownGUID, personal = true, subZone = place },
} }
local alt = T.F.PUG.guid
ns.OwnCharacters()[alt] = { first = "Norwood", surname = "Sparks" }
local function SavedDeaths(owner, deaths)
    local route = ns.Journey.For(owner) or ns.Journey.Begin(owner, deathAt - ns.DAY, 20)
    route.deathHistory = {}
    for _, death in ipairs(deaths) do
        local day = date("%Y-%m-%d", death.t)
        local bucket = route.deathHistory[day] or {}
        bucket[#bucket + 1] = death
        route.deathHistory[day] = bucket
    end
end
SavedDeaths(ns.ownGUID, {
    { id = 1, t = deathAt, npcID = 987 },
    { id = 2, t = deathAt - 2, npcID = 987 },
    { id = 3, t = deathAt - 3, npcID = 988 },
})
SavedDeaths(alt, {
    { id = 4, t = deathAt - 1, npcID = 987 },
    { id = 5, t = deathAt - 2, npcID = 987 },
})
profiles = { oldProfile }
page.search:SetText("")
page.search:GetScript("OnTextChanged")(page.search, true)
ns.Fire("SD_CREATURE_HISTORY_CHANGED", oldProfile.key)
Eq(page.selected, oldProfile.key, "the archived creature spread is open")
Eq(page.note:GetText(), "It slew me in Lantern Rest. I fought there again and won.",
    "the field note pairs a recovered death with a later personal victory at the same place")
local function Outcome(index)
    local entry = page.records[index]
    list:Reveal(entry.index)
    return list:RowOf(entry.index).outcome:GetText()
end
Eq(Outcome(2), "Killed you", "the rendered historical row identifies the current character")
Eq(Outcome(3), "Killed Norwood Sparks", "the rendered row names an alt known only to the account")
Eq(Outcome(4), "Killed someone (name unknown)", "conflicting victims do not identify anybody")
Eq(Outcome(5), "Killed someone (name unknown)", "a different creature at the same time is not a match")
Eq(oldProfile.encounters[4].me, nil, "opening the page leaves saved evidence intact")

Section("a creature's standout and full statistics are visible on selection")
local keeper = { key = 1901, npcID = 1901, name = "Lantern Warden", encounters = {}, statsAt = killAt + 32 }
local tame = { key = 1902, npcID = 1902, name = "Lanternfang", encounters = {}, statsAt = killAt }
local statItemName = "Exceptional Saltmire Silk Weaving Instructions"
local stats = {
    memory = "I survived a fight with one of these at 6% health.",
    quests = {
        { kind = "hunt", title = "The Last Lantern in the Flooded Hills of Redbank", t = killAt,
            questID = 1001, item = "Mire Fang", need = 8, kills = 27 },
        { kind = "objective", title = "The Last Lantern in the Flooded Hills of Redbank", t = killAt + 1,
            questID = 1001, objective = "Mirebound Revenants defeated", need = 5, kills = 4,
            personalKills = 3, partyKills = 1, partial = true },
    },
    loot = { samples = 8, items = { {
        link = "|cffffffff|Hitem:371:0|h[" .. statItemName .. "]|h|r", count = 6, corpses = 3,
    } } },
    milestones = {}, complete = false,
    sections = { { key = "combat", title = "Combat records", rows = {
        { key = "combat-speed", title = "Shortest ungrouped victory", detail = "About 12 seconds" },
        { key = "combat-health", title = "Lowest recorded health after combat", detail = "6% health left" },
    } } },
}
local npcStats = { memory = "I learned Lantern weaving from them.", quests = {}, loot = { samples = 0, items = {} }, milestones = {
    { kind = "questTurnIn", title = "The Last Lantern in the Flooded Hills of Redbank", t = killAt, questID = 1001 },
    { kind = "training", title = "Lantern weaving", t = killAt + 32 },
}, complete = true }
local tameStats = { memory = "I tamed one of these. I called it Thimble.", quests = {}, loot = { samples = 0, items = {} },
    milestones = {}, complete = true }
for i = 1, 15 do
    stats.loot.items[#stats.loot.items + 1] = { link = loot[i].link, count = 1, corpses = 1 }
end
-- The mock's font strings have a fixed line height. Supply wrap estimates
-- to exercise the page's actual list measurement with multiline content.
local mockMeasure = page.measure.GetStringHeight
function page.measure:GetStringHeight()
    local height = 0
    local chars = math.max(1, math.floor(self:GetWidth() / 8))
    for line in (self:GetText() .. "\n"):gmatch("([^\n]*)\n") do
        if line ~= "" then height = height + 14 * math.ceil(#line / chars) end
    end
    return height
end
local H = ns.CreatureHistory
H.StatisticsProfiles = function(owner, base)
    Check(owner == ns.ownGUID, "the index uses the current character")
    return { base[1], keeper, tame }
end
H.Statistics = function(owner, id)
    Check(owner == ns.ownGUID, "the detail uses the current character")
    if id == tame.key then return tameStats end
    return id == keeper.key and npcStats or stats
end
for i = 1, 16 do
    oldProfile.encounters[#oldProfile.encounters + 1] = { time = killAt + i, kind = "attempt", subZone = place }
end
ns.Fire("SD_DIARY_FACTS_CHANGED", ns.ownGUID, { added = { domain = "questEpisodes" } })
Check(page.statsAction and page.statsAction:IsShown(), "the creature offers Statistics alongside encounter history")
Eq(page.index.data[1].key, keeper.key, "a recent NPC interaction takes its place in the latest-first index")
J.Creatures.Select(keeper.key)
J.Creatures.Select(oldProfile.key)
Check(page.showingStats, "the right page opens its statistics without a second click")
Eq(page.note:GetText(), stats.memory, "the shared standout appears directly beside the portrait")
Eq(page.statsAction:GetText(), L["See encounters"], "the chronology remains available from the default statistics view")
Eq(TopOffset(list) + list:GetHeight(), page.detail:GetHeight(), "the default statistics sit within the profile pane")

Section("the creature statistics make room for long names and preserve both reading positions")
page.statsAction:Click()
list:Reveal(page.records[#page.records].index)
local encounterPosition = list.pos
Check(encounterPosition > 0, "the encounter fixture scrolls beyond its first page")
page.statsAction:Click()
Check(page.showingStats, "the Statistics link opens the full stats in the same viewport")
local function StatsReading()
    local words = {}
    for i, line in ipairs(list.data) do
        list:Reveal(i)
        local row = list:RowOf(i)
        if line.statTitle then words[#words + 1] = row.statTitle:GetText() end
        if line.statDetail then words[#words + 1] = row.statDetail:GetText() end
    end
    return table.concat(words, "\n")
end
local reading = StatsReading()
Check(reading:find("27 recorded kills", 1, true) and reading:find("Mire Fang", 1, true),
    "the hunt shows its recorded count and tracked item")
Check(reading:find("3 mine, 1 by party members", 1, true) and reading:find("Some kills may be missing", 1, true),
    "objective counts preserve attribution and partial coverage")
Check(reading:find("Mirebound Revenants defeated", 1, true), "the named combat objective distinguishes the same quest title")
Check(reading:find(statItemName, 1, true) and reading:find("3 of 8", 1, true) and reading:find("0.75", 1, true),
    "the item shows its success denominator and mean count")
Check(reading:find("Some archived records are unavailable", 1, true), "missing archive data is visible")
Check(reading:find("Mire relic 15", 1, true) and list.pos > 0, "the viewport can scroll through every item")
Check(reading:find("COMBAT RECORDS", 1, true) and reading:find("About 12 seconds", 1, true)
    and reading:find("6% health left", 1, true), "additional statistics share the scrollable reading surface")
local statsPosition = list.pos
for i, domain in ipairs({ "tames", "upgrades", "levels" }) do
    stats.memory = ("I found a keepsake on one of these and wore it at levels 20 and %d."):format(31 + i)
    ns.Fire("SD_DIARY_FACTS_CHANGED", ns.ownGUID, { added = { domain = domain } })
    Eq(page.note:GetText(), stats.memory, "updated evidence refreshes the header for " .. domain)
    Check(page.selected == oldProfile.key and page.showingStats and list.pos == statsPosition,
        "new evidence preserves the selected creature, active view, and reading position")
end
page.statsAction:Click()
Eq(list.pos, encounterPosition, "closing stats restores exactly the encounter position")
page.statsAction:Click()
Eq(list.pos, statsPosition, "reopening stats restores its independent reading position")
page.statsAction:Click()

Section("the controller reaches stats, their rows, and returns to encounters")
Check(focus:Focus("creature-statistics", "note"), "the Statistics link is reachable by controller")
Press("PAD1")
Eq(focus:Current().group, "stats", "A opens and focuses the Statistics rows")
local firstStat = focus:Current().key
Press("PADDDOWN")
Check(focus:Current().key ~= firstStat, "down moves between statistics")
for _ = 1, #list.data do Press("PADDDOWN") end
local current = focus:Current()
Check(current.group == "stats" and current.words:GetText() == "Lowest recorded health after combat",
    "the controller walks from the first row to the final added statistic")
Press("PAD2")
Eq(focus:Current().key, "creature-statistics", "B restores the control used to open stats")
Check(not page.showingStats, "B returns to encounters")

Section("the controller opens the default creature statistics directly")
J.Creatures.Select(keeper.key)
Check(focus:Focus("creature:" .. oldProfile.key, "index"), "the creature is selectable without entering stats first")
Press("PAD1")
Eq(focus:Current().group, "stats", "selecting the creature lands in its default statistics")
Press("PAD2")
Eq(focus:Current().group, "index", "B returns directly to the index from the default view")
Check(page.showingStats, "leaving the default view for the index keeps the visible statistics in place")
Check(focus:Focus("creature-statistics", "note"), "the encounter control is reachable on the default statistics view")
Press("PAD1")
Eq(focus:Current().group, "encounters", "A on See encounters reaches the chronology")
Press("PAD2")
Eq(focus:Current().key, "creature-statistics", "B returns to the view control from the chronology")
Check(page.showingStats, "B restores the prior statistics view")

Section("a milestone-only NPC appears in the index and opens its milestones directly")
Check(focus:Focus("creature:" .. keeper.key, "index"), "the milestone-only NPC is selectable")
Press("PAD1")
Eq(page.selected, keeper.key, "controller chooses the NPC from the index")
Check(page.showingStats and not page.noEncounters:IsShown(), "the NPC opens milestones without an empty encounter view")
Eq(page.note:GetText(), npcStats.memory, "the NPC's standout also appears in the portrait header")
reading = StatsReading()
Check(reading:find("Turned in", 1, true) and reading:find("Learned", 1, true)
    and reading:find("Lantern weaving", 1, true), "confirmed quest and training milestones are both visible")
Press("PAD2")
Eq(focus:Current().group, "index", "B returns from an NPC's milestones to the index")
J.Creatures.Select(tame.key)
Eq(page.note:GetText(), tameStats.memory, "tame memories are visible directly on the profile")
Check(not page.noEncounters:IsShown(), "a visible tame memory has no misleading encounter empty state")
page.measure.GetStringHeight = mockMeasure
