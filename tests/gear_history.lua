local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq

local requests, clears = {}, 0
local equipment = {}
local function Item(id, label, level, spec, enchant)
    return {
        link = ("|cffffffff|Hitem:%d:%d:0:0:0:0:0:0:%d:%d:0|h[%s]|h|r"):format(
            id, enchant or 0, level or 2, spec or 0, label),
        icon = 13000 + id, id = id,
    }
end

local function Slot(unit, slot, field)
    local outfit = equipment[UnitGUID(unit)]
    local item = outfit and outfit[slot]
    return item and item[field]
end

_G.CanInspect = function(unit) return UnitExists(unit) and not mock.units[unit].hostile end
_G.CheckInteractDistance = function(unit) return not mock.units[unit].tooFar end
_G.NotifyInspect = function(unit) requests[#requests + 1] = unit end
_G.ClearInspectPlayer = function() clears = clears + 1 end
_G.GetInventoryItemLink = function(unit, slot) return Slot(unit, slot, "link") end
_G.GetInventoryItemTexture = function(unit, slot) return Slot(unit, slot, "icon") end
_G.GetInventoryItemID = function(unit, slot) return Slot(unit, slot, "id") end
_G.hooksecurefunc = function(name, fn)
    if name ~= "NotifyInspect" and name ~= "ClearInspectPlayer" then return end
    local original = _G[name]
    _G[name] = function(...)
        original(...)
        fn(...)
    end
end

local ns = T.Boot()
local who = F.STRANGER.guid
local hat, robe, bow = Item(123, "Linen Cap"), Item(124, "Green Robe"), Item(125, "Short Bow")
local function History(guid)
    return ns.GearHistory.ForPerson(guid or who)
end

local function NextSighting()
    mock.now = mock.now + 65
    mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
end

Section("A nearby person enters the diary")
mock.SetUnit("target", F.STRANGER)
mock.SetUnit("nameplate1", F.STRANGER)
mock.SetUnit("nameplate2", F.GARRICK)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#requests, 0, "bystanders are not inspected")
equipment[who] = { [1] = hat, [5] = robe, [18] = bow }
local _, added = ns.Diary.Add(who, { unit = "target", quiet = true })
Check(added, "saved the new person")
Eq(requests[1], "target", "the diary inspects them while the token is available")
mock.fire("INSPECT_READY", F.GARRICK.guid)
Eq(History(), nil, "an unrelated ready event cannot create a snapshot")
mock.fire("INSPECT_READY", who)
local initial = History()[1]
Eq(initial.firstSeen, mock.now, "saved the first observation date")
Eq(initial.items[1].link, hat.link, "stored the original hyperlink")
Eq(initial.items[1].icon, hat.icon, "stored the actual game icon")
Eq(initial.items[18].link, bow.link, "includes the ranged slot")
Eq(clears, 1, "released the diary's inspection")

Section("An unchanged outfit is confirmed and changes append")
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(#requests, 1, "repeated nameplate event is throttled")
equipment[who][1] = Item(hat.id, "Leinenmütze", 3, 5)
NextSighting()
mock.fire("INSPECT_READY", who)
Eq(#History(), 1, "the localized label and viewing context do not change the outfit")
Eq(initial.lastSeen, mock.now, "confirmation updates the latest observation")
local firstLast = initial.lastSeen

equipment[who] = { [5] = robe }
NextSighting()
mock.fire("INSPECT_READY", who)
Eq(#History(), 2, "taking off an item records a changed outfit")
Eq(History()[2].items[1], nil, "the second outfit has no hat")
Eq(initial.lastSeen, firstLast, "the old outfit keeps its last sighting")
Eq(initial.items[1].link, hat.link, "the old outfit keeps its item")

equipment[who] = { [1] = hat, [5] = robe, [18] = bow }
NextSighting()
mock.fire("INSPECT_READY", who)
Eq(#History(), 3, "putting the first outfit back on is still part of the chronology")

Section("Partial reads and recycled unit tokens cannot rewrite history")
equipment[who] = { [1] = { icon = hat.icon, id = hat.id }, [5] = robe }
NextSighting()
mock.fire("INSPECT_READY", who)
Eq(#History(), 3, "waits for the equipped item's link before writing")
equipment[who][1] = hat
mock.timers[#mock.timers].fn()
Eq(#History(), 4, "the delayed complete reading is saved")
local last = History()[4].lastSeen

NextSighting()
mock.SetUnit("nameplate1", F.GARRICK)
mock.fire("INSPECT_READY", who)
Eq(History()[4].lastSeen, last, "a recycled token cannot confirm the old player")
Eq(History(F.GARRICK.guid), nil, "it does not record the replacement player either")

Section("Normal Inspect takes priority and can fill the diary")
mock.SetUnit("nameplate1", F.STRANGER)
NextSighting()
local clearBefore = clears
NotifyInspect("nameplate2")
mock.fire("INSPECT_READY", who)
Eq(clears, clearBefore, "a stale diary response cannot clear the other inspection")
mock.fire("INSPECT_READY", F.GARRICK.guid)
NotifyInspect("target")
equipment[who][5] = Item(robe.id, "Green Robe", 3, 5, 12)
mock.fire("INSPECT_READY", who)
Eq(#History(), 5, "normal Inspect records an enchant change on the same item")
Eq(clears, clearBefore, "the diary leaves normal Inspect in control")

_G.PlayerSpellsFrame = { IsInspecting = function() return true end }
local before = #requests
NextSighting()
Eq(#requests, before, "the talent inspection keeps the channel after it loads")
_G.PlayerSpellsFrame = nil

Section("Keep, reload and delete use the diary's retention")
ns.SaveDB()
ns.InitDB()
Eq(#History(), 5, "saved outfits survive reopening the diary database")
ns.Diary.Remove(who, "keep")
Eq(#History(), 5, "removing the entry leaves its buffered observations")
ns.Characters.Forget(who)
Eq(History(), nil, "forgetting the character deletes their outfits")

Section("The nearby sweep gives everybody a turn")
local wearers = { F.GARRICK, F.FRIEND, F.PUG, F.STRANGER2 }
mock.SetUnit("nameplate2", nil)
for i, wearer in ipairs(wearers) do
    equipment[wearer.guid] = { [1] = hat }
    ns.Diary.Add(wearer.guid, { quiet = true })
    mock.SetUnit(i <= 3 and ("party" .. i) or "nameplate3", wearer)
end
for i = 1, #wearers do
    mock.now = mock.now + 30
    ns.Nearby.ScanGroup()
    mock.fire("INSPECT_READY", UnitGUID(requests[#requests]))
end
for _, wearer in ipairs(wearers) do
    Check(History(wearer.guid), wearer.name[1] .. " was starved by the earlier unit tokens")
end

Section("An equipment observation belongs to its observing book")
local observer, wearer = ns.ownGUID, F.GARRICK.guid
local prior = History(wearer)[1]
local priorRef = ns.History.Ref(prior, "gearHistory")
Eq(ns.History.Resolve(observer, priorRef).record, prior, "the first observation has an exact source")
ns.ownGUID = F.FRIEND.guid
ns.GearHistory.Record(wearer, prior.items)
ns.ownGUID = observer
local other = History(wearer)[2]
local otherRef = ns.History.Ref(other, "gearHistory")
Check(otherRef and otherRef ~= priorRef, "another observer records the same outfit independently")
Eq(ns.History.Resolve(observer, otherRef), nil, "an observer cannot borrow another book's observation")
ns.Characters.Forget(F.FRIEND.guid)
Eq(#History(wearer), 1, "forgetting an observer removes their observations of other people")
Eq(History(wearer)[1], prior, "forgetting an observer preserves the other book's observation")
