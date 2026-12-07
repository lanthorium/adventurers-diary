-- A local developer recording. The replay driver reads these rows as
-- data from SavedVariables. This addon uses its own store and APIs.
local _, recorder = ...
local MAX_ROWS, MAX_BYTES = 90000, 36 * 1024 * 1024
local ARCHIVE_ROWS, ARCHIVE_BYTES = 270000, 72 * 1024 * 1024
local MAX_MS = 24 * 3600 * 1000
local MAX_QUESTS, MAX_OBJECTIVES = 128, 8
local QUEST_REFRESH = 5000
local missing = "~"
local isSecret = issecretvalue
local active
local frame = CreateFrame("Frame")

local EVENTS = {
    "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_REMOVED", "QUEST_TURNED_IN",
    "PLAYER_LEVEL_UP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD", "PLAYER_UNGHOST", "PLAYER_ALIVE", "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
    "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "GROUP_ROSTER_UPDATE",
    "TRADE_SKILL_CRAFT_BEGIN", "TRADE_SKILL_ITEM_CRAFTED_RESULT",
    "UPDATE_TRADESKILL_CAST_STOPPED", "TRADE_SKILL_CLOSE", "TRADE_SHOW", "TRADE_CLOSED",
    "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED", "TRADE_ACCEPT_UPDATE",
    "UI_INFO_MESSAGE", "CHAT_MSG_LOOT",
}

local function Print(words)
    local message = "Adventurers Diary Recorder: " .. words
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(message)
    else print(message) end
end

local function Plain(value)
    if not isSecret or not isSecret(value) then return value end
end

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
    if ok then
        return Plain(a), Plain(b), Plain(c), Plain(d), Plain(e), Plain(f), Plain(g), Plain(h)
    end
end

if recorder then recorder.Print, recorder.Read = Print, Read end

local function Number(value)
    value = Plain(value)
    if type(value) == "number" and value == value and math.abs(value) <= 1e15 then return value end
end

local function Integer(value)
    value = Number(value)
    if value and value >= 0 and value % 1 == 0 then return value end
end

local function Num(value)
    value = Number(value)
    if not value then return missing end
    -- Eight decimals preserve the coordinate reads with an ASCII decimal
    -- representation while keeping the SavedVariables rows simple to parse.
    if value % 1 == 0 then return ("%.0f"):format(value) end
    return (("%.8f"):format(value):gsub("0+$", ""):gsub("%.$", ""))
end

local function EventArg(value, signed)
    value = Number(value)
    if value and value % 1 == 0 and (signed or value >= 0) then return Num(value) end
    return missing
end

local function Coordinate(value, max)
    value = Number(value)
    return Num(value and math.abs(value) <= max and value or nil)
end

local function Flag(value)
    value = Plain(value)
    if type(value) ~= "boolean" then return missing end
    return value and "1" or "0"
end

local function Text(value)
    value = Plain(value)
    if type(value) ~= "string" or #value > 512 then return missing end
    return (value:gsub("[^A-Za-z0-9._%-]", function(ch)
        return ("%%%02X"):format(ch:byte())
    end))
end

local function Stamp(session)
    local now = Number(Read(GetTime))
    local elapsed = now and math.floor((now - session.started) * 1000 + 0.5)
    local timed = elapsed and elapsed >= session.ms
    if timed then session.ms = elapsed
    else session.clockGap = true end
    return session.ms, timed == true
end

local function Register(watcher, event)
    local ok, registered = pcall(watcher.RegisterEvent, watcher, event)
    if not ok then return "failed" end
    if isSecret and isSecret(registered) then return "unreadable" end
    if registered == false then return "rejected" end
    if registered == nil or registered == true then return "accepted" end
    return "unreadable"
end

local function GetXY(position)
    return position:GetXY()
end

local function State(ms)
    local map, x, y
    local mapAPI = Plain(C_Map)
    if type(mapAPI) == "table" then
        map = Integer(Read(mapAPI.GetBestMapForUnit, "player"))
        local position = map and Read(mapAPI.GetPlayerMapPosition, map, "player")
        if position ~= nil then x, y = Read(GetXY, position) end
    end
    local worldY, worldX, _, worldID = Read(UnitPosition, "player")
    local inside, instanceType = Read(IsInInstance)
    local instanceName, instanceID
    if inside == false then
        instanceType = "none"
    elseif inside == true then
        local name, kind, _, _, _, _, _, id = Read(GetInstanceInfo)
        instanceName, instanceID = name, id
        if instanceType == nil then instanceType = kind end
    else
        instanceType = nil
    end
    return table.concat({ "S", Num(ms), Num(map), Coordinate(x, 2), Coordinate(y, 2),
        Coordinate(worldX, 10000000), Coordinate(worldY, 10000000), Num(Integer(worldID)),
        Text(Read(GetZoneText)), Text(Read(GetSubZoneText)), Num(Integer(Read(UnitLevel, "player"))),
        Flag(Read(IsResting)), Flag(Read(UnitIsDeadOrGhost, "player")), Flag(Read(UnitIsGhost, "player")),
        Flag(Read(UnitAffectingCombat, "player")), Text(instanceType), Num(Integer(instanceID)), Text(instanceName),
        Flag(Read(UnitIsAFK, "player")), Flag(Read(UnitOnTaxi, "player")), Flag(Read(UnitIsFeignDeath, "player")),
    }, "|")
