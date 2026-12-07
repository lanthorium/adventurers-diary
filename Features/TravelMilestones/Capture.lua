-- A known flight map is a baseline. Discovery needs a before/after node
-- transition and the current flight master at the player's observed place.
-- A home needs a bind notification and a changed name. A return also needs
-- the successful Hearthstone cast and an arrival near that saved binding.
local _, ns = ...
local Journey, Travel = ns.Journey, ns.TravelMilestones
local HEARTHSTONE = 8690
local TAXI_RADIUS, HOME_RADIUS, SAME_WORLD_DEPARTURE = 140, 70, 180
local LOCAL_ARRIVAL_WINDOW, LOADING_ARRIVAL_WINDOW = 2, 25
local DISCOVERY_RECEIPT_WINDOW = 2
local ready, taxiBaseline, taxiOpen, bindBaseline, bindPending, returnPending

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Label(value)
    value = ns.Plain(value)
    if type(value) == "string" and value ~= "" then return value end
end

local function ID(value)
    value = ns.Plain(value)
    if type(value) == "number" and value > 0 and value < math.huge and value % 1 == 0 then return value end
end

local function Fraction(value)
    value = ns.Plain(value)
    if type(value) == "number" and value >= 0 and value <= 1 then return value end
end

local function Live()
    return ready and not ns.dbReadOnly and Journey.Kept() or nil
end

local function Discovered(_, text)
    local journey = not ns.dbReadOnly and Journey.Kept()
    if not journey then return end
    text = ns.Plain(text)
    local fields = ns.ReadString(ns.Plain(ERR_ZONE_EXPLORED_XP), text)
        or ns.ReadString(ns.Plain(ERR_ZONE_EXPLORED), text)
    local name = fields and ns.Diary.Clean(fields[1], 120)
    if not name or Read(IsInInstance) ~= false then return end

    local mapID, x, y = ns.ZoneWhere()
    -- The discovery gives the name. A contemporaneous matching place is
    -- needed before it can orient a route or appear on the map.
    local located = mapID and (name == Read(GetSubZoneText) or name == ns.MapName(mapID))
    local where = located and { mapID = mapID, x = x, y = y } or {}
    local now, rows, unlocated = ns.Now(), Journey.List(journey, Travel.list)
    for i = #rows, 1, -1 do
        local record = rows[i]
        if record.kind == "discovery" and record.name == name then
            if record.mapID and record.mapID == where.mapID then return end
            if now >= record.t and now - record.t <= DISCOVERY_RECEIPT_WINDOW then
                if not where.mapID then return end
                if not record.mapID then unlocated = unlocated or record end
            end
        end
    end
    if unlocated then
        unlocated.mapID, unlocated.x, unlocated.y = where.mapID, where.x, where.y
        Journey.Revise(journey, Travel.list, unlocated)
        return
    end
    Journey.Append(journey, Travel.list, { kind = "discovery", name = name, t = now }, where)
end

ns.On("CHAT_MSG_SYSTEM", Discovered)
ns.On("CHAT_MSG_COMBAT_XP_GAIN", Discovered)
ns.On("UI_INFO_MESSAGE", function(_, _, text) Discovered(nil, text) end)

local function Place()
    if Read(IsInInstance) ~= false or Read(UnitOnTaxi, "player") ~= false then return end
    local mapID, _, _, x, y = ns.ZoneWhere()
    if ID(mapID) and Fraction(x) and Fraction(y) then return { mapID = mapID, x = x, y = y } end
end

local function Distance(a, b)
    if a.mapID ~= b.mapID then return math.huge end
    if not (a.x and a.y and b.x and b.y) then return end
    local ok, width, height = pcall(C_Map and C_Map.GetMapWorldSize, a.mapID)
    width, height = ok and ns.Plain(width), ok and ns.Plain(height)
    if type(width) ~= "number" or type(height) ~= "number"
        or not (width > 0 and width < math.huge and height > 0 and height < math.huge) then return end
    return math.sqrt(((a.x - b.x) * width) ^ 2 + ((a.y - b.y) * height) ^ 2)
