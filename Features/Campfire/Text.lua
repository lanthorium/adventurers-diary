-- Campfires' words on Your Diary's plates: the slip's (Slip.lua), the
-- mark's and the slip's tooltip, and the caption's words where the slip
-- found no room (Text.RegisterCaption, UI/Journey/Text/Caption.lua). Copy
-- changes go through the copywriter skill, as every player-read word does.

local addonName, ns = ...

local Campfire = ns.Campfire
local Text = ns.UI.JourneyText
local Capital, List, MapName = Text.Capital, Text.List, Text.MapName
local L, Fmt = ns.L, ns.Fmt
local BENEFIT_REPEAT_WINDOW = 3 * 60
local SITE_KEY = "campsite"
local SITE_SETUP_WINDOW = 90
local REGROUP_WINDOW = 10 * 60

-- The margin's slip for a campfire on a plate (Slip.lua): the user's own
-- words (14 Oct), exactly, lower case and all, however many fires the
-- plate has. Not to be reworded.
Campfire.WORDS = L["sat by a campfire"]

local function Rest(fire)
    local zone = fire.zone or MapName(fire.mapID)
    local sub = fire.subZone and fire.subZone ~= "" and fire.subZone ~= zone and fire.subZone
    local place = sub or zone
    if not place or place == "" then return end
    local where = ns.ZoneIn(not sub and fire.mapID or nil, Text.Written(place), sub and "at" or "in")
    return Fmt(L["I rested by a campfire %s.##zone"], where)
end

local function RestClaim(fire, words)
    return Text.Narrative.Claim("campfire.rested", "rest-at-recorded-place", fire.t, words,
        { { record = fire, fields = { "t", "mapID", "subZone", "zone" } } }, { map = fire.mapID, subzone = fire.subZone })
end

local function CompanionName(guid)
    local name = Text.Short(guid) or ns.Characters.FullName(guid)
    return name and Text.Written(name)
end

local function RegroupRows(owner, guid, fire, from, to)
    local prior, left
    for _, row in ipairs(ns.Interactions.For(guid) or {}) do
        local context = row.context
        if row.me == owner and row.diaryRecordID and context and (context.observed or context.party) and not context.raid then
            if row.time >= to then break end
            if row.type == "group_join" then
                if row.time < fire.restBeganAt then
                    prior, left = row, nil
                elseif prior and left and context.observed and row.time > fire.restEndedAt then
                    return prior, left, row
                else
                    prior, left = nil, nil
                end
            elseif row.type == "group_leave" and prior and row.time > prior.time
                and type(context.partyRemaining) == "number" and row.time >= from then
                left = row
            end
        end
    end
end

local function PeopleAtStop(entry, shared)
    local people = {}
    for _, evidence in ipairs({ entry.people or {}, entry.partyJoins or {}, shared }) do
        for _, person in ipairs(evidence) do people[person.guid] = true end
    end
    return people
end