end

local function Objectives(api, id, title, rows)
    local list = Read(api.GetQuestObjectives, id)
    local count = type(list) == "table" and #list <= MAX_OBJECTIVES and #list or nil
    if count then
        for i = 1, count do
            if type(Plain(list[i])) ~= "table" then count = nil; break end
        end
    end
    rows[#rows + 1] = table.concat({ "L", Num(id), Text(title), Num(count) }, "|")
    for i = 1, count or 0 do
        local objective = Plain(list[i])
        rows[#rows + 1] = table.concat({ "O", Text(objective.type), Text(objective.text),
            Num(Integer(objective.numFulfilled)), Num(Integer(objective.numRequired)), Flag(objective.finished) }, "|")
    end
end

local function QuestLog()
    local api = Plain(C_QuestLog)
    if type(api) ~= "table" then return missing, {} end
    local count = Integer(Read(api.GetNumQuestLogEntries))
    if not count or count > MAX_QUESTS then return missing, {} end
    local rows, n = {}, 0
    for i = 1, count do
        local entry = Read(api.GetInfo, i)
        local header = type(entry) == "table" and Plain(entry.isHeader)
        if type(entry) ~= "table" or header == nil then return missing, {} end
        if header == false then
            local id = Integer(entry.questID)
            if not id or id == 0 then return missing, {} end
            n = n + 1
            Objectives(api, id, entry.title, rows)
        elseif header ~= true then
            return missing, {}
        end
    end
    return Num(n), rows
end