end

local function SnapshotTaxi(place)
    local rows = Read(C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap, place.mapID)
    if type(rows) ~= "table" or #rows == 0 then return end
    local nodes, seen = {}, {}
    for _, row in ipairs(rows) do
        row = ns.Plain(row)
        if type(row) == "table" then
            local id = ID(row.nodeID)
            if id then
                local position, name = ns.Plain(row.position), Label(row.name)
                local ok, x, y
                if position then ok, x, y = pcall(function() return position:GetXY() end) end
                x, y = ok and Fraction(x), ok and Fraction(y)
                local state = ns.Plain(row.isUndiscovered)
                if seen[id] then
                    nodes[id] = nil
                elseif name and x and y and type(state) == "boolean" then
                    nodes[id] = { mapID = place.mapID, x = x, y = y, name = name, undiscovered = state }
                end
                seen[id] = true
            end
        end
    end
    if next(nodes) then return { mapID = place.mapID, nodes = nodes } end
end

local function CurrentTaxiOn(mapID)
    local current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
    if type(current) ~= "number" then return end
    local rows = Read(C_TaxiMap and C_TaxiMap.GetAllTaxiNodes, mapID)
    if type(rows) ~= "table" then return end
    local found
    for _, row in ipairs(rows) do
        row = ns.Plain(row)
        if type(row) == "table" and ns.Plain(row.state) == current then
            local id = ID(row.nodeID)
            if found or not id then return nil, true end
            found = id
        end
    end
    return found
end

local function CurrentTaxi(mapID)
    local id, ambiguous = CurrentTaxiOn(mapID)
    if id or ambiguous then return id end
    -- Some flight masters give a continent map, even though the journey
    -- stores their discovered node and position on the player's zone map.
    local info = Read(C_Map and C_Map.GetMapInfo, mapID)
    local parent = type(info) == "table" and ID(info.parentMapID)
    if parent and parent ~= mapID then return CurrentTaxiOn(parent) end
end

local function CheckTaxi()
    local journey = Live()
    local place = journey and Place()
    if not (taxiOpen and place) then return end
    local before, after = taxiBaseline, SnapshotTaxi(place)
    if not after then return end
    if not before or before.mapID ~= place.mapID then taxiBaseline = after; return end
    local nodeID = CurrentTaxi(place.mapID)
    local old, new = before.nodes[nodeID], after.nodes[nodeID]
    if not new then return end
    local distance = Distance(place, new)
    if old and old.undiscovered and not new.undiscovered and distance and distance <= TAXI_RADIUS
        and not Travel.Find(journey, "flight", "nodeID", nodeID) then
        Journey.Append(journey, Travel.list, { kind = "flight", name = new.name, nodeID = nodeID }, place)
    end
    taxiBaseline = after
end

local function TaxiOpened()
    if not Live() then return end
    local interaction = {}
    taxiOpen = interaction
    CheckTaxi()
    -- The open and status notifications may bracket the updated node list.
    ns.After(.5, function() if taxiOpen == interaction then CheckTaxi() end end)
end

local function BindName()
    return Label(Read(GetBindLocation))
end

local function CheckBind(ticket, retries)
    if ticket ~= bindPending or Live() ~= ticket.journey then return end
    local place, name = Place(), BindName()
    local distance = place and Distance(place, ticket.place)
    if name and name ~= ticket.before and distance and distance <= HOME_RADIUS then
        bindPending, bindBaseline, returnPending = nil, name, nil
        Journey.Append(ticket.journey, Travel.list, { t = ticket.at, kind = "bind", name = name }, ticket.place)
    elseif retries > 0 then
        ns.After(.5, function() CheckBind(ticket, retries - 1) end)
    else
        bindPending = nil
    end
end

local function Bound()
    local journey = Live()
    local place = journey and Place()
    if not (place and bindBaseline) then return end
    bindPending = { journey = journey, place = place, at = ns.Now(), before = bindBaseline }
    CheckBind(bindPending, 2)
end

