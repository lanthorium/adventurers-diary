-- The first confirmed encounter belongs to the copy equipped at its end.
local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local ns = T.Boot()
local j = ns.Journey.Mine() or ns.Journey.Begin(ns.ownGUID, mock.now - 60, 24)

local original = "Item-1-0-8"
local spare = "Item-1-0-9"
local belt = "Item-1-0-10"
local late = "Item-1-0-11"
local worn = { [13] = original, [6] = belt, [17] = mock.secret("Item-1-0-12") }
local itemAPI = {}
for key, value in pairs(C_Item) do itemAPI[key] = value end
_G.C_Item = itemAPI
itemAPI.DoesItemExist = function(location) return worn[location.slot] ~= nil end
itemAPI.GetItemGUID = function(location) return worn[location.slot] end
_G.ItemLocation = { CreateFromEquipmentSlot = function(_, slot) return { slot = slot } end }

local instanceID, instanceName = 8460, "Hollow Watch"
mock.inInstance, mock.instanceID, mock.instanceName = true, instanceID, instanceName
mock.fire("ZONE_CHANGED_NEW_AREA")

local function Start(id, name)
    mock.now = mock.now + 10
    mock.fire("ENCOUNTER_START", id, name, 1, 5)
end

local function Finish(id, name, success)
    mock.now = mock.now + 10
    mock.fire("ENCOUNTER_END", id, name, 1, 5, success)
end

local function Victory(guid)
    local story = j.gearStories and j.gearStories[guid]
    return story and story.boss
end

Section("failed, unobserved and restricted pulls create no memories for gear")
Finish(8461, "Ash Keeper", 1)
Start(8462, "Gate Keeper")
Finish(8462, "Gate Keeper", 0)
Start(mock.secret(8463), mock.secret("Hidden Keeper"))
Finish(mock.secret(8463), mock.secret("Hidden Keeper"), 1)
Eq(j.gearStories, nil, "only a readable, witnessed victory captures gear")

Section("a confirmed win marks each copy equipped when it ended")
local origin = { kind = "quest", title = "Answer the Watch", time = mock.now - 120 }
j.gearStories = { [belt] = { origin = origin } }
Start(8464, "The Watch Captain")
worn[13] = spare
Finish(8464, "The Watch Captain", 1)
local firstVictory = Victory(spare)
Check(firstVictory, "gear with no earlier diary record can gain its first story")
Eq(firstVictory.name, "The Watch Captain", "which boss fell")
Eq(firstVictory.instanceID, instanceID, "which instance")
Eq(firstVictory.instanceName, instanceName, "the recorded instance name")
Eq(firstVictory.t, mock.now, "the confirmed result's timestamp")
local source = ns.KitKeepsakes.Source(ns.ownGUID, { guid = spare }, mock.now)
Eq(source and source.kind, "encounter", "the exact gear copy has a retained victory source")
local visit = ns.history.instances[firstVictory.visitID]
Eq(source and source.ref, ns.History.Ref(visit, "visits"), "the source points to the recorded visit")
Eq(ns.KitKeepsakes.Source(ns.ownGUID, { guid = original }, mock.now), nil, "the unworn copy has no source")
Eq(Victory(original), nil, "the item unequipped before the win is not credited")
Eq(Victory("Item-1-0-12"), nil, "a restricted item GUID is not used")
Eq(Victory(belt).t, firstVictory.t, "each worn slot is sampled")
Eq(j.gearStories[belt].origin, origin, "an existing item origin survives the kill")

Section("a duplicate signal and a later kill never overwrite the first victory")
worn[14] = original
mock.fire("BOSS_KILL", 8464, "The Watch Captain")
Eq(Victory(original), nil, "a paired duplicate signal does not mark newly equipped items")
Start(8465, "Bell Keeper")
Finish(8465, "Bell Keeper", 1)
Eq(Victory(spare), firstVictory, "the original first victory stays on the same equipped copy")
Eq(Victory(original).name, "Bell Keeper", "a different copy receives its own first victory")

Section("turning off the diary route stops new boss memories")
ns.SetSetting("keepRoute", false)
worn[15] = late
Start(8466, "Tower Keeper")
Finish(8466, "Tower Keeper", 1)
Eq(Victory(late), nil, "an encounter while recording is off does not write gear history")
ns.SetSetting("keepRoute", true)
Eq(Victory(late), nil, "turning recording back on does not backfill the last encounter")
ns.history.instances[firstVictory.visitID] = nil
ns.Touch()
Eq(ns.KitKeepsakes.Source(ns.ownGUID, { guid = spare }, mock.now), nil, "an erased visit does not leave a dangling source")
