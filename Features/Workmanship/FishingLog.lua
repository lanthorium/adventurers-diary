-- Live observations from the optional The Fishing Log addon. Its catch and
-- player-run contest events can enrich a native receipt. Extravaganza
-- catches also contribute to the character's public-event diary record.
local addonName, ns = ...
local Work = ns.Workmanship

local ADDON = "TheFishingLog"
local SCORE_GRACE = 2
local LOOT_WINDOW = 120
local source, cast, contest

local function Journey()
    if ns.db and not ns.dbReadOnly then return ns.Journey.Kept() end
end

local function Table(value)
    value = ns.Plain(value)
    return type(value) == "table" and value or nil
end

local function Journal(api)
    local character = api and Table(api.cdb)
    local profile = character and Table(character.profile)
    return profile and Table(profile.journal)
end

local function ResultFor(j, match)
    if not contest or contest.match ~= match or contest.journey ~= j then
        contest = { journey = j, match = match, seq = 0 }
    end
    return contest
end

local function AttachContest(state, allowEarlier)
    if state.result and not state.test and not state.attached and state.receipt
        and (allowEarlier or state.receiptSeq == state.finalSeq) then
        state.attached = Work.FishingHighlight(state.journey, state.receipt, nil, state.result)
    end
end

local function Attach(current, item)
    if not item.receipt then return end
    if item.best then Work.FishingHighlight(current.journey, item.receipt, true) end
    local state = item.contest
    if state and state == contest and item.seq > (state.receiptSeq or 0) then
        state.receipt, state.receiptSeq = item.receipt, item.seq
        AttachContest(state)
    end
end

local function Item(current, id)
    local item = current.items[id]
    if not item then item = {}; current.items[id] = item end
    return item
end

function Work.FishingReceipt(j, castGUID, record)
    if not (cast and cast.journey == j and cast.guid == castGUID and record) then return end
    local item = Item(cast, record.itemID)
    item.receipt = record
    Attach(cast, item)
end

local function Started(_, serial, at, guid)
    cast = nil
    local j = Journey()
    serial, at, guid = ns.Plain(serial), ns.Plain(at), ns.Plain(guid)
    if j and type(guid) == "string" and guid ~= "" and type(serial) == "number" and serial > 0
        and type(at) == "number" then
        cast = { journey = j, guid = guid, serial = serial, at = at, items = {} }
    end
end

local function Credited(api, j, match, caught, spot, now, item)
    local players = Table(match.players)
    local mine = players and Table(players[api.me])
    local seq, lastAt = ns.Plain(match.seq), mine and ns.Plain(mine.lastT)
    local started, deadline = ns.Plain(match.startsAt), ns.Plain(match.endsAt)
    if not (mine and type(seq) == "number" and seq > 0 and mine.seq == seq
        and type(lastAt) == "number" and lastAt <= now and now - lastAt <= SCORE_GRACE
        and lastAt >= item.at and lastAt - item.at <= LOOT_WINDOW
        and type(started) == "number" and type(deadline) == "number"
        and lastAt >= started and lastAt < deadline and spot and spot.key == match.spot
        and (not match.fish or match.fish == caught.itemID) and not match.cancelled) then return end
    local state = ResultFor(j, match)
    if seq <= state.seq then return end
    state.seq = seq
    item.contest, item.seq = state, seq
end

local function Caught(api, caught)
    local j = Journey()
    caught = Table(caught)
    if not (j and caught) then return end
    local match = Table(api.current)
    if caught.test == true then
        if match then ResultFor(j, match).test = true end
        return
    end
    local at, id, now = ns.Plain(caught.at), ns.Plain(caught.itemID), ns.Now()
    if not (cast and cast.journey == j and ns.Plain(caught.castSerial) == cast.serial
        and caught.test == false and not caught.junk and type(id) == "number" and id > 0
        and type(at) == "number" and at >= cast.at and now >= at and now - at <= LOOT_WINDOW) then return end
    local item = Item(cast, id)
    item.at = at
    if caught.best == true then item.best = true end
    local spot, journal = Table(caught.spot), Journal(api)
    if spot and journal then ns.WorldMoments.FishingLogCatch(j, id, at, ns.Plain(spot.mapID), journal) end
    if match then Credited(api, j, match, caught, spot, now, item) end
    Attach(cast, item)
end

local function Placement(api, match, standings)
    local players = Table(match.players)
    local mine = players and Table(players[api.me])
    if not (mine and type(mine.count) == "number" and mine.count > 0) then return end
    local team = match.team == true
    if team then
        if type(api.TeamStandings) ~= "function" then return end
        standings = api:TeamStandings(match)
    end
    standings = Table(standings)
    if not standings then return end
    local contenders, placement = 0, nil
    for _, row in ipairs(standings) do
        row = Table(row)
        local player = row and Table(row.p)
        if player and type(player.count) == "number" and player.count > 0 then
            contenders = contenders + 1
            local ours = team and row.name == (mine.team or api.me) or not team and player == mine
            if ours and type(row.place) == "number" and row.place >= 1 and row.place % 1 == 0
                and type(row.score) == "number" and row.score > 0 then
                placement = row.place
            end
        end
    end
    local first, second = Table(standings[1]), Table(standings[2])
    if placement and contenders >= 2 and first and second then
        return { place = placement, team = team, draw = placement == 1 and first.score == second.score }
    end
end

local function Finished(api, match, standings)
    local j = Journey()
    match = Table(match)
    if not (j and match and match == api.current and match.finished == true and not match.cancelled
        and type(match.seq) == "number" and match.seq > 0) then return end
    local state = ResultFor(j, match)
    if state.finalSeq then return end
    state.finalSeq = match.seq
    if state.test or (api.db and api.db.debug) then return end
    state.result = Placement(api, match, standings)
    AttachContest(state)
    if state.result and state.receiptSeq ~= state.finalSeq then
        -- A specimen can finish the match inside TFL's catch listener.
        -- Give its own receipt a turn before using an earlier confirmed one.
        ns.After(SCORE_GRACE + 1, function()
            if contest == state and Journey() == j then AttachContest(state, true) end
        end)
    end
end

local function Connect()
    local api = Table(rawget(_G, ADDON))
    if not api or api == source or api.inert or type(api.On) ~= "function" then return end
    source = api
    api:On("TFL_FISHING_CAST", Started)
    api:On("TFL_CATCH", Caught)
    api:On("TFL_MATCH_FINISHED", Finished)
end

local function RecoverContestCatch()
    local j = Journey()
    local journal = Journal(source)
    if j and journal then
        ns.WorldMoments.RecoverFishingCatch(j, journal)
        ns.WorldMoments.ResumeFishing(j, journal)
    end
end

ns.On("ADDON_LOADED", function(_, name)
    if name == addonName or name == ADDON then
        Connect()
        if name == ADDON then RecoverContestCatch() end
    end
end)

local function Reset()
    cast, contest = nil, nil
end
ns.On("PLAYER_LEAVING_WORLD", Reset)
ns.On("PLAYER_ENTERING_WORLD", function()
    Reset()
    RecoverContestCatch()
end)
ns.On("PLAYER_LOGOUT", Reset)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Reset() end
end)
