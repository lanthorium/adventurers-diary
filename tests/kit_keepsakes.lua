local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local me, other = ns.ownGUID, T.F.STRANGER.guid
local Kit = ns.KitKeepsakes

local function Link(id, suffix, name)
    return ("|cff1eff00|Hitem:%d::::::%s::::::|h[%s]|h|r"):format(id, suffix or "", name)
end
local green = Link(88001, 3, "Trailguard's Ring")
local blue = Link(88001, 7, "Trailguard's Ring")
local cloak = Link(88002, nil, "Ferry Cloak")
local helm = Link(88003, nil, "Hillwatch Helm")
local copy1, copy2 = "Item-1-0-88001", "Item-1-0-88002"
local slots, tips, requested = {}, {}, {}
local function At(location) return slots[location.slot] end
_G.ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end }
_G.GetInventoryItemLink = function(_, slot) return slots[slot] and slots[slot].link end
_G.GetInventoryItemID = function(_, slot) return slots[slot] and slots[slot].id end
local api = setmetatable({
    DoesItemExist = function(location)
        local item = At(location)
        if item and item.restricted then return mock.secret(true) end
        return item ~= nil
    end,
    GetItemGUID = function(location) return At(location).guid end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
}, { __index = C_Item })
_G.C_Item = api
_G.C_TooltipInfo = { GetInventoryItem = function(_, slot)
    local response = tips[slot]
    if type(response) == "function" then return response() end
    return response
end, GetHyperlink = function(link)
    if link == cloak then return { id = 88002, lines = { { leftText = "Soft leather" } } } end
end }
local function Ring(link, guid) return { id = 88001, link = link, guid = guid } end
local function Tip(link, guid, id, effect)
    return { hyperlink = link, guid = guid, id = id,
        lines = { { leftText = "|cff77ff77" .. effect .. "|r", rightText = "Unique" } } }
end

T.Section("keeping a kit reads the current character and timestamps the observation")
Check(Kit and Kit.Capture, "the equipment keepsake capture is available")
local at = mock.now
local old = ns.DayStart(at - ns.DAY * 4)
local outing = { day = old, ref = old + 10, entryRef = "e:51" }
Check(ns.JournalMemories.SetOutingNote(me, old, outing.ref, "My earlier outing.", outing.entryRef),
    "give the old book an independent outing note")
