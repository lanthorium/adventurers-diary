-- Dated equipment observations for a diary character. Reconfirming the same
-- outfit extends its latest sighting. Returning to an old outfit starts a
-- new entry so that the order of changes is preserved.
local _, ns = ...

local History = {}
ns.GearHistory = History

History.FIRST_SLOT = 1
History.LAST_SLOT = 19

function History.ForPerson(guid)
    return ns.history and ns.history.gearHistory[guid]
end

function History.Forget(guid)
    if guid then ns.history.gearHistory[guid] = nil else wipe(ns.history.gearHistory) end
end

-- Ignore the localized item name and the link's level and specialization
-- fields. These can change without any change to the item itself.
function History.LinkKey(link)
    local payload = type(link) == "string" and link:match("|H(item:[^|]+)|h")
    if not payload then return end
    -- The eight fields through unique ID precede level and specialization.
    local itemFields, modifiers = payload:match(
        "^(item:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*):[^:]*:[^:]*(.*)$")
    return itemFields and itemFields .. modifiers or payload
end

local function ItemKey(item)
    return item and History.LinkKey(item.link)
end

function History.Record(guid, items)
    if ns.dbReadOnly or not next(items) or not ns.Diary.IsDiary(guid) then return end

    local now = ns.Now()
    local owner = ns.SafeGUID(ns.ownGUID)
    local history = ns.ListFor(ns.history.gearHistory, guid)
    local latest = history[#history]
    local same = latest and latest.me == owner
    if same then
        for slot = History.FIRST_SLOT, History.LAST_SLOT do
            if ItemKey(latest.items[slot]) ~= ItemKey(items[slot]) then
                same = false
                break
            end
        end
    end

    if same then
        latest.lastSeen = math.max(latest.lastSeen, now)
    else
        history[#history + 1] = { firstSeen = now, lastSeen = now, items = items, me = owner,
            diaryRecordID = owner and ns.NewJourneyID() or nil }
        ns.History.RecordRevision(owner, history[#history], "gearHistory", { counterpart = guid })
    end
    ns.Touch()
    ns.Fire("SD_GEAR_CHANGED", guid)
end

ns.RegisterStore("gear history", function(guid)
    History.Forget(guid)
    if not guid then return end
    for wearer, rows in pairs(ns.history.gearHistory) do
        for i = #rows, 1, -1 do
            if rows[i].me == guid then table.remove(rows, i) end
        end
        if #rows == 0 then ns.history.gearHistory[wearer] = nil end
    end
end)