local function CheckArrival()
    local ticket, journey = returnPending, Live()
    if not (ticket and journey) then return end
    local elapsed = ns.Now() - ticket.at
    local window = ticket.entered and LOADING_ARRIVAL_WINDOW or LOCAL_ARRIVAL_WINDOW
    if journey ~= ticket.journey or elapsed < 0 or elapsed > window then returnPending = nil; return end
    if ticket.loading and not ticket.entered then return end
    -- A same-world claim also requires a gap beyond ordinary movement.
    if not ticket.entered and ticket.departureDistance < SAME_WORLD_DEPARTURE then return end
    local place = Place()
    local distance = place and Distance(place, ticket.home)
    if distance and distance <= HOME_RADIUS and BindName() == ticket.home.name then
        returnPending = nil
        Journey.Append(journey, Travel.list, { kind = "return", name = ticket.home.name,
            bindID = ticket.home.diaryRecordID, spellID = HEARTHSTONE }, place)
    end
end

local function HearthSucceeded(_, unit, _, spellID)
    if ns.Plain(unit) ~= "player" or ns.Plain(spellID) ~= HEARTHSTONE then return end
    local journey = Live()
    local origin = journey and Place()
    if not origin then return end
    local home = Travel.Find(journey, "bind")
    if not (home and home.diaryRecordID and home.name == BindName())
        or Travel.Find(journey, "return", "bindID", home.diaryRecordID) then return end
    local distance = Distance(origin, home)
    if not distance or distance <= HOME_RADIUS then return end
    local ticket = { at = ns.Now(), journey = journey, home = home, departureDistance = distance }
    returnPending = ticket
    for _, delay in ipairs({ .5, 1.5 }) do
        ns.After(delay, function() if returnPending == ticket then CheckArrival() end end)
    end
end

local function Baseline()
    taxiBaseline, taxiOpen, bindBaseline, bindPending = nil, nil, nil, nil
    if not Live() then return end
    local place = Place()
    taxiBaseline = place and SnapshotTaxi(place)
    bindBaseline = BindName()
end

local function Entering(_, login, reload)
    ready = nil
    Baseline()
    if ns.Plain(login) ~= false or ns.Plain(reload) ~= false then
        returnPending = nil
    elseif returnPending and returnPending.loading then
        returnPending.entered = true
    end
end

local function Leaving()
    ready = nil
    Baseline()
    if returnPending then
        if ns.Now() - returnPending.at <= LOCAL_ARRIVAL_WINDOW then
            returnPending.loading = true
        else
            returnPending = nil
        end
    end
end

local function ChangedPlace()
    CheckArrival()
    local place = Live() and Place()
    if place and (not taxiBaseline or taxiBaseline.mapID ~= place.mapID) then
        taxiBaseline = SnapshotTaxi(place)
    end
end

ns.On("PLAYER_ENTERING_WORLD", Entering)
ns.On("PLAYER_LEAVING_WORLD", Leaving)
ns.On("PLAYER_LOGOUT", function() returnPending = nil; Leaving() end)
ns.On("SD_WORLD_SETTLED", function() ready = true; Baseline(); CheckArrival() end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then returnPending = nil; Baseline() end
end)
ns.On("ZONE_CHANGED_NEW_AREA", ChangedPlace)
ns.On("ZONE_CHANGED", CheckArrival)
ns.On("ZONE_CHANGED_INDOORS", CheckArrival)
ns.On("UNIT_SPELLCAST_SUCCEEDED", HearthSucceeded)

local function OptionalEvent(event, handler)
    local isValid = C_EventUtils and C_EventUtils.IsEventValid
    if not isValid or Read(isValid, event) == true then pcall(ns.On, event, handler) end
end
OptionalEvent("TAXIMAP_OPENED", TaxiOpened)
OptionalEvent("TAXIMAP_CLOSED", function() taxiOpen = nil end)
OptionalEvent("TAXI_NODE_STATUS_CHANGED", CheckTaxi)
OptionalEvent("HEARTHSTONE_BOUND", Bound)