local function Regroup(entry, fire, shared)
    if not (entry.me and fire.restBeganAt and fire.restEndedAt and entry.kind == "day") then return end
    local at, members = nil, {}
    local to = math.min(entry.to, fire.restEndedAt + REGROUP_WINDOW + 1)
    for guid in pairs(PeopleAtStop(entry, shared)) do
        local first, left, next = RegroupRows(entry.me, guid, fire, entry.from, to)
        local name = next and CompanionName(guid)
        if name and (not at or next.time <= at) then
            if at ~= next.time then at, members = next.time, {} end
            members[#members + 1] = { guid = guid, name = name, first = first, left = left, next = next }
        end
    end
    if not at then return end
    table.sort(members, function(a, b) return a.guid < b.guid end)
    local names, guids, sources, exactCompany = {}, {}, {
        { record = fire, fields = { "t", "restBeganAt", "restEndedAt" } },
    }, #members == 1 and #shared == 1 and members[1].guid == shared[1].guid
    local fields = { "time", "type", "me", "context", "$counterpart" }
    for _, member in ipairs(members) do
        names[#names + 1] = member.name
        guids[#guids + 1] = member.guid
        for _, row in ipairs({ member.first, member.left, member.next }) do
            sources[#sources + 1] = { record = row, fields = fields }
        end
    end
    if exactCompany then
        sources[#sources + 1] = { record = shared[1], fields = { "guid", "fire", "seenFrom", "seenTo" } }
    end
    local list = List(names)
    local words = exactCompany and L["We grouped up again soon afterwards."]
        or Fmt(L["I grouped up with %s again soon afterwards."], list)
    local separate = Fmt(L["I grouped up with %s again after the break."], list)
    return { at = at, text = words, claims = {
        Text.Narrative.Claim("party.regrouped", "after-campfire", at, words, sources),
    }, separate = separate, title = L["Regrouping"], records = { members[1].next }, people = guids }
end

local function CampfireEpisodes(entry, journey, add)
    local companions = {}
    for _, record in ipairs(entry.campfireCompanions or {}) do
        local list = companions[record.fire] or {}
        list[#list + 1], companions[record.fire] = record, list
    end
    for _, list in pairs(companions) do table.sort(list, function(a, b) return a.guid < b.guid end) end
    Text.RecordEpisodes("campfires", 12, function(fire)
        local words = Rest(fire)
        if not words then return end
        local title = L["A campfire"]
        local claims = { RestClaim(fire, words) }
        local shared, names, guids = {}, {}, {}
        for _, record in ipairs(companions[fire.diaryRecordID] or {}) do
            local name = CompanionName(record.guid)
            if name then shared[#shared + 1], names[#names + 1], guids[#guids + 1] = record, name, record.guid end
        end
        if #shared > 0 then
            local place = Text.Narrative.Place(fire)
            words = place and Fmt(L["%1$s and I took a break by a campfire %2$s.##zone"], List(names), place)
                or Fmt(L["%s and I took a break by a campfire."], List(names))
            local sources = claims[1].sources
            for _, record in ipairs(shared) do
                sources[#sources + 1] = { record = record, fields = { "guid", "fire", "seenFrom", "seenTo" } }
            end
            claims[1] = Text.Narrative.Claim("campfire.rested-with", "observed-shared-rest", fire.t, words, sources)
        end
        if fire.sleepingBag then
            if #shared > 0 then
                local bagWords = L["I rested in a sleeping bag."]
                words = words .. " " .. bagWords
                claims[#claims + 1] = Text.Narrative.Claim("campfire.sleeping-bag", "bag-at-fire", fire.t, bagWords,
                    { { record = fire, fields = { "t", "sleepingBag" } } })
            else
                local place = Text.Narrative.Place(fire)
                words = place and Fmt(L["I rested in a sleeping bag by a campfire %s.##zone"], place)
                    or L["I rested in a sleeping bag by a campfire."]
                claims[1] = Text.Narrative.Claim("campfire.sleeping-bag", "bag-at-fire", fire.t, words, {
                    { record = fire, fields = { "t", "sleepingBag", "mapID", "subZone", "zone" } },
                })
            end
        end
        local titleClaim = Text.Narrative.Claim("campfire.rested", "recorded-campfire-caption", fire.t, title,
            { { record = fire, fields = { "$domain", "t" } } })
        local meaningful = #shared > 0 or fire.sleepingBag
        return { text = words, title = title, titleClaims = { titleClaim }, automatic = entry.kind == "day",
            interlude = not meaningful, routineActivity = not meaningful, priority = meaningful and 52 or nil,
            claims = claims, companyInScene = #guids > 0 and guids or nil, continuation = Regroup(entry, fire, shared) }
    end)(entry, journey, add)
end

local function DetailRegroups(entry, owner, add)
    local seen = {}
    local people = PeopleAtStop(entry, entry.campfireCompanions or {})
    local function Detail(fire)
        if not (fire.restBeganAt and fire.restEndedAt) then return end
        for guid in pairs(people) do
            local first, left, row = RegroupRows(owner, guid, fire, entry.from, entry.to)
            local name = row and CompanionName(guid)
            local ref = row and ns.History.Ref(row)
            if ref and name and not seen[ref] then
                seen[ref] = true
                local fields = { "time", "type", "me", "context", "$counterpart" }
                local words = Fmt(L["%1$s, I grouped up with %2$s again."], ns.UI.Format.Clock(row.time, true), name)
                local claim = Text.Narrative.Claim("party.regrouped", "recorded-regroup", row.time, words, {
                    { record = first, fields = fields }, { record = left, fields = fields },
                    { record = row, fields = fields },
                })
                add({ encounter = { ref = ref, at = row.time, mapID = row.mapID }, words = words, claims = { claim },
                    recordedDetail = true })
            end
        end
    end
    for _, fire in ipairs(entry.campfires or {}) do Detail(fire) end
    for _, record in ipairs(entry.campsiteMoments or {}) do Detail(record) end
end

Text.RegisterLines("campfire", { at = 81, outing = false, lines = function(e)
    for _, fire in ipairs(e.campfires or {}) do
        local line = Rest(fire)
        if line then return line, nil, { RestClaim(fire, line) } end
    end
end, episodes = CampfireEpisodes, detailMoments = DetailRegroups })

local function SiteClaim(record, words, unit)
    return Text.Narrative.Claim("campsite." .. record.kind, record.kind, record.t, words, {
        { record = record, fields = { "t", "kind", "spellID", "name", "mapID", "subZone", "zone" } },
    }, nil, unit)
end

local function SiteMoment(record)
    if record.kind == "sleepingBag" then
        local place = Text.Narrative.Place(record)
        local words = place and Fmt(L["I rested in a sleeping bag %s.##zone"], place)
            or L["I rested in a sleeping bag."]
        return { text = words, title = L["A sleeping bag"], priority = 51, claims = { SiteClaim(record, words) } }
    end
    local name = Text.Written(record.name)
    if name == "" then return end
    local words
    if record.kind == "built" then
        words = L["I set up a campfire."]
    elseif record.kind == "contributed" then
        local place = Text.Narrative.Place(record)
        words = place and Fmt(L["I set out my %1$s %2$s.##zone"], name, place) or Fmt(L["I set out my %s."], name)
    elseif record.kind == "benefited" then
        words = Fmt(L["I gained %s at camp."], name)
    else
        return
    end
    return { text = words, title = (record.kind == "built" and L["A campfire"] or name), claims = { SiteClaim(record, words) } }
end

local function SiteEpisodes(entry, journey, add)
    local featured = {}
    local built
    local episodes = Text.RecordEpisodes("campsiteMoments", 57, function(record)
        local beat = SiteMoment(record)
        if not beat then return end
        if record.kind == "sleepingBag" then
            beat.continuation = Regroup(entry, record, {})
        elseif record.kind == "built" then
            featured, built = {}, record
        elseif record.kind == "contributed" then
            local setup = built and record.t > built.t and record.t - built.t <= SITE_SETUP_WINDOW
                and Text.Narrative.RecordedStop(journey, built, built.t, record, record.t) and built
            beat.incidental = not setup
            beat.follow = function(previous)
                if not setup or previous.kind ~= SITE_KEY or previous.records[1] ~= setup
                    or previous.manuallyChosen or beat.manuallyChosen
                    or #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, setup.t, record.t + 1) > 0 then return end
                local place = Text.Narrative.Place(record)
                if not place then return end
                local words = Capital(Fmt(L["%1$s, I set up a campfire and brought out my %2$s.##zone"], place, beat.title))
                local unit = {}
                return words, "", nil, nil, { SiteClaim(setup, words, unit), SiteClaim(record, words, unit) }
            end
        elseif record.kind == "benefited" and record.spellID and record.mapID and record.x and record.y then
            local earlier = featured[record.spellID]
            -- Keep the exact repeat available in Details. A new fire, a
            -- different place, or a later visit can lead its own passage.
            if earlier and record.t > earlier.t and record.t - earlier.t <= BENEFIT_REPEAT_WINDOW
                and record.mapID == earlier.mapID and record.x == earlier.x and record.y == earlier.y
                and record.subZone == earlier.subZone and record.name == earlier.name then
                local id = ns.JourneyID(record.diaryRecordID)
                local note = id and ns.JournalMemories.GetEncounterNote(entry.me or ns.ownGUID, SITE_KEY .. ":" .. id)
                if not note then
                    beat.automatic, beat.detail = false, true
                    return beat
                end
            end
            featured[record.spellID] = record
        end
        return beat
    end)
    episodes(entry, journey, add)
end

Text.RegisterLines(SITE_KEY, { at = 81.5, lines = function() end, episodes = SiteEpisodes })

-- The subzone a plate's campfires (records { t, subZone, ... }) all share,
-- or nil where they differ, where one has none, or where it is only the
-- zone's own name (`zone`).
function Campfire.At(fires, zone)
    local at
    for _, fire in ipairs(fires) do
        local sub = fire.subZone
        if type(sub) ~= "string" or sub == "" or (at and sub ~= at) then return nil end
        at = sub
    end
    if at == zone then return nil end
    return at
end

-- When the sittings were, and at what level, as every mark's tooltip on the
-- plates ends (the core's Text.Foot and Text.Moments, UI/Journey/Text/
-- Tips.lua): each time, a day said once for the times on it, past four
-- the first to the last, then the levels after a comma, "Today at 12:47
-- and 15:10, level 20", "Today from 12:47 to 19:02, levels 19 to 20".
-- The tames' tooltip says its times the same way, without the level.
local function Foot(ts, lo, hi, now)
    return Text.Foot({ times = ts, levelFrom = lo, levelTo = hi }, now)
end

-- The fire's mark and the slip, under the mouse: one account of every
-- sitting it stands for (a list of one for a fire sat by once). "Sat by a
-- campfire", or how often, "Sat by a campfire twice", "... 3 times"; where,
-- each place once ("In Lushwater Oasis", "In Lushwater Oasis and The
-- Stagnant Oasis", only a subzone that is not its zone's name); then the
-- times and the level: "Yesterday at 21:40 and today at 08:10, levels 11
-- to 12". (9 Nov: a fire sat by three times told "Sat by a campfire" and
-- its place three times over.)
function Campfire.Tips(fires, now)
    local places, seen = {}, {}
    local ts, lo, hi = {}, nil, nil
    local j = ns.Journey.For and ns.Journey.For(ns.ownGUID)
    for _, fire in ipairs(fires) do
        local sub = fire.subZone
        if type(sub) == "string" and sub ~= "" and sub ~= MapName(fire.mapID) and not seen[sub] then
            seen[sub] = true
            places[#places + 1] = sub
        end
        ts[#ts + 1] = fire.t or 0
        local level = j and ns.JourneyRecap and ns.JourneyRecap.LevelAt(j, fire.t or 0) or nil
        if level then
            lo = (not lo or level < lo) and level or lo
            hi = (not hi or level > hi) and level or hi
        end
    end
    local lines = {}
    if places[1] then lines[1] = Capital(ns.ZonesIn(places, "in", List)) end
    lines[#lines + 1] = Foot(ts, lo, hi, now)
    local title = Capital(Campfire.WORDS)
    if #fires > 1 then title = Fmt(L["Sat by a campfire %s##times"], ns.UI.Format.Times(#fires)) end
    return title, lines
end

-- One sitting's tooltip, as its fire's alone (Campfire.Tips).
function Campfire.Tip(fire, now)
    return Campfire.Tips({ fire }, now)
end

-- A line of a menu, where a spot merges several fires or one is hidden (the
-- form's `describe`, Kind.lua): a fire sat by twice is the one place twice, so
-- only the time tells its sittings apart. "Lushwater Oasis, yesterday, 21:40",
-- or "A campfire, yesterday, 21:40" with no place to name.
function Campfire.Describe(fire)
    local sub = fire.subZone
    local place = type(sub) == "string" and sub ~= "" and sub or L["A campfire"]
    return Fmt(L["%1$s, %2$s"], place, ns.UI.Format.At(fire.t or 0, ns.Now()))
end

-- The caption's words. `said.campfire` (true): the plate's slip ("sat by a
-- campfire") found no room in the margin, so the words say it, last of
-- everything and as short as the rest of the list (", and a campfire"),
-- or lead where nothing else does ("By a campfire in Lushwater Oasis.").
-- With the slip beside the plate the words say nothing of it, but where
-- the fire is all there is they name its place ("Lushwater Oasis.") for
-- the slip to finish. "A campfire", sat by once or more at one place;
-- "campfires" at several: as short as the deaths and close calls beside
-- them, as FL's print has two lines for its words (14 Oct, rasterised:
-- "and a rest by a campfire" ran a third line past the page's foot).
-- Where they were: the subzone they share, if it is not the zone's own
-- name.
--
-- Its lead (`at` 140) comes after a long stay (120) and the company (130),
-- before a level's pin (150); its tail (`at` 90) after every other kind's.
local function One(fires)
    return #fires == 1 or Campfire.At(fires) ~= nil
end

local function Camped(fires)
    return One(fires) and L["a campfire"] or L["campfires"]
end

-- The lead where the words say it and there is no place: "By a campfire",
-- "By campfires", whole, as a translation's case goes with its noun.
local function By(fires)
    return One(fires) and L["By a campfire"] or L["By campfires"]
end

Text.RegisterCaption("campfire", {
    moment = "campfire",
    take = function(m) return m.campfire end,
    lead = { at = 140, say = function(fires, c)
        local spot = Campfire.At(fires, MapName(c.plate.mapID))
        -- The place is a subzone (no id): its phrase is ns.ZoneIn's, by
        -- the client's name. "By a campfire in Lushwater Oasis".
        if c.said.campfire then
            if not spot then return By(fires) end
            local place = ns.ZoneIn(nil, spot)
            return One(fires) and Fmt(L["By a campfire %s##zone"], place) or Fmt(L["By campfires %s##zone"], place)
        end
        return spot
    end },
    tail = { at = 90, say = function(fires, c) return c.said.campfire and Camped(fires) or nil end },
})