local function AddQuestLog(session, rows, ms)
    local result, body = QuestLog()
    local fingerprint = result .. "\n" .. table.concat(body, "\n")
    session.questAt = ms
    if fingerprint == session.quest then return end
    session.quest = fingerprint
    rows[#rows + 1] = "Q|" .. Num(ms) .. "|" .. result
    for _, row in ipairs(body) do rows[#rows + 1] = row end
end

local function MemberID(session, guid, ownGUID)
    if type(guid) ~= "string" or not guid:match("^Player%-") then return end
    if guid == ownGUID then return 0 end
    local id = session.members[guid]
    if not id then
        session.memberCount = session.memberCount + 1
        id = session.memberCount
        session.members[guid] = id
    end
    return id
end

local function AddGroup(session, rows, ms)
    local grouped, raid = Read(IsInGroup), Read(IsInRaid)
    local size = Integer(Read(GetNumGroupMembers))
    if size and size > 40 then size = nil end

    local members = {}
    if grouped ~= false then
        local ownGUID = Read(UnitGUID, "player")
        local prefix = raid == true and "raid" or "party"
        for slot = 1, raid == true and 40 or 4 do
            local unit = prefix .. slot
            -- Without a readable own GUID a raid slot could be the player.
            local id = (ownGUID or prefix ~= "raid") and Read(UnitExists, unit) == true
                and MemberID(session, Read(UnitGUID, unit), ownGUID)
            if id and (id ~= 0 or prefix == "raid") then
                local _, class, classID = Read(UnitClass, unit)
                members[#members + 1] = table.concat({ "M", Num(slot), Num(id),
                    Flag(Read(UnitIsVisible, unit)), Flag(Read(UnitIsInMyGuild, unit)),
                    Num(Integer(Read(UnitLevel, unit))), Text(class), Num(Integer(classID)),
                    Flag(Read(UnitIsDeadOrGhost, unit)) }, "|")
            end
        end
    end

    local header = table.concat({ Flag(grouped), Flag(raid), Num(size), Num(#members) }, "|")
    local fingerprint = header .. "\n" .. table.concat(members, "\n")
    if fingerprint == session.group then return end
    session.group = fingerprint
    rows[#rows + 1] = "G|" .. Num(ms) .. "|" .. header
    for _, row in ipairs(members) do rows[#rows + 1] = row end
end

local function Positive(value)
    value = Integer(value)
    return value and value > 0 and value or nil
end

local function Public(value)
    value = Plain(value)
    if type(value) == "string" and not value:find("Player-", 1, true) and not value:find("Item-", 1, true)
        and not value:find("[%c|]") then return value end
end

local function ItemLink(link, fallback)
    link = Plain(link)
    if type(link) ~= "string" or #link > 512 then return end
    -- The production handlers need the item and its display name. Leave the
    -- optional payload fields, which can contain identifiers, in the client.
    local id, name = link:match("|Hitem:(%d+)[^|]*|h%[([^]|]+)%]|h")
    id, name = tonumber(id), Public(name)
    if id and name and (not fallback or fallback == id) then return id, name end
end

local colours = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3,
    a335ee = 4, ff8000 = 5, e6cc80 = 6, ["00ccff"] = 7 }

-- The standalone recorder cannot use the addon's format reader. Match only
-- the client's anchored receipt strings, including positional arguments.
local function Receipt(formatString, message)
    if type(formatString) ~= "string" or formatString == "" then return end
    local pattern, order, index = {}, {}, 1
    while index <= #formatString do
        local _, finish, position, conversion = formatString:find("^%%(%d?)%$?([sd])", index)
        local char = formatString:sub(index, index)
        if formatString:sub(index, index + 1) == "%%" then
            pattern[#pattern + 1], index = "%%", index + 2
        elseif finish then
            order[#order + 1] = tonumber(position) or #order + 1
            pattern[#pattern + 1] = conversion == "d" and "(%d+)" or "(.+)"
            index = finish + 1
        else
            pattern[#pattern + 1] = char:find("[%^%$%(%)%%%.%[%]%*%+%-%?]") and "%" .. char or char
            index = index + 1
        end
    end
    if #order == 0 then return end
    local found, values = { message:match("^" .. table.concat(pattern) .. "$") }, {}
    if #found ~= #order then return end
    for i, position in ipairs(order) do values[position] = found[i] end
    return values
end

if recorder then recorder.Receipt = Receipt end

local function ReadLoot(session, message, ...)
    message = Plain(message)
    if type(message) ~= "string" or #message > 1024 then return end
    local mine = Receipt(LOOT_ITEM_SELF_MULTIPLE, message) or Receipt(LOOT_ITEM_SELF, message)
    local receipt = mine or Receipt(LOOT_ITEM_MULTIPLE, message) or Receipt(LOOT_ITEM, message)
    if not receipt then return end
    local link = receipt[mine and 1 or 2]
    local id, name = ItemLink(link)
    if not id then return end
    local own = Read(UnitGUID, "player")
    local actor = own and (mine and 0 or MemberID(session, Plain((select(11, ...))), own))
    if actor == nil or (not mine and actor == 0) then return end
    local count = Positive(tonumber(receipt[mine and 2 or 3])) or 1
    local quality = Integer(tonumber(link:match("|cn[^:|]-IQ(%d+):")))
    local colour = link:match("|c%x%x(%x%x%x%x%x%x)")
    quality = quality or (colour and colours[colour:lower()])
    if quality and quality > 8 then quality = nil end
    return { id = id, name = name, count = count, owner = actor, quality = quality }
end

local damage = { SWING_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, RANGE_DAMAGE = true,
    DAMAGE_SHIELD = true, DAMAGE_SPLIT = true, ENVIRONMENTAL_DAMAGE = true }
local hazards = { DROWNING = true, FALLING = true, FATIGUE = true, FIRE = true, LAVA = true, SLIME = true }

local function AddRecap(session, rows, ms)
    if not session.deathAt or ms - session.deathAt > 15000 then return end
    local own, api = Read(UnitGUID, "player"), Plain(C_DeathRecap)
    local events = own and type(api) == "table" and Read(api.GetRecapEvents) or nil
    local hits = {}
    if type(events) == "table" and #events <= 32 then
        for _, raw in ipairs(events) do
            local hit = Plain(raw)
            if type(hit) == "table" and Plain(hit.destGUID) == own then
                local kind, at = Plain(hit.event), Number(hit.timestamp)
                local guid = Plain(hit.sourceGUID)
                if at and at >= session.epoch - 30 and at <= session.epoch + MAX_MS / 1000 + 30 and damage[kind] then
                    local npcID = type(guid) == "string" and Positive(tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")))
                    local source, alias
                    if npcID then
                        source = "npc"
                        alias = session.creatures[guid]
                        if not alias then
                            session.creatureCount = session.creatureCount + 1
                            alias = session.creatureCount
                            session.creatures[guid] = alias
                        end
                    elseif guid then
                        alias = MemberID(session, guid, own)
                        source = alias and "player" or nil
                    end
                    local environment = Plain(hit.environmentalType)
                    local name = Plain(hit.sourceName)
                    local nameEvidence = source == "player" and Flag(type(name) == "string") or Text(npcID and Public(name))
                    hits[#hits + 1] = table.concat({ "H", Num(at), kind, Text(source), Num(npcID), Num(alias),
                        nameEvidence, Text(Public(hit.spellName)),
                        Text(hazards[environment] and environment), Flag(hit.causedDeath), Num(Number(hit.overkill)) }, "|")
                end
            end
        end
    end
    local fingerprint = table.concat(hits, "\n")
    if session.recap == fingerprint then return end
    session.recap = fingerprint
    rows[#rows + 1] = "D|" .. Num(ms) .. "|" .. Num(#hits)
    for _, hit in ipairs(hits) do rows[#rows + 1] = hit end
end

local function AliasCopy(session, guid)
    guid = Plain(guid)
    if type(guid) ~= "string" or not guid:match("^Item%-%w[%w%-]*$") then return end
    local alias = session.items[guid]
    if not alias then
        session.itemCount = session.itemCount + 1
        alias = session.itemCount
        session.items[guid] = alias
    end
    return alias
end

local crafting = { TRADE_SKILL_CRAFT_BEGIN = true, TRADE_SKILL_ITEM_CRAFTED_RESULT = true,
    UPDATE_TRADESKILL_CAST_STOPPED = true, TRADE_SKILL_CLOSE = true }
local trade = { TRADE_SHOW = true, TRADE_CLOSED = true, TRADE_PLAYER_ITEM_CHANGED = true,
    TRADE_TARGET_ITEM_CHANGED = true, TRADE_MONEY_CHANGED = true, TRADE_ACCEPT_UPDATE = true, UI_INFO_MESSAGE = true }
local completeTrade, cancelledTrade = LE_GAME_ERR_TRADE_COMPLETE or 251, LE_GAME_ERR_TRADE_CANCELLED or 250

local function AddCraft(session, rows, ms, event, first)
    if event == "TRADE_SKILL_CRAFT_BEGIN" then
        local id, api = Positive(first), Plain(C_TradeSkillUI)
        if not id then return end
        api = type(api) == "table" and api or {}
        local info, output = Read(api.GetRecipeInfo, id), Read(api.GetRecipeOutputItemData, id)
        local profession = Read(api.GetProfessionInfoByRecipeID, id)
        info, output, profession = type(info) == "table" and info or {},
            type(output) == "table" and output or {}, type(profession) == "table" and profession or {}
        rows[#rows + 1] = table.concat({ "W", Num(ms), Num(id), Text(Public(info.name)), Flag(info.learned),
            Num(Positive(output.itemID) or ItemLink(output.hyperlink)), Text(Public(profession.professionName)),
            Num(Positive(profession.professionID)) }, "|")
    elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then
        local data = Plain(first)
        if type(data) ~= "table" or (isSecret and (isSecret(data.firstCraftReward) or isSecret(data.isEnchant)
            or isSecret(data.quantity))) or Plain(data.firstCraftReward) == true or Plain(data.isEnchant) == true then return end
        local explicit = Positive(data.itemID)
        local id, name = ItemLink(data.hyperlink, explicit)
        if Plain(data.hyperlink) and not id then return end
        id = explicit or id
        if not id then return end
        local item = Plain(C_Item)
        item = type(item) == "table" and item or {}
        rows[#rows + 1] = table.concat({ "C", Num(ms), Num(id), Text(name), Num(Positive(data.quantity)),
            Num(AliasCopy(session, data.itemGUID)), Num(Positive(data.operationID)),
            Num(Positive(Read(item.GetItemMaxStackSizeByID, id))), Flag(Read(item.IsEquippableItem, id)) }, "|")
    else
        rows[#rows + 1] = "E|" .. Num(ms) .. "|" .. event .. "|~|~|~|~"
    end
end

local function TradeItems(session, items, direction, getInfo, getLink, changed, cursor)
    for slot = 1, math.min(6, (Positive(MAX_TRADE_ITEMS) or 7) - 1) do
        local _, _, quantity = Read(getInfo, slot)
        local link = Read(getLink, slot)
        local id, name = ItemLink(link)
        quantity = Positive(quantity)
        if id and name and quantity then
            local proof = slot == changed and cursor and cursor.link == link and quantity == 1
                and AliasCopy(session, cursor.guid) or nil
            items[#items + 1] = table.concat({ "I", direction, Num(slot), Num(id), Num(quantity), Text(name), Num(proof) }, "|")
        end
    end
end

local function Accept(value)
    value = Plain(value)
    if value == 1 or value == true then return true end
    if value == 0 or value == false then return false end
end

local watched = {}
local function WatchOffers()
    for i = 1, math.min(6, (Positive(MAX_TRADE_ITEMS) or 7) - 1) do
        local button = _G["TradePlayerItem" .. i .. "ItemButton"]
        if button and button.HookScript and not watched[button] then
            local slot = i
            button:HookScript("PreClick", function(_, mouse, down)
                local session = active
                if not session or not session.trade or session.tradeClosed or mouse ~= "LeftButton" or down
                    or Read(IsModifiedClick) == true then return end
                session.cursor[slot] = nil
                local api, item = Plain(C_Cursor), Plain(C_Item)
                if type(api) ~= "table" or type(item) ~= "table" then return end
                local location = Read(api.GetCursorItem)
                if not location or (item.DoesItemExist and Read(item.DoesItemExist, location) ~= true) then return end
                local link = Read(item.GetItemLink, location)
                local guid = ItemLink(link) and Read(item.GetItemGUID, location)
                if type(guid) == "string" and guid:match("^Item%-%w[%w%-]*$") then
                    session.cursor[slot] = { at = Stamp(session), guid = guid, link = link }
                end
            end)
            watched[button] = true
        end
    end
end

local function AddTrade(session, rows, ms, event, first, second)
    if event == "TRADE_SHOW" then
        local own = Read(UnitGUID, "player")
        local partner = own and MemberID(session, Read(UnitGUID, "NPC"), own)
        session.trade = partner and partner > 0 and partner or nil
        session.cursor, session.tradeClosed = {}, nil
        if session.trade then WatchOffers() end
    end
    if not session.trade then return end
    local items, given, received = {}, nil, nil
    local changed = event == "TRADE_PLAYER_ITEM_CHANGED" and Positive(first) or nil
    if changed and changed > 6 then changed = nil end
    local cursor = changed and session.cursor[changed]
    if changed then session.cursor[changed] = nil
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" then session.cursor = {} end
    if cursor and ms - cursor.at > 500 then cursor = nil end
    if event ~= "TRADE_CLOSED" and event ~= "UI_INFO_MESSAGE" then
        TradeItems(session, items, "given", GetTradePlayerItemInfo, GetTradePlayerItemLink, changed, cursor)
        TradeItems(session, items, "received", GetTradeTargetItemInfo, GetTradeTargetItemLink)
        given, received = Integer(Read(GetPlayerTradeMoney)), Integer(Read(GetTargetTradeMoney))
    end
    rows[#rows + 1] = table.concat({ "T", Num(ms), event, Num(session.trade), Num(given), Num(received),
        event == "TRADE_ACCEPT_UPDATE" and Flag(Accept(first)) or missing,
        event == "TRADE_ACCEPT_UPDATE" and Flag(Accept(second)) or missing,
        Num(changed),
        event == "UI_INFO_MESSAGE" and Num(Plain(first) == completeTrade and 1 or 0) or missing, Num(#items) }, "|")
    for _, row in ipairs(items) do rows[#rows + 1] = row end
    if event == "TRADE_CLOSED" then session.tradeClosed = true
    elseif event == "UI_INFO_MESSAGE" then session.trade, session.cursor, session.tradeClosed = nil, nil, nil end
end

-- Leave room for the gameplay terminal row and an interrupted probe window.
local TERMINAL_ROWS, TERMINAL_BYTES = 2, 160
local HEADERS = { SDR1 = true, SDR2 = true, SDR3 = true, SDR4 = true, SDR5 = true }
local endMessages = {
    manual = "Stopped. Reload to save the trace.",
    ["row-limit"] = "Capacity reached. The trace was kept. Reload to save it.",
    ["byte-limit"] = "Capacity reached. The trace was kept. Reload to save it.",
    ["time-limit"] = "Recording reached its time limit. Reload to save the trace.",
    ["sampler-failed"] = "The periodic sampler did not start. Reload to save the trace.",
}

local Start

local function Close(reason, rotating)
    local session = active
    if not session then return end
    active = nil
    reason = session.limitReason or reason
    local ms = Stamp(session)
    if ms > MAX_MS then
        ms = MAX_MS
        if not rotating and not session.limitReason then reason = "time-limit" end
    end
    local terminal = recorder and recorder.FinishProbe and recorder.FinishProbe(session, ms, "capture-" .. reason)
    if terminal then session.rows[#session.rows + 1] = terminal end
    session.rows[#session.rows + 1] = table.concat({ "END", Num(ms), reason,
        session.clockGap and "clock-gap" or "ok" }, "|")
    for _, event in ipairs(EVENTS) do pcall(frame.UnregisterEvent, frame, event) end
    if session.ticker then session.ticker:Cancel() end
    if not rotating and endMessages[reason] then Print(endMessages[reason]) end
end

local function Rotate(reason, enteringWorld)
    if not active.world and not enteringWorld then
        active.limitReason = reason
        return
    end
    Close(reason, true)
    Start(enteringWorld and "entry" or "rotation")
end

local function MakeArchiveRoom(session, addedRows, addedBytes, keepHistory)
    local stored, bytes = session.rows, session.archiveBytes
    local size, first = #stored, 1
    -- The batch already fits the capture limits. Retire only prior captures,
    -- including those interrupted before they could write their terminal row.
    while size - first + 1 + addedRows > ARCHIVE_ROWS or bytes + addedBytes > ARCHIVE_BYTES do
        if keepHistory then return false end
        repeat
            bytes = bytes - #stored[first]
            first = first + 1
        until first == session.first or HEADERS[stored[first]]
    end
    if first == 1 then return true end

    local removed = first - 1
    for i = first, size do stored[i - removed] = stored[i] end
    for i = size - removed + 1, size do stored[i] = nil end
    session.first = session.first - removed
    session.archiveBytes = bytes
    return true
end

local function Append(session, rows, keepHistory, enteringWorld)
    -- Only the initial batch may be written before the capture is active.
    -- A nested event during a read may have replaced the capture.
    if active ~= session and session.count > 0 then return false end
    local bytes = 0
    for _, row in ipairs(rows) do bytes = bytes + #row end
    -- Commit each batch whole, including its snapshots and any event that
    -- reads them. The terminal rows can still be written after a rejection.
    local reason = session.limitReason
    if not reason then
        if session.ms > MAX_MS then reason = "time-limit"
        elseif session.count + #rows + TERMINAL_ROWS > MAX_ROWS then reason = "row-limit"
        elseif session.bytes + bytes + TERMINAL_BYTES > MAX_BYTES then reason = "byte-limit" end
    end
    if reason then
        if active == session then Rotate(reason, enteringWorld) end
        return false
    end
    if not MakeArchiveRoom(session, #rows + TERMINAL_ROWS, bytes + TERMINAL_BYTES, keepHistory) then
        return false
    end
    for _, row in ipairs(rows) do session.rows[#session.rows + 1] = row end
    session.bytes = session.bytes + bytes
    session.count = session.count + #rows
    session.archiveBytes = session.archiveBytes + bytes
    return true
end

if recorder then
    recorder.Stamp, recorder.Append, recorder.Register = Stamp, Append, Register
end

local function QuestEventID(event, ...)
    if event == "QUEST_ACCEPTED" then
        local n = select("#", ...)
        if n == 1 or n == 2 then return Positive((select(n, ...))) end
    elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        return Positive((...))
    end
end

local function EventRow(ms, event, ...)
    local first, second, third = ...
    local isLevel = event == "PLAYER_LEVEL_UP"
    local id = QuestEventID(event, ...)
    if event == "QUEST_ACCEPTED" then
        -- The diary reads the last argument. A readable legacy log index
        -- cannot stand in for an unreadable ID in the second argument.
        if not id then first, second = nil, nil end
        third = nil
    elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        if event == "QUEST_REMOVED" then second, third = nil, nil end
    elseif not isLevel then
        first, second, third = nil, nil, nil
    end
    local api = Plain(C_QuestLog)
    local title = id and id > 0 and type(api) == "table" and Read(api.GetTitleForQuestID, id)
    return table.concat({ "E", Num(ms), event, EventArg(first), EventArg(second, isLevel), EventArg(third, isLevel), Text(title) }, "|")
end

local function DeferredCheck(session, key, delay, capture)
    if session[key] then return end
    local ticket = {}
    session[key] = ticket
    C_Timer.After(delay, function()
        if active ~= session or not session.world or session[key] ~= ticket then return end
        session[key] = nil
        local ms = Stamp(session)
        local rows = { State(ms) }
        capture(session, rows, ms)
        Append(session, rows)
    end)
end

local function CaptureEvent(retrying, event, ...)
    local session = active
    if not session then return end
    if event == "PLAYER_LOGOUT" then
        Close("logout")
        return
    end
    if session.limitReason then
        if event == "PLAYER_ENTERING_WORLD" then Rotate(session.limitReason, true) end
        return
    end
    if not session.world and (crafting[event] or trade[event] or event == "CHAT_MSG_LOOT") then return end
    local loot
    if event == "CHAT_MSG_LOOT" then
        loot = ReadLoot(session, ...)
        if not loot then return end
    elseif event == "UI_INFO_MESSAGE" then
        local outcome = Plain((...))
        if not session.trade or (outcome ~= completeTrade and outcome ~= cancelledTrade) then return end
    elseif trade[event] and event ~= "TRADE_SHOW" and not session.trade then return end
    local ms = Stamp(session)
    local rows = { State(ms) }
    if event == "PLAYER_LEAVING_WORLD" then
        session.world, session.questTicket, session.groupTicket = false, nil, nil
        session.trade, session.cursor, session.tradeClosed = nil, nil, nil
        session.deathAt, session.recap = nil, nil
    elseif event == "PLAYER_ENTERING_WORLD" then
        session.world = true
        AddQuestLog(session, rows, ms)
    elseif event:match("^QUEST_") or event == "PLAYER_REGEN_DISABLED" then
        AddQuestLog(session, rows, ms)
    end
    if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        AddGroup(session, rows, ms)
    end
    if event == "PLAYER_DEAD" then
        session.deathAt = ms
        AddRecap(session, rows, ms)
    elseif event == "PLAYER_REGEN_ENABLED" then AddRecap(session, rows, ms) end
    if loot then
        rows[#rows + 1] = table.concat({ "P", Num(ms), Num(loot.owner), Num(loot.id), Text(loot.name),
            Num(loot.count), Num(loot.quality) }, "|")
    elseif crafting[event] then AddCraft(session, rows, ms, event, ...)
    elseif trade[event] then AddTrade(session, rows, ms, event, ...)
    else rows[#rows + 1] = EventRow(ms, event, ...) end
    local enteringWorld = event == "PLAYER_ENTERING_WORLD"
    if not Append(session, rows, nil, enteringWorld) then
        -- Re-read the event for the new capture so timestamps and local IDs
        -- belong to it. World entry already initializes the new capture.
        if not retrying and not enteringWorld and active and active ~= session then
            CaptureEvent(true, event, ...)
        end
        return
    end
    if session.probe then
        if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then
            recorder.StopProbe(session, ms, "world-transition")
        elseif event:match("^QUEST_") then
            recorder.ProbeQuestEvent(session, event, QuestEventID(event, ...))
        end
    end
    if active ~= session or not session.world then return end
    if event == "QUEST_LOG_UPDATE" then
        DeferredCheck(session, "questTicket", 0.15, AddQuestLog)
    elseif event == "GROUP_ROSTER_UPDATE" and Read(IsInRaid) == true then
        -- Match the raid roster's burst-settle delay in Capture/Group.lua.
        DeferredCheck(session, "groupTicket", 0.5, AddGroup)
    end
end

frame:SetScript("OnEvent", function(_, event, ...) CaptureEvent(false, event, ...) end)

local function Archive()
    local stored = AdventurersDiaryRecorderTrace
    if stored == nil then return {}, 0, 0 end
    if type(stored) ~= "table" then return end
    local size = #stored
    if size > 0 and not HEADERS[stored[1]] then return end
    local bytes, sessions, count, last = 0, 0, 0, 0
    for index, row in pairs(stored) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > size
            or type(row) ~= "string" then return end
        count, bytes = count + 1, bytes + #row
        if HEADERS[row] then
            sessions = sessions + 1
            last = math.max(last, index)
        end
    end
    if count ~= size then return end
    local capture
    if stored[last] == "SDR5" and stored[last + 1] then
        capture = tonumber(stored[last + 1]:match("^META|%d+|[^|]+|[^|]+|[01]|(%d+)$"))
        if capture and (capture < 1 or capture > ARCHIVE_ROWS) then capture = nil end
    end
    return stored, bytes, sessions, capture
end

Start = function(mode)
    if active then Print("Recording is already active."); return end
    local rows, archiveBytes, sessions, lastCapture = Archive()
    if not rows then
        Print("The saved recordings could not be read. Keep a copy of the recording file before making changes.")
        return
    end
    local packed, packedBytes
    if recorder and recorder.PackArchive then packed, packedBytes = recorder.PackArchive(rows, archiveBytes, HEADERS) end
    local epoch, started = Integer(Read(GetServerTime)), Number(Read(GetTime))
    if not epoch or not started or not (C_Timer and C_Timer.NewTicker and C_Timer.After) then
        Print("The client clock or timers are unavailable.")
        return
    end
    local _, build = Read(GetBuildInfo)
    local locale = Read(GetLocale)
    build = type(build) == "string" and #build <= 10 and build:match("^%d+$") or missing
    locale = type(locale) == "string" and locale:match("^[a-z][a-z][A-Z][A-Z]$") or missing
    -- Keep capture IDs stable as session positions shift in the archive.
    local capture = (lastCapture or sessions) % ARCHIVE_ROWS + 1
    local header = table.concat({ "META", Num(epoch), build, locale, Flag(mode == "entry"), Num(capture) }, "|")
    local session = { rows = rows, first = #rows + 1, bytes = 0, count = 0, archiveBytes = archiveBytes,
        started = started, epoch = epoch, ms = 0, world = true, capture = capture,
        members = {}, memberCount = 0, items = {}, itemCount = 0, creatures = {}, creatureCount = 0 }
    local initial, unavailable = { "SDR5", header }, {}
    for _, event in ipairs(EVENTS) do
        local outcome = Register(frame, event)
        initial[#initial + 1] = "REG|0|" .. event .. "|" .. outcome
        if outcome ~= "accepted" then unavailable[#unavailable + 1] = event end
    end
    initial[#initial + 1] = State(0)
    AddQuestLog(session, initial, 0)
    AddGroup(session, initial, 0)
    local ok, ticker = pcall(C_Timer.NewTicker, 1, function()
        if active ~= session then return end
        local ms = Stamp(session)
        if not session.world then return end
        if ms > MAX_MS then Rotate("time-limit"); return end
        local sample = { State(ms) }
        if ms - session.questAt >= QUEST_REFRESH then AddQuestLog(session, sample, ms) end
        AddGroup(session, sample, ms)
        AddRecap(session, sample, ms)
        Append(session, sample)
    end)
    session.ticker = ok and Plain(ticker) or nil
    if session.ticker and packed then
        rows, session.rows, session.first, session.archiveBytes = packed, packed, #packed + 1, packedBytes
    end
    -- Keep failed starts for diagnostics only when they fit without eviction.
    if not Append(session, initial, not session.ticker) then
        for _, event in ipairs(EVENTS) do pcall(frame.UnregisterEvent, frame, event) end
        if session.ticker then session.ticker:Cancel()
        else Print("The client clock or timers are unavailable.") end
        return
    end
    active, AdventurersDiaryRecorderTrace = session, rows
    session.unavailable = #unavailable
    if not session.ticker then Close("sampler-failed"); return end
    if not mode then Print("Recording started. Use /sdrecord stop, then /reload to save the trace.") end
    if #unavailable > 0 then Print("Unavailable events: " .. table.concat(unavailable, ", ")) end
end

local startup = CreateFrame("Frame")
local startupResult = Register(startup, "PLAYER_ENTERING_WORLD")
startup:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    if not active then Start("entry") end
end)

if startupResult ~= "accepted" then Print("Automatic recording is unavailable. Use /sdrecord start.") end

SLASH_ADVENTURERSDIARYRECORDER1 = "/sdrecord"
SlashCmdList.ADVENTURERSDIARYRECORDER = function(message)
    local command = message:match("^%s*(.-)%s*$")
    local announcementCommand = command:match("^announcements%s+(.+)$")
    local probeCommand = command:match("^probes%s+(.+)$")
    if recorder and recorder.AnnouncementCommand and (announcementCommand or command == "announcements") then
        recorder.AnnouncementCommand(announcementCommand or "status")
    elseif recorder and recorder.FriendCommand and (command == "friends" or command:match("^friends%s")) then
        recorder.FriendCommand(command:match("^friends%s+(.+)$") or "")
    elseif recorder and recorder.ParcelCommand and (command == "parcels" or command:match("^parcels%s")) then
        recorder.ParcelCommand(command:match("^parcels%s+(.+)$") or "")
    elseif recorder and recorder.GossipTrial and (command == "gossip" or command == "gossip stop") then
        recorder.GossipTrial(command)
    elseif recorder and recorder.ProbeCommand and (probeCommand or command == "probes") then
        recorder.ProbeCommand(active, probeCommand or "status")
    elseif command == "start" then
        Start()
    elseif command == "stop" then
        if active then Close("manual")
        else Print("No active recording.") end
    elseif command == "clear" or command == "clear all" then
        if active then Print("Stop recording before clearing it."); return end
        if command == "clear" then
            local _, _, sessions = Archive()
            if not sessions or sessions > 1 then
                Print("/sdrecord clear all deletes every recording for this character. Copy the recording file first.")
                return
            end
        end
        AdventurersDiaryRecorderTrace = nil
        if recorder and recorder.ClearProbeStatus then recorder.ClearProbeStatus() end
        Print("Recordings cleared. Reload to save the change.")
    elseif command == "status" or command == "" then
        local rows = AdventurersDiaryRecorderTrace
        local count = type(rows) == "table" and #rows or 0
        if active then
            Print(("Recording capture #%d. %d rows kept in the archive. %d event registrations unconfirmed.")
                :format(active.capture, count, active.unavailable))
        else
            local reason = count > 0 and type(rows[count]) == "string" and rows[count]:match("^END|%d+|([a-z-]+)|[a-z-]+$")
            Print(("Idle. %d rows kept.%s"):format(count, reason and (" Last end: " .. reason .. ".") or ""))
        end
    else
        Print("Use /sdrecord start, stop, status, clear all, announcements, gossip, parcels, probes, or friends.")
    end
end
