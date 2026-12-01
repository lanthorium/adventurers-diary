-- A known landmark can recall a companion's deed from an earlier date.
-- Another observed stop in between distinguishes returning from resuming
-- a route after logging in at the same place.
local _, ns = ...
local Journey, Text = ns.Journey, ns.UI.JourneyText
local Narrative, L, Fmt = Text.Narrative, ns.L, ns.Fmt

local function SamePlace(a, b)
    return a.mapID == b.mapID and a.subZone == b.subZone
end

local function EarlierDrink(journey, place, before)
    local drinks = Journey.List(journey, ns.SharedDrinks.list)
    for i = #drinks, 1, -1 do
        local drink = drinks[i]
        -- Named historical claims can only keep their person binding for
        -- someone recorded in the diary.
        if type(drink.t) == "number" and type(drink.confirmedAt) == "number"
            and drink.t <= drink.confirmedAt and drink.confirmedAt < before
            and SamePlace(drink, place) and ns.Custom.Read(drink) == drink and ns.Diary.IsDiary(drink.guid) then
            local name = Text.Who(drink.guid)
            if name then return drink, Text.Written(name) end
        end
    end
end

local function ReturnStory(entry, journey, add)
    if not journey or entry.kind ~= "day" then return end
    local day = ns.DayStart(entry.from)
    local away
    for _, stop in ipairs(entry.stops or {}) do
        local place = stop.seg
        if place.mapID and place.subZone and place.subZone ~= "" and ns.JourneyID(place.diaryRecordID) then
            if away and away.to <= place.from and place.from >= entry.from
                and not SamePlace(away, place) and ns.MemorablePlaces.ID(place.mapID, place.subZone) then
                local drink, name = EarlierDrink(journey, place, math.min(day, away.from))
                if drink then
                    local title = Text.Written(place.subZone)
                    local destination = ns.ZoneIn(nil, title, "to")
                    local line = Fmt(L["I came back %1$s, where I’d shared a drink with %2$s.##zone"], destination, name)
                    local claim = Narrative.Claim("route.landmark-return", "recorded-stop-and-shared-drink", place.from, line, {
                        { record = away, fields = { "kind", "from", "to", "mapID", "subZone" } },
                        { record = place, fields = { "kind", "from", "mapID", "subZone" } },
                        { record = drink, fields = { "guid", "t", "confirmedAt", "mapID", "subZone" } },
                    }, { map = place.mapID, subzone = place.subZone, counterpart = drink.guid })
                    local claims = { claim }
                    local beat = { at = place.from, text = line, title = title, priority = 42, interlude = true,
                        mapID = place.mapID, records = { place }, evidence = { away, drink }, claims = claims,
                        outline = { { text = line, claims = claims } } }
                    Text.LinkEarlier(beat, journey, ns.SharedDrinks.list, drink, place.from, L["Read the earlier visit"])
                    add(beat)
                    return
                end
            end
            away = place
        end
    end
end

Text.RegisterLines("landmark-return", { at = 78.1, lines = function() end, episodes = ReturnStory })