ns.db.schema = 18
ns.db.graph.annotations.kitKeepsakes = nil
ns.InitDB()
Eq(ns.db.schema, 19, "the previous diary schema opens with the new collection")
Eq(#Kit.List(me), 0, "migration cannot backfill equipment")
Eq(ns.JournalMemories.GetOuting(me, old, outing.ref, outing.entryRef).note, "My earlier outing.",
    "the old note keeps its exact owner, date and text")
slots[1] = { id = mock.secret(88003), link = mock.secret(helm), restricted = true }
slots[2] = { id = 88003 }
slots[3] = { id = 88002, link = cloak }
slots[11], slots[12], slots[13] = Ring(green, copy1), Ring(green), Ring(green)
tips[11] = Tip(green, copy1, 88001, "+2 Stamina")
tips[12] = Tip(green, nil, 88001, "+2 Stamina")
tips[13] = Tip(green, nil, 88001, "+2 Stamina")
local first = Kit.Capture(me, outing)
Check(first, "capture creates a keepsake through the active diary")
Eq(first.at, at, "the timestamp is when Keep was invoked")
Eq(first.day, Kit.Day(at), "the calendar shows the actual capture date")
Eq(first.association.day, old, "an older outing is kept as an association")
Eq(#Kit.List(me, old), 0, "the old date does not claim a historical observation")
Eq(Kit.ForOuting(me, old, outing.ref, outing.entryRef)[1], first, "the older outing can reopen the observation")
Eq(Kit.ForOuting(me, old, outing.ref, "e:56")[1], nil, "an unrelated outing at the same time does not borrow the link")
Eq(Kit.ForOuting(me, old, outing.ref + 1, "e:56", { ["e:51"] = true })[1], first,
    "an outing alias can reopen a kit after a durable relabel")
Eq(first.slots[1].state, "unknown", "restricted data is not an empty slot")
Eq(first.slots[2].state, "partial", "an uncached occupied slot remains occupied")
Eq(first.slots[2].id, 88003, "known type stays readable without cached metadata")
Eq(first.slots[3].name, "Ferry Cloak", "the captured item name comes from its original link")
Eq(first.slots[3].lines[1], "Soft leather", "a tooltip requested by the exact item link can supply readable text")
Eq(first.slots[5].state, "empty", "positive evidence establishes an empty slot")
Eq(first.slots[11].state, "readable", "the matching tooltip was captured")
Eq(first.slots[11].link, green, "the original link is saved verbatim")
Check(first.slots[11].lines[1]:find("+2 Stamina", 1, true), "tooltip effect is captured as text")
Check(first.slots[11].lines[1]:find("Unique", 1, true), "tooltip right-column evidence is preserved")
Check(not first.slots[11].lines[1]:find("|c", 1, true), "tooltip markup is stripped")
Check(requested[88003], "an uncached known item is requested for a subsequent capture")
Eq(#Kit.List(other), 0, "another character cannot see the keepsake")
Eq(Kit.Capture(other), nil, "capture is restricted to the native player")
local dates = {}
for _, day in ipairs(ns.JournalMemories.Dates(me)) do dates[day] = true end
Check(dates[first.day], "the date survives with equipment evidence alone")

T.Section("delayed data and swaps cannot edit the first observation")
mock.now = at + ns.DAY
slots[1] = { id = 88003, link = helm }
slots[2] = { id = 88003, link = helm }
tips[2] = Tip(helm, nil, 88003, "Plate")
slots[3], slots[5] = nil, { id = 88002, link = cloak }
slots[11], slots[12], slots[13], slots[14] = Ring(green, copy2), Ring(blue), Ring(green), Ring(green)
tips[11] = Tip(green, copy1, 88001, "Late text for the previous copy")
tips[12] = Tip(green, nil, 88001, "Late text for the previous variant")
tips[14] = function()
    slots[14] = Ring(blue)
    return Tip(green, nil, 88001, "Tooltip read while the slot changed")
end
mock.fire("ITEM_DATA_LOAD_RESULT", 88003, true)
Eq(first.slots[2].link, nil, "late item data never mutates the earlier keepsake")
local second = Kit.Capture(me)
Check(second and second.id ~= first.id, "retry saves another dated observation")
Eq(second.slots[2].state, "readable", "retry saves evidence now ready")
Eq(second.slots[11].lines, nil, "a late tooltip for a different copy is rejected")
Eq(second.slots[12].lines, nil, "a late tooltip for a different variant is rejected")
Eq(second.slots[14].lines, nil, "a slot swap during the read rejects the tooltip")

T.Section("comparison uses only what each endpoint establishes")
local changes = {}
for _, result in ipairs(Kit.Compare(me, first.id, second.id)) do changes[result.slot] = result.status end
Eq(changes[1], "unknown", "unknown versus occupied is uncomparable")
Eq(changes[2], "same-type", "a missing variant prevents variant equality")
Eq(changes[3], "removed", "a formerly occupied slot is empty at the later endpoint")
Eq(changes[5], "equipped", "an empty slot is occupied at the later endpoint")
Eq(changes[11], "copy", "identical item types may have different observed copies")
Eq(changes[12], "variant", "different variants are visible even when copy identity was unavailable")
Eq(changes[13], "same-variant", "matching variants with no GUIDs do not establish the same copy")
Eq(Kit.Compare(other, first.id, second.id), nil, "comparison respects owner isolation")

T.Section("unavailable slots and interrupted reads stay explicit")
mock.fire("PLAYER_LEAVING_WORLD")
local unavailable = Kit.Capture(me)
for _, slot in ipairs(ns.Upgrades.SLOTS) do
    Eq(unavailable.slots[slot].state, "unknown", "a loading screen hides the slot state")
end
mock.fire("PLAYER_ENTERING_WORLD")
tips[11] = function()
    mock.SetUnit("player", T.F.STRANGER)
    return Tip(green, copy2, 88001, "Another character's gear")
end
Eq(Kit.Capture(me), nil, "a capture that loses the observed player cannot be saved")
mock.SetUnit("player", T.F.SELF)
Check(Kit.Remove(me, unavailable.id), "remove the selected unavailable observation independently")

T.Section("saved observations reload, retain notes, and delete independently")
Check(Kit.SetNote(me, first.id, "My spare ring | and cloak."), "write on the selected keepsake")
ns.InitDB()
Eq(Kit.List(me)[1].id, second.id, "the newer capture is first after reload")
Eq(Kit.Get(me, first.id).note, "My spare ring | and cloak.", "the authored note and original observation persist")
Eq(Kit.Get(me, first.id).slots[11].guid, copy1, "the saved instance evidence persists")
Check(not Kit.Remove(other, first.id), "another character cannot delete the observation")
Check(Kit.Remove(me, first.id), "delete only the selected kit")
Eq(Kit.Get(me, first.id), nil, "the selected observation is gone")
Eq(#Kit.ForOuting(me, old, outing.ref, outing.entryRef), 0, "the previous association disappears with it")
Eq(Kit.List(me)[1].id, second.id, "the other observation is still saved")
Eq(Kit.Compare(me, first.id, second.id), nil, "a deleted comparison endpoint cannot be reopened")
ns.WipeData()
Eq(#Kit.List(me), 0, "wiping the diary removes the saved kit")

T.Section("the calendar date remains the capture date across clock changes")
local springAfternoon = os.time({ year = 2026, month = 3, day = 8, hour = 15 })
local springMidnight = os.time({ year = 2026, month = 3, day = 8, hour = 0 })
Eq(Kit.Day(springAfternoon), springMidnight, "the midnight follows the civil date even when the clock advanced")
