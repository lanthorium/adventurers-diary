-- An entry's prose in Your Diary (ns.UI.JourneyText): the prologue, the
-- rubric's title, the paragraphs in their order (the diary's own: the
-- opening, where the time went, who was there; and each kind's, registered
-- with Text.RegisterLines from Features/<Name>/Text.lua), "so far", and
-- the line for a first sighting in hindsight.
--
-- The module and its siblings: UI/Journey/Text/Grammar.lua.

local addonName, ns = ...

local Text = ns.UI.JourneyText
local Narrative = Text.Narrative
local Interest = ns.StoryInterest
local List = ns.UI.Format.List
local Spoken, Capital, MapName, Who = Text.Spoken, Text.Capital, Text.MapName, Text.Who
local Day, Place, Short = Text.Day, Text.Place, Text.Short
local WORDS, Glue = Text.WORDS, Text.Glue
local Upper = Text.Upper
local L, Fmt = ns.L, ns.Fmt

--------------------------------------------------------------------------
-- The prologue (JRN-13)
--------------------------------------------------------------------------

-- "This diary began at level 30, in Ashenvale." Nothing before it is
-- made up.
function Text.Prologue(prologue)
    if not prologue then return nil end
    local zone = MapName(prologue.mapID)
    if zone then
        return Fmt(L["I was level %1$d %2$s when this diary began on %3$s.##zone"], prologue.level,
            ns.ZoneIn(prologue.mapID, zone), Day(prologue.at))
    end
    return Fmt(L["I was level %1$d when this diary began on %2$s."], prologue.level, Day(prologue.at))
end

--------------------------------------------------------------------------
-- An entry (JRN-11, JRN-12)
--------------------------------------------------------------------------

-- "LEVEL 12", "WEEK OF 6 OCTOBER": the rubric over the entry, written in
-- sentence case and set in capitals here (the copywriter's §4).
function Text.Title(e, now)
    if e.kind == "day" then return Upper(Day(e.day, now)) end
    if e.kind == "week" then
        return Upper(Fmt(L["Week of %s"], Day(e.week, now)))
    end
    return Upper(Fmt(L["Level %d"], e.level))
end

-- Where a level was reached, as the opening says it: the phrase for a
-- zone or a dungeon ("in The Barrens", ns.ZoneIn / ns.DungeonIn). A
-- subzone, which has no id, is asked of the locale by its name ("in The
-- Crossroads") and its zone named after it: the second value, else nil.
local function Where(r)
    if r.dungeon then return ns.DungeonIn(r.instanceID, r.dungeon) end
    local zone = MapName(r.mapID)
    if r.subZone and r.subZone ~= "" and r.subZone ~= zone then return ns.ZoneIn(nil, r.subZone), zone end
    if zone then return ns.ZoneIn(r.mapID, zone) end
    return nil
end

-- How the entry opens: where and when it began.
local function Opening(e, now)
    if e.kind == "day" then return nil end
    if e.kind == "week" then
        local r = e.reached
        if r then
            local where, zone = Where(r)
            if zone then
                return Fmt(L["I reached level %1$d %2$s, %3$s, on %4$s.##zone"], e.level or 0,
                    where, zone, Day(r.at, now))
            elseif where then
                return Fmt(L["I reached level %1$d %2$s on %3$s.##zone"], e.level or 0, where,
                    Day(r.at, now))
            end
            return Fmt(L["I reached level %1$d on %2$s."], e.level or 0, Day(r.at, now))
        end
        return nil
    end
    if not e.known then return nil end
    if e.first then
        local first = e.places[1]
        local place = first and (first.name or MapName(first.mapID))
        if place then
            local d = first.dungeon
            local id = d and ((d.seg and d.seg.instanceID) or (d.visit and d.visit.instanceID))
            local phrase = d and ns.DungeonIn(id, place) or ns.ZoneIn(first.mapID, place)
            return Fmt(L["My first entry was on %1$s, %2$s.##zone"], Day(e.from, now), phrase)
        end
        return Fmt(L["My first entry was on %s."], Day(e.from, now))
    end
    local r = e.reached
    if not r then return nil end
    local where, zone = Where(r)
    local day = Day(r.at, now)
    if zone then return Fmt(L["I reached level %1$d on %2$s %3$s, %4$s.##zone"], e.level, day, where, zone) end
    if where then return Fmt(L["I reached level %1$d on %2$s %3$s.##zone"], e.level, day, where) end
    return Fmt(L["I reached level %1$d on %2$s."], e.level, day)
end
-- The level's dateline belongs to its rubric even while a later sitting
-- is open. The left page writes it separately from that sitting's prose,
-- so a copied `first` flag cannot restart the diary on every evening.
Text.Opening = Opening

-- The zones and their times are not told here: the ledger under the entry
-- (the zone rows) carries them, a dungeon's row marked with its doorway.
-- The prose keeps what is a story: where the time went, who was there.

-- The stop's duration covers everything there. Activity counters only
-- describe the part of a stop that the record can place in this entry.
local function StopPlace(seg, preposition)
    if seg.subZone and seg.subZone ~= "" then
        local capital, name = ns.CapitalMap(seg.mapID, seg.subZone)
        return ns.ZoneIn(nil, name or seg.subZone, preposition or (capital and "in" or "at"))
    end
    local name = MapName(seg.mapID)
    return name and ns.ZoneIn(seg.mapID, name, preposition)
end

local function StopActivity(stop, entry)
    local seg = stop.seg
    if (not entry.from or not seg.from or seg.from >= entry.from)
        and (not entry.to or not seg.to or seg.to <= entry.to) then
        return seg.act or {}
    end
end

local stopFields = { "kind", "from", "to", "mapID", "subZone" }
local durationFields = { "kind", "from", "to", "seconds", "mapID", "subZone" }
local activityFields = { "kind", "from", "to", "seconds", "mapID", "subZone", "act" }

-- A stop can share the instance's name while being on the outdoor map.
function Text.NamedRunBefore(run, outside, name)
    if run and run.kind == "dungeon" and not run.open and name and name ~= "" and run.name == name
        and (outside.kind == "stop" or outside.kind == "road")
        and run.to <= outside.from and outside.from - run.to <= ns.Journey.T.roadSampleGap
        and ns.DayStart(run.to) == ns.DayStart(outside.from) then
        return run
    end
end

local function NamedRunExit(entry, stop)
    if entry.kind ~= "day" or not stop.subZone or stop.subZone == "" or stop.from < entry.from then return end
    local owner = entry.me or ns.ownGUID
    local journey = ns.Journey.For(owner)
    local current, previous = ns.Journey.AdjacentAt(journey, stop.from)
    if current ~= stop or not previous then return end
    local direct = Text.NamedRunBefore(previous, stop, stop.subZone)
    if direct then return { name = direct.name, sources = { { record = direct, fields = { "kind", "to", "name" } } } } end
    if previous.mapID ~= stop.mapID or previous.to >= stop.from then return end
    local _, preceding = ns.Journey.AdjacentAt(journey, previous.from)
    local run = Text.NamedRunBefore(preceding, previous, stop.subZone)
    if not run then return end
    for _, match in ipairs(ns.Matches.All(owner)) do
        if Text.MatchReturnTiming(match, previous, stop) then
            return { name = run.name, sources = {
                { record = run, fields = { "kind", "to", "name" } },
                { record = previous, fields = { "kind", "from", "to", "mapID" } },
                { record = match, fields = { "startedAt", "completeAt", "winner", "faction" } },
            } }
        end
    end
end

local function StopClaim(seg, predicate, words, fields, arguments, unit, exit)
    arguments = arguments or { map = seg.mapID, subzone = seg.subZone }
    local sources = { { record = seg, fields = fields } }
    for _, source in ipairs(exit and exit.sources or {}) do sources[#sources + 1] = source end
    return Narrative.Claim(predicate, "recorded-stop-detail", seg.from, words, sources, arguments, unit)
end

local function StopTime(stop, entry)
    local seg = stop.seg
    local first, last = seg.from, seg.to
    if first and last then first, last = math.max(first, entry.from or first), math.min(last, entry.to or last) end
    -- The recap may prorate activity time across a partial segment. Only
    -- certify a count observed over the whole stop or a continuous clip.
    local exact = first and last and (first == seg.from and last == seg.to or not seg.seconds or seg.seconds == seg.to - seg.from)
        and stop.seconds == (first == seg.from and last == seg.to and seg.seconds or last - first)
    return first, last, exact
end

local function StopLine(stop, entry, where, exit)
    local seg = stop.seg
    local first, last, exact = StopTime(stop, entry)
    local duration = exact and Spoken(stop.seconds)
    local line = duration and Fmt(L["I spent %1$s %2$s.##zone"], duration, where)
        or Fmt(L["I stopped %s.##zone"], where)
    if exit then
        local name = Text.Written(exit.name)
        line = duration and Fmt(L["I spent %1$s outside %2$s."], duration, name)
            or Fmt(L["I came back outside %s."], name)
    end
    local elapsed = { map = seg.mapID, subzone = seg.subZone, from = first, to = last, seconds = stop.seconds }
    local claims = { exact and StopClaim(seg, "route.stayed", line, durationFields, elapsed, nil, exit)
        or StopClaim(seg, "route.stopped", line, stopFields, nil, nil, exit) }
    local act = StopActivity(stop, entry)
    if act then
        if (act.combat or 0) > 0 then
            if exit or act.combat < 120 or not exact then
                local fighting = act.combat < 120 and L["I fought briefly there."]
                    or Fmt(L["I fought there for %s."], Spoken(act.combat))
                claims[#claims + 1] = StopClaim(seg, "route.fought", fighting, activityFields)
                return line .. " " .. fighting, claims
            end
            local fighting = Fmt(L["I spent %1$s %2$s, including %3$s of fighting.##zone"], duration, where, Spoken(act.combat))
            local unit = {}
            return fighting, { StopClaim(seg, "route.stayed", fighting, durationFields, elapsed, unit),
                StopClaim(seg, "route.fought", fighting, activityFields, nil, unit) }
        end
        if stop.main == "questing" then
            local quests = L["I worked on some quests while I was there."]
            claims[#claims + 1] = StopClaim(seg, "route.questing", quests, activityFields)
            return line .. " " .. quests, claims
        end
    end
    return line, claims
end

-- The destination belongs to the time of arrival.
function Text.TransportDestination(trip)
    local name = trip.mapID1 ~= trip.mapID2 and MapName(trip.mapID2)
    return name and ns.ZoneIn(trip.mapID2, name, "to"), name
end

function Text.TransportClaim(trip, at, words, unit)
    return Narrative.Claim("route.travelled", "recorded-transport", at, words, {
        { record = trip, fields = { "kind", "from", "to", "mapID1", "mapID2" } },
    }, { mode = trip.kind, origin = trip.mapID1, destination = trip.mapID2 }, unit)
end

local function Trips(e)
    local list = {}
    local function Add(trips, words, unknown)
        for _, trip in ipairs(trips or {}) do
            local at = trip.to or e.from or 0
            if (not e.from or at >= e.from) and (not e.to or at < e.to) then
                local destination, name = Text.TransportDestination(trip)
                local arrival = name and { mapID = trip.mapID2, name = name, t = at, transport = true } or nil
                local line = destination and Fmt(words, destination) or unknown
                list[#list + 1] = { text = line, at = at, arrival = arrival, order = #list + 1, record = trip,
                    destination = destination }
            end
        end
    end
    Add(e.flights, L["I flew %s.##zone"], L["I took a flight."])
    Add(e.boats, L["I took the boat %s.##zone"], L["I took a boat."])
    table.sort(list, Narrative.Earlier)
    return list
end

local function RouteLines(e, told, mainStop, detail)
    local route = Trips(e)
    for _, stop in ipairs(e.stops or {}) do
        route[#route + 1] = { stop = stop, at = math.max(e.from or 0, stop.seg.from or 0), order = #route + 1 }
    end
    table.sort(route, Narrative.Earlier)
    local lines, routine, claims = {}, {}, {}
    local function AtMainStop(seg)
        return mainStop and mainStop.mapID and seg.mapID == mainStop.mapID and seg.subZone == mainStop.subZone
    end
    local function Write(words, evidence, segment)
        if detail then return detail(words, evidence, segment) end
        lines[#lines + 1] = words
        for _, claim in ipairs(evidence or {}) do claims[#claims + 1] = claim end
    end
    local function WriteRoutine()
        if #routine == 1 then
            local beat = routine[1]
            Write(StopLine(beat.stop, e, beat.place))
        elseif #routine > 1 then
            local places, stops, previous, fought = {}, {}, nil, nil
            local elapsed, last, exact, durationSources = 0, nil, true, {}
            for _, beat in ipairs(routine) do
                local seg = beat.stop.seg
                if not previous or seg.mapID ~= previous.mapID or seg.subZone ~= previous.subZone then
                    places[#places + 1] = beat.place
                    stops[#stops + 1] = seg
                end
                previous, fought = seg, fought or (beat.combat > 0 and seg or nil)
                local from, to, timed = StopTime(beat.stop, e)
                exact = exact and timed and (not last or from >= last)
                last = to
                elapsed = elapsed + beat.stop.seconds
                durationSources[#durationSources + 1] = { record = seg, fields = durationFields }
            end
            local words, evidence
            local ordered = true
            for i = 2, #stops do
                if not stops[i - 1].to or not stops[i].from or stops[i - 1].to > stops[i].from then
                    ordered = false
                    break
                end
            end
            if #places == 1 and exact then
                words = Fmt(L["I spent %1$s %2$s.##zone"], Spoken(elapsed), places[1])
                evidence = { Narrative.Claim("route.stayed", "recorded-stop-detail", routine[1].at, words, durationSources,
                    { map = previous.mapID, subzone = previous.subZone, seconds = elapsed }) }
            elseif ordered and #stops == 3 and stops[1].mapID and stops[1].mapID == stops[3].mapID
                and stops[1].subZone == stops[3].subZone then
                words = Fmt(L["I stopped %1$s, went on %2$s, then came back.##zone"], places[1], StopPlace(stops[2], "to"))
            elseif #places > 1 then
                local last = table.remove(places)
                words = Fmt(L["I stopped %1$s, then %2$s.##zone"], List(places), last)
            else
                words = Fmt(L["I stopped %s.##zone"], places[1])
            end
            if not evidence then
                local unit = {}
                evidence = {}
                if ordered then
                    for _, seg in ipairs(stops) do
                        evidence[#evidence + 1] = StopClaim(seg, "route.stopped", words, stopFields, nil, unit)
                    end
                end
            end
            Write(words, evidence)
            if fought then
                local combat = L["I fought briefly along the way."]
                Write(combat, { StopClaim(fought, "route.fought", combat, activityFields) })
            end
        end
        routine = {}
    end
    for _, beat in ipairs(route) do
        local stop = beat.stop
        local where = stop and StopPlace(stop.seg)
        local act = stop and StopActivity(stop, e)
        local combat = act and act.combat or 0
        local questing = act and stop.main == "questing" and combat == 0
        local exit = stop and NamedRunExit(e, stop.seg)
        local short = e.kind == "day" and where and stop.seconds < 15 * 60
        -- Keep substantial stops and recorded travel as boundaries. A trip
        -- already told in the main account still breaks the run in Details.
        if not exit and not detail and short and combat < 120 and not questing then
            local previous = routine[#routine]
            if previous and AtMainStop(previous.stop.seg) ~= AtMainStop(stop.seg) then WriteRoutine() end
            beat.place, beat.combat = where, combat
            routine[#routine + 1] = beat
        else
            WriteRoutine()
            if short and questing and not exit then
                local words = Fmt(L["I worked on some quests %s.##zone"], where)
                Write(words, { StopClaim(stop.seg, "route.questing", words, activityFields) }, stop.seg)
            elseif where then
                local words, evidence = StopLine(stop, e, where, exit)
                Write(words, evidence, stop.seg)
            elseif beat.record and not (told and told[beat.record]) then
                local record = beat.record
                Write(beat.text, { Narrative.Claim("route.travelled", "recorded-transport", beat.at, beat.text, {
                    { record = record, fields = { "kind", "from", "to", "mapID1", "mapID2" } },
                }, { mode = record.kind, origin = record.mapID1, destination = record.mapID2 }) })
            end
        end
    end
    WriteRoutine()
    if #lines > 0 then return table.concat(lines, " "), claims end
end

-- "With Tester Testerson for four hours and Kaelith Dawnsong briefly."
local PEOPLE = { max = 4, shown = 3, more = ns.UI.Format.OTHERS }
-- On Text too, for the meeting's tooltip (UI/Journey/Text/Tips.lua) to
-- list people the same way.
Text.PEOPLE = PEOPLE

local function People(e)
    local parts, flags, grouped, stillGrouped, continuing = {}, {}, {}, {}, 0
    for _, person in ipairs(e.people) do
        local name = Who(person.guid)
        if name then
            if person.grouped and not person.company then
                local list = person.continuing and stillGrouped or grouped
                list[#list + 1] = name
            else
                parts[#parts + 1] = person.seconds >= 300 and Fmt(L["%1$s for %2$s##with"], name, Spoken(person.seconds))
                    or name
                flags[#flags + 1] = person.continuing == true
                if person.continuing then continuing = continuing + 1 end
            end
        end
    end
    local party, still = List(grouped, PEOPLE), List(stillGrouped, PEOPLE)
    local partyLine = party and Fmt(L["I grouped with %s along the way."], party)
    if still then
        local line = Fmt(L["I was still grouped with %s."], still)
        partyLine = partyLine and line .. " " .. partyLine or line
    end
    local limit = #parts > PEOPLE.max and PEOPLE.shown or #parts
    local shownContinuing = 0
    for i = 1, limit do if flags[i] then shownContinuing = shownContinuing + 1 end end
    if shownContinuing > 0 and continuing < #parts then
        local sentences, run, flag = {}, {}, flags[1]
        for i = 1, limit do
            if flags[i] ~= flag then
                sentences[#sentences + 1] = Fmt(flag and L["I was still with %s."] or L["I was with %s."], List(run))
                run, flag = {}, flags[i]
            end
            run[#run + 1] = parts[i]
        end
        sentences[#sentences + 1] = Fmt(flag and L["I was still with %s."] or L["I was with %s."], List(run))
        if limit < #parts then
            sentences[#sentences + 1] = ns.Plural(#parts - limit,
                L["I was with %d other person as well.|I was with %d other people as well.##plural"])
        end
        if partyLine then sentences[#sentences + 1] = partyLine end
        return table.concat(sentences, " ")
    end
    local list = List(parts, PEOPLE)
    local companyLine = list and Fmt(continuing == #parts and L["I was still with %s."] or L["I was with %s."], list)
    if companyLine and partyLine then return companyLine .. " " .. partyLine end
    return companyLine or partyLine
end

local function Reunions(e, alreadyNamed, tell)
    if not e.reunions or #e.reunions == 0 then return nil end
    local continuing = {}
    for _, person in ipairs(e.people) do
        if person.continuing then continuing[person.guid] = true end
    end
    local lines, named, records = {}, {}, {}
    for _, reunion in ipairs(e.reunions) do
        local name = not continuing[reunion.guid] and not (alreadyNamed and alreadyNamed[reunion.guid]) and Who(reunion.guid)
        if name then
            local count = reunion.days == 1 and L["a##one"] or WORDS[reunion.days] or tostring(reunion.days)
            local days = Glue(ns.Plural(reunion.days, L["%s day|%s days##plural"], count))
            local words = reunion.grouped and L["I grouped with %1$s again after %2$s."]
                or L["I crossed paths with %1$s again after %2$s."]
            local line = Fmt(words, name, days)
            if tell then
                tell(line, reunion)
            else
                lines[#lines + 1] = line
                for _, source in ipairs(reunion.sources or {}) do records[#records + 1] = source end
            end
            named[reunion.guid] = true
        end
    end
    return #lines > 0 and table.concat(lines, " ") or nil, named, records
end

local function Additions(e)
    local names = {}
    for _, addition in ipairs(e.additions or {}) do
        local name = Who(addition.guid)
        if name then names[#names + 1] = name end
    end
    local list = List(names, PEOPLE)
    return list and Fmt(L["I inked %s into my diary."], list) or nil
end

-- A fight in a few words. A stranger the buffer has let go is described
-- as the mark kept them ("lost to a level 16 Dwarf Hunter", Text.FoeName:
-- the plate's strip says the same), or, with nothing kept, "a fight" and
-- how it ended (JRN-10).
function Text.Fight(mark, index)
    local guid = ns.Journey.FightWho(mark, index)
    local name = guid and Who(guid)
    local foe = not name and Text.FoeName(Text.FoeOf(mark, index)) or nil
    if mark.outcome == "won" then
        return name and Fmt(L["beat %s"], name) or foe and Fmt(L["beat %s##foe"], foe) or L["won a fight"]
    end
    return name and Fmt(L["lost to %s"], name) or foe and Fmt(L["lost to %s##foe"], foe) or L["lost a fight"]
end

local function Fights(e, index)
    local parts = {}
    for _, mark in ipairs(e.fights) do parts[#parts + 1] = Text.Fight(mark, index) end
    local list = List(parts, { max = 4, shown = 3 })
    if not list then return nil end
    return Fmt(L["I %s."], list)
end

-- Two sentences as one paragraph, either may be missing.
local function Join(a, b)
    if a and b then return a .. " " .. b end
    return a or b
end

-- A quiet stretch still says something, briefly.
local function Quiet(e)
    -- A sitting is only part of its level. Missing words there cannot
    -- establish that nothing happened at the level as a whole.
    if e.kind == "week" or e.at or e.sitting then return nil end
    if e.seconds <= 0 then return L["I have no entry for the road at this level."] end
    return nil
end

-- The entry's paragraphs in the diary's voice (Text.Lines), in order: the
-- opening (where and when it began), where the time went (the stops, the
-- flights), who was there (people, fights), then each kind's paragraph in
-- its place, and a word for a quiet stretch where there is no more than
-- the opening. The player's own note is not among them: Text.Note gives
-- it, to be set in their hand. `index` is Journey.FightIndex's, built
-- once per page.
--
-- What is the diary's own is written here (PARAGRAPHS, numbered by hand).
-- Every other kind with a paragraph of its own registers it
-- (Text.RegisterLines), so a feature's file (Features/<Name>/, loaded
-- after UI/) adds to every entry's prose without this file knowing of it
-- (.claude/skills/new-feature/folder.md). Today's: the
-- diary's opening 10, time 20, people 30; a kind registered from
-- Features/<Name>/ says its number there. Leave gaps. At
-- equal numbers the diary's paragraph goes first, then the kinds in the
-- order they registered.
--
-- `spec` (Text.RegisterLines(key, spec)), `key` the kind's name, never one
-- of PARAGRAPHS' keys; registering a key again replaces it:
--   at      its place among the paragraphs
--   lines   function(e, now, index, summary) → its paragraph (its sentences joined
--           by a space), or nil where it has nothing to say: e the entry
--           (its gathered lists, by the recap moment's `entry`), now and
--           index as Text.Lines has them. The day overview passes summary=true.
--           Detail writers can use the original passage in their fifth
--           argument, before records are claimed by the narrative.
--   run     optional: the name of a paragraph several kinds write
--           together ("combat": the fights' paragraph, which more than
--           one feature writes). The first of them with something to
--           say starts it, in its place; each after it with something to
--           say runs on in it, after a space, rather than starting one
--           of its own. So kinds told as one paragraph can live apart.
--   episodes optional: (e, journey, add) offers concise stories grounded
--            in linked records, with their outcome time and source records.
--            automatic=false omits an episode from ordinary automatic selection.
--            detailsOnly=true keeps only choices the reader already made.
--            join(previous, next) and compose(group) can write adjacent
--            related episodes in one paragraph, preserving their own ids.
--            questPickup = { record, write(previous, claimIndex, guest) } offers a
--            quest ending after a selected scene ending with that recorded pickup.
--            The planner checks the order and note boundaries before asking for words.
--            supporting=true allows a quiet episode only beside a story
--            that can join it.
--            questInterlude allows an independent deed between selected
--            stages of the same outdoor quest attempt.
--            routineActivity can lead a quiet passage or support a subject
--            through join/compose. Otherwise its records feed Details.
--            placeReading = { record, write(place, segment) } can locate
--            a standalone sentence if the preceding prose hasn't done so.
--            records are the facts told. evidence is optional evidence
--            that the story uses without taking it out of another account.
--            sharedOutcome lets alternate accounts of one outcome hide together.
--   refinePlan optional: (scope, journey, phases, plan, hidden) arranges
--            related episodes after selection and before passages are written.
--   refinePassage optional: (phase, journey, paragraphs) adds context to
--            the composed dated paragraphs and their source claims.
--   lines may return source records second and claim descriptions for the exact wording third.
--   origin   optional: the source of the paragraph if it describes one
--            particular event. Allows the fallback to use the same story ID.
--   activityOpening  optional opener when a recorded crossing leads to the story's activity
--   outing   false if the paragraph belongs in the details by default
--   onlyInDetails  true to omit the paragraph from the complete map account as well
--            A details-only writer may return several { text, key, claims } blocks.
--   detailActions optional: (phase, owner, notes, list) appends timed Details links.
--   groupDetails optional: (rows, story, phase, journey, owner, notes, render)
--            returns the ordered Details rows. render(words, claims, firstRow)
--            returns a replacement for a group when its sources can be bound.
local function PeopleDetails(e, index, toldReunions, withoutFights)
    local people = Join(Join(People(e), Reunions(e, toldReunions)), Additions(e))
    if withoutFights then return people end
    return Join(people, Fights(e, index))
end

local PARAGRAPHS = {
    { at = 10, key = "opening", lines = function(e, now) return Opening(e, now) end },
    { at = 20, key = "time", lines = function(e)
        local line, claims = RouteLines(e)
        return line, nil, claims
    end },
    { at = 30, key = "people", lines = function(e, now, index)
        return PeopleDetails(e, index)
    end },
}
-- The diary's paragraphs are the registry's core entries, first among
-- the kinds at their numbers; Ordered() is every paragraph in its place,
-- sorted again only when a kind registers or leaves.
local paragraphKinds = ns.Registry.New({
    what = "Text.RegisterLines(key, { at, lines = function(e, now, index) ... })",
    key = "key", order = "at",
    check = function(key, spec) return type(spec.at) == "number" and type(spec.lines) == "function" end,
})
for _, p in ipairs(PARAGRAPHS) do paragraphKinds:Core(p.key, p, -1) end

function Text.RegisterLines(key, spec)
    return paragraphKinds:Add(key, spec)
end

-- A provider can give an independent action a single exact wording.
-- Connected scenes can instead submit several sentence roles to realize.
function Text.Story(beat)
    if not beat.outline and type(beat.text) == "string" and beat.text ~= "" then
        beat.outline = { { text = beat.text, claims = beat.claims } }
    end
    return beat
end

-- A dated feature record can supply its own chapter beat. Read the
-- gathered entry so a hidden record or another character cannot reappear.
-- Written cards and edits keep their separate place in the diary.
function Text.RecordEpisodes(field, priority, describe)
    return function(entry, journey, add)
        for _, item in ipairs(entry[field] or {}) do
            local record = item.rec or item
            if type(record.t) == "number" and not (record.custom or record.customOf or record.inserted) then
                local beat = describe(item, entry, journey)
                if beat then
                    beat.at = beat.at or record.t
                    beat.priority = beat.priority or priority
                    beat.records = beat.records or { record }
                    add(Text.Story(beat))
                end
            end
        end
    end
end

local function PlaceVisit(record, entry)
    -- Let the ordinary route account tell a fully recorded stop.
    for _, stop in ipairs(entry.stops or {}) do
        local seg = stop.seg
        if seg.mapID == record.mapID and seg.subZone == record.subZone
            and seg.from <= record.t and record.t < seg.to then return end
    end
    local name = Text.Written(record.subZone)
    if name == "" then return end
    local line = Fmt(L["I visited %s."], name)
    local claim = Narrative.Claim("route.memorable-place", "recorded-place-visit", record.t, line,
        { { record = record, fields = { "t", "mapID", "subZone", "placeID", "observedSince" } } })
    return line, name, claim
end

Text.RegisterLines("memorable-place", { at = 78,
    episodes = Text.RecordEpisodes("memorablePlaceVisits", 46, function(record, entry)
        local line, name, claim = PlaceVisit(record, entry)
        if line then
            return { text = line, title = name, interlude = true, claims = { claim } }
        end
    end),
    lines = function(entry)
        local lines, claims = {}, {}
        for _, record in ipairs(entry.memorablePlaceVisits or {}) do
            local line, _, claim = PlaceVisit(record, entry)
            if line then
                lines[#lines + 1] = line
                claims[#claims + 1] = claim
            end
        end
        if lines[1] then return table.concat(lines, " "), nil, claims end
    end,
})

-- Recheck the actual record when an earlier chapter is opened. It may
-- have been forgotten, edited or pruned since this page was drawn.
function Text.LinkEarlier(beat, journey, field, prior, at, label)
    local guid = prior.guid
    beat.relatedAt, beat.relatedLabel = prior.t, label
    beat.chapterFrom, beat.chapterTo = prior.t, at
    beat.relatedAvailable = function()
        if journey ~= ns.Journey.Mine() or prior.custom or prior.guid ~= guid then return false end
        for _, rec in ipairs(ns.Journey.List(journey, field)) do
            if rec == prior then return true end
        end
        return false
    end
end

-- Takes a kind's paragraph out of every entry's prose again (a test's own
-- kind).
function Text.RemoveLines(key)
    paragraphKinds:Remove(key)
end

-- Every paragraph in its order, the diary's and the kinds': { at, key,
-- lines, run }. For the tests too.
function Text.Paragraphs()
    return paragraphKinds:Ordered()
end

local function VisitLine(visit)
    local name = visit.name and Text.Written(visit.name)
    if name and name ~= "" then return Fmt(L["I visited %s."], name) end
    if visit.instanceType == "party" then return L["I entered a dungeon."] end
    if visit.instanceType == "raid" then return L["I entered a raid."] end
    return L["I entered a dungeon or raid."]
end

-- `withoutOpening` is used when the rubric's level-wide dateline has
-- already been written. All remaining paragraphs are asked of the same
-- selected sitting as its plates; registered kinds and shared runs keep
-- their full account, including events that have no map position.
function Text.Lines(e, now, index, withoutOpening, keys, origins, evidence, includeDetails, passage)
    local lines, runs, opening = {}, {}, false
    for _, p in ipairs(Text.Paragraphs()) do
        local text, _, claims
        if (includeDetails or not p.onlyInDetails) and not (withoutOpening and p.key == "opening") then
            text, _, claims = p.lines(e, now, index, nil, passage)
        end
        if text and p.key == "opening" then opening = true end
        local at = text and p.run and runs[p.run]
        if type(text) == "table" then
            for _, block in ipairs(text) do
                lines[#lines + 1] = block.text
                if keys then keys[#lines] = p.key .. ":" .. block.key end
                if evidence then evidence[#lines] = block.claims end
            end
        elseif at then
            lines[at] = lines[at] .. " " .. text
            if evidence and type(claims) == "table" then
                local gathered = ns.ListFor(evidence, at)
                for _, claim in ipairs(claims) do gathered[#gathered + 1] = claim end
            end
        elseif text then
            lines[#lines + 1] = text
            if keys then keys[#lines] = p.key end
            if origins and p.origin then origins[#lines] = p.origin(e) end
            if evidence and type(claims) == "table" then
                local gathered = ns.ListFor(evidence, #lines)
                for _, claim in ipairs(claims) do gathered[#gathered + 1] = claim end
            end
            if p.run then runs[p.run] = #lines end
        end
    end
    -- A dateline alone is quiet; one substantive paragraph is already a
    -- story. This distinction matters when the dateline is written
    -- separately, and when a recorded event has no captured route time.
    if #lines == 0 or (#lines == 1 and opening) then
        local quiet = Quiet(e)
        if quiet then
            lines[#lines + 1] = quiet
            if keys then keys[#lines] = "quiet" end
        end
    end
    if e.kind == "day" then
        for _, visit in ipairs(e.attempts or {}) do
            local line = VisitLine(visit)
            local fields = { "id", "name", "instanceID", "startedAt" }
            if not visit.name or visit.name == "" then fields[#fields + 1] = "instanceType" end
            local claims = { Narrative.Claim("instance.visited", "recorded-instance-entry", visit.startedAt, line, {
                { record = visit, fields = fields },
            }, { visit = visit.id, instance = visit.instanceID }) }
            for _, pull in ipairs(visit.pulls or {}) do
                if pull.name then
                    local attempt = Fmt(L["I attempted %s."], Text.Written(pull.name))
                    line = Join(line, attempt)
                    if type(pull.id) == "number" and type(pull.start) == "number" then
                        claims[#claims + 1] = Narrative.Claim("encounter.attempted", "recorded-encounter-start", pull.start, attempt, {
                            { record = visit, collection = "pulls", match = { id = pull.id, start = pull.start },
                                fields = { "id", "start", "name" } },
                        }, { visit = visit.id, encounter = pull.id })
                    end
                    break
                end
            end
            lines[#lines + 1] = line
            if keys then keys[#lines] = "visit:" .. (visit.id or visit.startedAt) end
            if origins then origins[#lines] = visit end
            if evidence then evidence[#lines] = claims end
        end
    end
    return lines
end

local function PassagePlace(mapID, name, role)
    if name and name ~= "" then return ns.ZoneIn(nil, Text.Written(name), role) end
    local zone = MapName(mapID)
    return zone and ns.ZoneIn(mapID, zone, role == "at" and "in" or role)
end

local function RestedLogin(record, entry, journey)
    local sitting = journey and ns.Sittings.At(journey, record.t)
    local origin = sitting and sitting.from or entry.outingFrom or entry.from
    local opening = record.t == origin
    local zone = record.zone and record.zone ~= "" and record.zone or MapName(record.mapID)
    local name = record.subZone
    local words = opening and L["I began %s.##zone"] or L["I started again %s.##zone"]
    local english = words == "I began %s." or words == "I started again %s."
    local where = name and name ~= "" and name ~= zone and ns.ZoneIn(nil, Text.Written(name), "in", english)
        or zone and ns.ZoneIn(record.mapID, Text.Written(zone), "in", english)
    local line = where and Fmt(words, where) or (opening and L["I began somewhere I could rest."]
        or L["I started again somewhere I could rest."])
    local claim = Narrative.Claim("route.rested-login", "recorded-resting-at-login", record.t, line,
        { { record = record, fields = { "t", "mapID", "zone", "subZone" } } })
    return line, { claim }, where and { mapID = record.mapID, name = name and name ~= "" and name or zone, t = record.t }
end

function Text.DayPassage(e, now, index)
    local passage = e.passage
    if not passage then return nil end
    local kind = passage.kind
    if kind == "note" then
        return (Text.Note({ notes = { passage } }))
    elseif kind == "crossing" then
        local person = Who(passage.guid)
        local from, to = PassagePlace(passage.fromMap), PassagePlace(passage.toMap)
        if person and from and to then
            return Fmt(L["I was with %1$s %2$s and later %3$s.##zone"], person, from, to)
        end
    elseif kind == "death_stop" then
        local stop = PassagePlace(passage.stopMap, passage.stopName, "at")
        return stop and Fmt(L["I stopped %s.##zone"], stop) or nil
    elseif kind == "death" then
        return nil
    elseif kind == "stop" then
        local stop = PassagePlace(passage.stopMap, passage.stopName, "at")
        if stop then return Fmt(L["I stopped %s.##zone"], stop) end
    elseif kind == "quest" then
        return Fmt(L["I turned in “%s”."], Text.Written(passage.name))
    elseif kind == "gear" then
        return Fmt(L["I equipped %s."], Text.Written(passage.name))
    elseif kind == "find" then
        local word = passage.authored and L["I kept a note of finding %s for the first time."] or L["I found %s."]
        return Fmt(word, Text.Written(passage.name))
    elseif kind == "visit" then
        return VisitLine(passage)
    elseif kind == "detail" then
        for _, paragraph in ipairs(Text.Paragraphs()) do
            local key = paragraph.key
            if paragraph.outing ~= false and key ~= "opening" and key ~= "time" and key ~= "people" then
                local line = paragraph.lines(e, now, index, true)
                if line and line ~= "" then return line end
            end
        end
        local login = e.restedLogins and e.restedLogins[1]
        if login then return (RestedLogin(login, e, ns.Journey.For(e.me or ns.ownGUID))) end
        if not passage.mapID then return People(e) or Fights(e, index) end
    end
    local place = passage.name and Text.Written(passage.name) or MapName(passage.mapID)
    return place and Fmt(L["I visited %s."], place)
end

local Original = Narrative.Source

local PASSAGE_LEAD = { crossing = true, quest = true, find = true }

local function LeadPassage(passage)
    return passage and (PASSAGE_LEAD[passage.kind] or (passage.kind == "gear" and passage.authored))
end

local function QuestingStop(phase)
    for _, stop in ipairs(phase.stops or {}) do
        local seg = stop.seg
        if stop.main == "questing" and (not phase.from or not seg.from or seg.from >= phase.from)
            and (not phase.to or not seg.to or seg.to <= phase.to) then
            local where = StopPlace(seg)
            if where then return seg, where end
        end
    end
end

local function CanLead(phase, episode)
    if not Interest.Automatic(episode) then return false end
    if episode.interestScore >= Interest.main then return true end
    if LeadPassage(phase.passage) or #(phase.attempts or {}) > 0 or #(phase.flights or {}) > 0
        or #(phase.boats or {}) > 0 or #(phase.fights or {}) > 0 then return false end
    for _, person in ipairs(phase.people or {}) do
        if Who(person.guid) then return false end
    end
    for _, stop in ipairs(phase.stops or {}) do
        if stop.main == "questing" and episode.kind ~= "chronicle" then return false end
    end
    return true
end

local function IndependentDeed(episode, owner, saved)
    return episode.authored or saved[episode.id] or episode.outingMilestone
        or episode.interestScore >= Interest.main and Interest.Automatic(episode)
            and not (episode.crossing or episode.incidental or episode.partyJoin or episode.routineLoot
                or Narrative.IsRoutineActivity(episode, owner))
end

-- A closing paragraph can span receipts at the final stop. Leave them
-- independent when a separate foreground deed belongs inside that span.
local function ClosingInterrupted(ending, options, saved, owner)
    local covered = {}
    for _, record in ipairs(ending.records) do covered[Original(record)] = true end
    for _, record in ipairs(ending.evidence) do covered[Original(record)] = true end
    for _, other in ipairs(options) do
        if ending.at < other.at and other.at < ending.endAt and IndependentDeed(other, owner, saved) then
            local known = #(other.records or {}) > 0
            for _, record in ipairs(other.records or {}) do known = known and covered[Original(record)] end
            if not known then return true end
        end
    end
end

local function FreeHandIn(episode, owner, saved)
    return episode.sceneHandIn and not (episode.manuallyChosen or episode.authored or saved[episode.id]
        or ns.JournalMemories.GetEncounterNote(owner, episode.id))
end

local function ArrivalHandIn(ending, options, plan, owner, saved, hiddenRecords)
    local arrival = ending.arrivalHandIn
    local match
    for _, option in ipairs(options) do
        if arrival.from <= option.at and option.at < ending.at and FreeHandIn(option, owner, saved) then
            local record = option.sceneHandIn.record
            if record.mapID == ending.mapID then
                if match or option.chosen or plan.claimed[record] or hiddenRecords[record] then return end
                match = option
            end
        end
    end
    if not match or #ns.JournalMemories.EncounterNotes(owner, arrival.from, ending.at + 1) > 0 then return end
    for _, option in ipairs(options) do
        if option ~= match and option.at >= match.at and option.at < ending.at
            and IndependentDeed(option, owner, saved) then return end
    end
    local receipt = match.sceneHandIn
    ending.text, ending.claims = arrival.write(receipt)
    ending.outline = nil
    ending.records[#ending.records + 1] = receipt.record
    -- Witnesses and earlier acceptance can still be looked up with the deed.
    ending.sources, ending.sourceClaims, ending.sourceRecords = {}, {}, {}
    local function Detail(line, claims, record)
        local at = #ending.sources + 1
        ending.sources[at], ending.sourceClaims[at], ending.sourceRecords[at] = line, claims, record
    end
    if match.text and match.text ~= receipt.words then Detail(match.text, match.claims, receipt.record) end
    for i, line in ipairs(match.sources or {}) do
        Detail(line, match.sourceClaims and match.sourceClaims[i], match.sourceRecords and match.sourceRecords[i])
    end
end

local function PlanHuntEndings(scope, journey, options, choose, owner, saved, hiddenRecords)
    local hunts = {}
    for _, episode in ipairs(options) do
        local done = episode.huntCompletion
        if episode.chosen and done and not (episode.authored or episode.manuallyChosen or hiddenRecords[done]
            or ns.JournalMemories.GetEncounterNote(owner, episode.id)) then
            local key = done.questID .. ":" .. done.cycle
            -- A repeated or ambiguous completion remains a lookup detail.
            hunts[key] = hunts[key] == nil and episode or false
        end
    end
    for _, episode in ipairs(options) do
        if FreeHandIn(episode, owner, saved) then
            local record = episode.sceneHandIn.record
            local hunt = hunts[record.questID .. ":" .. record.cycle]
            local done = hunt and hunt.huntCompletion
            local sitting = done and ns.Sittings.At(journey, done.t)
            if sitting and done.title == record.title and done.t < record.t and record.t <= sitting.to
                and ns.DayStart(done.t) == ns.DayStart(record.t) and scope.from <= done.t and record.t < scope.to
                and #ns.JournalMemories.EncounterNotes(owner, done.t, record.t + 1) == 0 then
                choose(episode, false, "hand-in-after-hunt")
                if episode.chosen then
                    episode.huntEnding = hunt
                    episode.compose, episode.join, episode.follow, episode.quest.handIn = nil, nil, nil, nil
                    hunts[record.questID .. ":" .. record.cycle] = false
                end
            end
        end
    end
end

local function StoryID(episode)
    if episode.id then return episode.id end
    for _, value in ipairs(episode.records or {}) do
        local rec = Original(value)
        if type(rec) == "table" and ns.JourneyID(rec.diaryRecordID) then
            return episode.kind .. ":" .. rec.diaryRecordID
        end
    end
    if episode.thread then return episode.kind .. ":" .. episode.thread end
end

local function PartyJoinID(at, guid)
    return ("party-join:%d:%s"):format(at, guid)
end

local function CompanionEpisodes(scope, add)
    for _, join in ipairs(scope.partyJoins or {}) do
        local name = Who(join.guid)
        if name then
            add("party-join", Text.Story({ at = join.t, title = Text.Written(name), person = join.guid,
                text = Fmt(L["I grouped with %s."], Text.Written(name)), partyJoin = join.guid,
                automatic = false, detail = true, priority = 35, records = { join.row },
                id = PartyJoinID(join.t, join.guid) }))
        end
    end
    for _, moment in ipairs(scope.companionMoments or {}) do
        local guid, rec = moment.guid, moment.rec
        local name = Who(guid)
        if name then
            name = Text.Written(name)
            local tag, title, line
            if moment.kind == "death" then
                tag, title = "companion-death", Fmt(L["%s died"], name)
                line = Fmt(L["%s died during the outing."], name)
            else
                tag, title = "companion-rare", Text.Written(rec.name)
                line = Fmt(L["%1$s brought down %2$s."], name, title)
            end
            local event = moment.kind == "rare" and (rec.npcID or rec.name) or ""
            add(tag, Text.Story({ at = rec.time, title = title, text = line, person = guid,
                id = ("%s:%d:%s:%s"):format(tag, rec.time, event, guid), records = { rec },
                priority = moment.kind == "rare" and 62 or 52, automatic = moment.kind ~= "death",
                actors = moment.kind == "rare" and { [guid] = true } or nil }))
        end
    end
end

local function UninterruptedArrival(phase, arrival, through)
    if not arrival then return end
    local name = arrival.subZone or arrival.name
    local zoneID = ns.ZoneOf(arrival.mapID) or arrival.mapID
    local zone = arrival.zone or MapName(zoneID)
    through = through or math.huge
    local function Left(seg)
        if not (arrival.t and seg.to > arrival.t and seg.from <= through) then return end
        local mapID = ns.ZoneOf(seg.mapID) or seg.mapID
        local stoppedIn = MapName(mapID)
        return arrival.transport and zoneID and mapID and zoneID ~= mapID
            or zone and stoppedIn and stoppedIn ~= zone
            or not arrival.transport and seg.subZone and seg.subZone ~= "" and seg.subZone ~= name
    end
    for _, stop in ipairs(phase.stops or {}) do
        if Left(stop.seg) then return end
    end
    if arrival.transport then
        for _, road in ipairs(phase.roads or {}) do
            if Left(road.seg) then return end
        end
        for _, trips in ipairs({ phase.flights or {}, phase.boats or {} }) do
            for _, trip in ipairs(trips) do
                if trip.from and trip.from >= arrival.t and trip.from < through then return end
            end
        end
    end
    return arrival
end
Text.UninterruptedArrival = UninterruptedArrival

local ComposePassage

local function ReadPlannedPassage(plan, phase, now, index)
    local episode = plan.episodes[phase]
    local stories = plan.stories[phase] or {}
    local active = episode and (not episode.fallback or #stories > 1) and stories or {}
    return ComposePassage(phase, now, index, active, plan.claimed, plan.priorArrivals[phase], plan.crossing,
        plan.hidden[phase] and #plan.hidden[phase] > 0, plan.hiddenAccounts[phase], plan.options[phase], plan.background,
        plan.companyIntroduced, plan.companyScope, plan.journey, plan.deferredJoins[phase], plan.priorPlaces[phase])
end

local function RouteInDetails(paragraph, reading)
    local route = paragraph.claims[1]
    local record = route.sources[1].record
    for _, claims in pairs(reading.detailClaims) do
        for _, claim in ipairs(claims) do
            if claim.predicate == route.predicate or route.predicate == "route.stopped" and claim.predicate == "route.stayed" then
                for _, source in ipairs(claim.sources or {}) do
                    if record and source.record == record then return true end
                end
            end
        end
    end
end

local function ContinuesPlace(scope, stop, at)
    if not stop.subZone or stop.subZone == "" or ns.JourneyRecap.MainActivity(stop) then return end
    for _, item in ipairs(scope.stops or {}) do
        local prior = item.seg
        if prior.from <= at and at < prior.to and prior.to == stop.from
            and prior.mapID == stop.mapID and prior.subZone == stop.subZone then
            return UninterruptedArrival(scope, { mapID = stop.mapID, t = at, transport = true }, stop.from)
        end
    end
end

local function QuietStay(paragraph, stop, phase)
    if stop.from ~= paragraph.startAt or stop.to > phase.to or stop.to - stop.from < 8 * 60
        or (stop.seconds or 0) < 8 * 60 or ns.JourneyRecap.MainActivity(stop) then return end
    local where = StopPlace(stop)
    if not where then return end
    local exit = NamedRunExit(phase, stop)
    local line = exit and Fmt(L["I stayed a while outside %s."], Text.Written(exit.name))
        or Fmt(L["I stayed a while %s.##zone"], where)
    local place, unit = paragraph.claims[1], {}
    paragraph.text = line
    -- A factual repair can still tell the original place observation when
    -- the corrected stop no longer supports a sustained stay.
    paragraph.claims = {
        Narrative.Claim(place.predicate, place.form, place.at, line, place.sources, place.arguments, unit),
        StopClaim(stop, "route.stayed", line, durationFields, nil, unit, exit),
    }
    return line
end

-- Keep the later paragraph's anchor so a settled block can bind the
-- earlier hunt and the later receipt through the hand-in's own horizon.
local function RejoinHuntEndings(plan, phases, displaced)
    local foregroundHunts, objectiveParagraphs, previous = {}, {}, nil
    for _, phase in ipairs(phases) do
        for _, paragraph in ipairs(plan.readings[phase].lineEvidence) do
            local beat = paragraph.beat
            if #paragraph.group == 1 and not paragraph.noteAnchor
                and not (beat.manuallyChosen or beat.authored or paragraph.meaningfulCombat) and beat.objectiveCompletion then
                objectiveParagraphs[beat.objectiveCompletion] = paragraph
            end
            if not displaced[paragraph] then
                for _, member in ipairs(paragraph.group) do
                    if member.huntCompletion then foregroundHunts[member.id] = paragraph end
                end
            end
        end
    end
    for _, phase in ipairs(phases) do
        local reading = plan.readings[phase]
        for i, paragraph in ipairs(reading.lineEvidence) do
            local beat = paragraph.beat
            local hunt = beat.huntEnding
            local opening = hunt and foregroundHunts[hunt.id]
            if opening and #paragraph.group == 1 and not paragraph.opening then
                local objective = objectiveParagraphs[hunt.huntCompletion]
                if objective then displaced[objective] = true end
                local join = (previous == opening or objective and previous == objective) and opening.endAt < beat.at
                local receipt = beat.sceneHandIn
                local words = Fmt(L["Later, %s"], join and L["I turned in the quest."] or receipt.words)
                local claim = receipt.claim(words)
                claim.sources[#claim.sources + 1] = { record = hunt.huntCompletion,
                    fields = { "questID", "cycle", "t", "title", "state" } }
                local claims, group = {}, {}
                if join then
                    claim.form = "hand-in-after-recorded-hunt"
                    claim.arguments.contextFrom, claim.arguments.hunt = opening.beat.at, hunt.id
                    claim.sources[#claim.sources + 1] = { record = hunt.records[1],
                        fields = { "t", "questID", "title", "item", "displayVerified" } }
                    -- Both choices and the hunt's receipt lookups survive the join.
                    for _, member in ipairs(opening.group) do group[#group + 1] = member end
                    for _, fact in ipairs(opening.claims or {}) do claims[#claims + 1] = fact end
                    paragraph.opening, paragraph.startAt = opening.opening, opening.startAt
                    displaced[opening] = "joined-hunt"
                    words = opening.text .. " " .. words
                end
                claims[#claims + 1], group[#group + 1] = claim, beat
                paragraph.text, paragraph.claims, paragraph.group = words, claims, group
                reading.lines[i], reading.lineGroups[i] = words, group
                displaced[paragraph] = nil
            end
            if not displaced[paragraph] then previous = paragraph end
        end
    end
end

local function ApplyOutdoorOutline(plan, scope, phases, owner, checkpoint, trace)
    for _, phase in ipairs(phases) do
        if not plan.readings[phase] then
            plan.readings[phase] = ReadPlannedPassage(plan, phase, plan.now, plan.index)
        end
    end
    local displaced, quiet, resumed = Narrative.OutdoorOutline(phases, plan.readings, owner, function(arrival, through)
        return UninterruptedArrival(scope, arrival, through)
    end, function(stop, at)
        return ContinuesPlace(scope, stop, at)
    end, checkpoint)
    RejoinHuntEndings(plan, phases, displaced)
    if not (next(displaced) or next(quiet) or next(resumed)) then return end
    local fields = { "lines", "keys", "lineStories", "lineGroups", "lineEvidence", "lineNotes" }
    for _, phase in ipairs(phases) do
        local reading = plan.readings[phase]
        local kept, visible, changed = 0, {}, false
        for i, paragraph in ipairs(reading.lineEvidence) do
            if displaced[paragraph] then
                changed = true
                if trace then
                    for _, beat in ipairs(paragraph.group) do
                        trace:Composition(beat, displaced[paragraph] == "route" and "route-context" or "background-scene")
                    end
                end
                if displaced[paragraph] ~= "joined-hunt"
                    and (displaced[paragraph] ~= "route" or not RouteInDetails(paragraph, reading)) then
                    local detail = #reading.details + 1
                    reading.details[detail], reading.detailKeys[detail] = paragraph.text, "background:" .. reading.keys[i]
                    if trace then trace:Detail(phase, reading.detailKeys[detail], paragraph.group) end
                    if type(paragraph.claims) == "table" then reading.detailClaims[detail] = paragraph.claims end
                    reading.detailTimes[detail] = math.max(phase.from, math.min(phase.to - 1, paragraph.beat.at))
                    local record = #paragraph.group == 1 and paragraph.group[1].records
                    if record and #record == 1 then reading.detailOrigins[detail] = Original(record[1]) end
                end
            else
                if quiet[paragraph] then reading.lines[i] = QuietStay(paragraph, quiet[paragraph], phase) or reading.lines[i] end
                if resumed[paragraph] then reading.lines[i] = resumed[paragraph] end
                kept = kept + 1
                for _, beat in ipairs(paragraph.group) do visible[beat.id or beat] = true end
                for _, field in ipairs(fields) do reading[field][kept] = reading[field][i] end
            end
        end
        for i = kept + 1, #reading.lineEvidence do
            for _, field in ipairs(fields) do reading[field][i] = nil end
        end
        if changed then
            reading.focusedStories = {}
            local shown = {}
            for _, line in ipairs(reading.details) do shown[line] = true end
            for _, line in ipairs(reading.lines) do shown[line] = true end
            for _, episode in ipairs(plan.stories[phase]) do
                if visible[episode.id or episode] then
                    reading.focusedStories[#reading.focusedStories + 1] = episode
                else
                    for i, line in ipairs(episode.sources or {}) do
                        if line ~= "" and not shown[line] then
                            local detail = #reading.details + 1
                            reading.details[detail] = line
                            reading.detailKeys[detail] = "background-source:" .. detail
                            local record = episode.sourceRecords and episode.sourceRecords[i]
                            reading.detailTimes[detail] = record and record.t
                            local claims = episode.sourceClaims and episode.sourceClaims[i]
                            if type(claims) == "table" then reading.detailClaims[detail] = claims end
                            shown[line] = true
                        end
                    end
                end
            end
        end
    end
end

local function PlaceEvents(plan, phases)
    local split = {}
    for _, phase in ipairs(phases) do split[phase] = {} end
    for _, phase in ipairs(phases) do
        for _, story in ipairs(plan.stories[phase]) do
            if not story.events then
                split[phase][#split[phase] + 1] = story
            else
                local groups = {}
                for _, event in ipairs(story.events) do
                    for _, part in ipairs(phases) do
                        if event.at >= (part.from or -math.huge) and event.at < (part.to or math.huge) then
                            local events = ns.ListFor(groups, part)
                            events[#events + 1] = event
                            break
                        end
                    end
                end
                for part, events in pairs(groups) do
                    local view = story
                    if part ~= phase or #events ~= #story.events then
                        view = {}
                        for key, value in pairs(story) do view[key] = value end
                        view.events, view.phase, view.parentStory = events, part, story
                    end
                    split[part][#split[part] + 1] = view
                end
            end
        end
    end
    for _, phase in ipairs(phases) do
        local primary, lead = plan.episodes[phase], nil
        plan.stories[phase] = split[phase]
        for _, story in ipairs(split[phase]) do
            if primary and (story == primary or story.parentStory == primary) then lead = story; break end
            if not lead or story.interestScore > lead.interestScore then lead = story end
        end
        plan.episodes[phase] = lead
    end
end

-- A quiet beat can sit between two independent paragraphs. Check the
-- assembled stories first so a rest won't split a fight or a quest sequence.
local function Interlude(stories, options, background, owner)
    if #stories < 2 then return end
    local quiet = {}
    for _, option in ipairs(options) do
        if option.interlude and not option.chosen and Interest.Automatic(option) then quiet[#quiet + 1] = option end
    end
    if #quiet == 0 then return end
    table.sort(quiet, Narrative.Earlier)
    local accounts = {}
    for _, story in ipairs(stories) do
        if story.interlude then return end
        if not (background and background.skip[story]) then accounts[#accounts + 1] = story end
    end
    local paragraphs = Narrative.Compose(accounts, owner)
    for i = 2, #paragraphs do
        local before, after = paragraphs[i - 1], paragraphs[i]
        for _, option in ipairs(quiet) do
            if option.at >= after.startAt then break end
            if option.at > before.endAt then return option end
        end
    end
end

local QUEST_DEVELOPMENT_RANK = { progress = 1, objectivesMet = 2, readyAgain = 2, reopened = 3, unknown = 3, turnedIn = 4 }

local function FightReading(mark, opponent, title, grouped, row)
    local lost = mark.outcome == "lost"
    return function(place, segment)
        local words, english
        if place then
            words = lost and L["%1$s killed me %2$s.##zone"]
                or grouped and L["My group beat %1$s %2$s.##zone"]
                or title and L["I beat %1$s %2$s.##zone"] or L["I was on the winning side of a fight %s.##zone"]
            english = words == "%1$s killed me %2$s." or words == "My group beat %1$s %2$s." or words == "I beat %1$s %2$s."
                or words == "I was on the winning side of a fight %s."
        end
        local where = place and Narrative.Place(place, english)
        if where then
            words = title and Fmt(words, title, where) or Fmt(words, where)
        elseif title then
            words = lost and Fmt(L["%s killed me."], title) or grouped and Fmt(L["My group beat %s."], title)
                or Fmt(L["I %s."], Fmt(L["beat %s"], title))
        else
            words = L["I was on the winning side of a fight."]
        end
        local unit = {}
        local sources = { { record = mark, fields = { "outcome", "t" } } }
        if row then
            sources[2] = { record = row, fields = { "fightMarkID", lost and "context.probable" or "context.by" } }
        end
        local predicate = lost and "pvp.defeat" or "pvp.victory"
        local claims = { Narrative.Claim(predicate, "recorded-player-fight", mark.t, words, sources,
            { opponent = opponent }, unit) }
        if where then
            claims[2] = Narrative.PlaceClaim("pvp.place", "recorded-fight-place", mark, place, segment, mark.t, words, unit)
        end
        return words, claims
    end
end

local function QuietFights(scope, index, add)
    for _, mark in ipairs(scope.fights or {}) do
        local won = mark.outcome == "won"
        local id = ns.JourneyID(mark.diaryRecordID)
        local guid = id and ns.Journey.FightWho(mark, index)
        local waryLoss = mark.outcome == "lost" and Interest.RelationshipBonus(guid, "harm") > 0
        if id and (won or waryLoss) then
            local title, opponent, credited
            -- A stranger's name can be read from the buffer while it is
            -- available. Only a kept person's name can enter an edition.
            local name = guid and (not scope.forEdition or ns.Diary.IsDiary(guid)) and Who(guid)
            if name then
                local result = won and "kill" or "death"
                for _, row in ipairs(ns.Interactions.For(guid) or {}) do
                    if row.fightMarkID == mark.diaryRecordID and row.me == (scope.me or ns.ownGUID)
                        and ns.Rows.Get(row.type).fight == result and not (row.context and row.context.probable) then
                        title, opponent, credited = Text.Written(name), guid, row
                        break
                    end
                end
            end
            if won or credited then
                local grouped = credited and credited.context and credited.context.by
                local reading = FightReading(mark, opponent, title, grouped, credited)
                local words, claims = reading()
                add("quiet-fight", Text.Story({ text = words, claims = claims, at = mark.t,
                    title = title or L["A fight in the open world"], records = { mark }, person = opponent,
                    relationshipDeed = waryLoss and "harm" or not grouped and "opposition" or nil,
                    priority = 39, quietFight = true, placeReading = { record = mark, write = reading } }))
            end
        end
    end
end

local function PlaceQuietSubjects(visible, choose, owner)
    local dates, ordered = {}, {}
    for _, episode in ipairs(visible) do
        local rank = QUEST_DEVELOPMENT_RANK[episode.questDevelopment]
        if rank or episode.quietFight or episode.chosen then
            local day = ns.DayStart(episode.at)
            local date = dates[day]
            if not date then
                date = { choices = {}, chosenRank = 0 }
                dates[day], ordered[#ordered + 1] = date, date
            end
            if rank then
                if episode.chosen then date.chosenRank = math.max(rank, date.chosenRank)
                else date.choices[#date.choices + 1] = episode end
            elseif episode.quietFight and not episode.chosen then
                date.choices[#date.choices + 1] = episode
            end
            if episode.chosen and episode.routineLoot and not episode.manuallyChosen then
                date.routineLoot = true
            elseif episode.chosen and (episode.manuallyChosen or episode.authored or episode.quietFight
                or not (episode.partyJoin or episode.incidental or episode.interlude or episode.questContinuity
                    or Narrative.IsRoutineActivity(episode, owner))) then
                date.subject = true
            end
        end
    end
    for _, date in ipairs(ordered) do
        if not date.subject or date.routineLoot then
            table.sort(date.choices, function(a, b)
                local first, second = QUEST_DEVELOPMENT_RANK[a.questDevelopment] or 0, QUEST_DEVELOPMENT_RANK[b.questDevelopment] or 0
                if first ~= second then return first > second end
                if a.interestScore ~= b.interestScore then return a.interestScore > b.interestScore end
                if a.at ~= b.at then return a.at > b.at end
                return a.order < b.order
            end)
            for _, episode in ipairs(date.choices) do
                local rank = QUEST_DEVELOPMENT_RANK[episode.questDevelopment] or 0
                local progress = rank == QUEST_DEVELOPMENT_RANK.progress and #(episode.phase.stops or {}) > 0
                if date.routineLoot and rank > date.chosenRank
                    or not date.subject and not date.routineLoot and (progress or episode.quietFight) then
                    if not (#(episode.phase.attempts or {}) > 0 or LeadPassage(episode.phase.passage)) or date.routineLoot then
                        choose(episode, false, "quiet-subject")
                        if episode.chosen then break end
                    end
                end
            end
        end
    end
end

local function SelectQuestInterludes(visible, choose)
    local windows = {}
    local function Mark(step)
        if not (step and step.questID and step.cycle and type(step.t) == "number") then return end
        local attempts = ns.ListFor(windows, ns.DayStart(step.t))
        local key = step.questID .. ":" .. step.cycle
        local span = attempts[key]
        if span then
            span.from, span.to = math.min(span.from, step.t), math.max(span.to, step.t)
        else
            attempts[key] = { from = step.t, to = step.t }
        end
    end
    for _, episode in ipairs(visible) do
        if episode.chosen then
            Mark(episode.objectiveCompletion)
            local step = episode.quest and episode.quest.record
            if step and (episode.questDevelopment or step.state == "accepted" or step.state == "objectivesMet"
                or step.state == "turnedIn") then Mark(step) end
            for _, event in ipairs(episode.events or {}) do
                Mark(event.objectiveCompletion)
            end
        end
    end
    for _, episode in ipairs(visible) do
        if episode.questInterlude then
            for _, span in pairs(windows[ns.DayStart(episode.at)] or {}) do
                if span.from < episode.at and episode.at < span.to then
                    choose(episode, false, "between-quest-stages")
                    if episode.chosen then episode.interestScore = math.max(56, episode.interestScore) end
                    break
                end
            end
        end
    end
end

local function PlaceRoutineActivity(plan, phases, routine, owner, choose, trace)
    if #routine == 0 then return end
    local subjects, dates = {}, {}
    for _, phase in ipairs(phases) do
        for _, story in ipairs(plan.stories[phase]) do
            if story.manuallyChosen or story.authored
                or not (Narrative.IsRoutineActivity(story, owner) or story.incidental or story.routineLoot or story.partyJoin
                    or story.outingMilestone or story.interlude)
                    and (story.interestScore >= Interest.main or story.questDevelopment or story.quietFight) then
                local day = ns.DayStart(story.at)
                local daySubjects = ns.ListFor(subjects, phase)
                local subject = daySubjects[day]
                if not subject or story.manuallyChosen or not subject.manuallyChosen
                    and story.interestScore > subject.interestScore then daySubjects[day] = story end
                dates[day] = true
            end
        end
    end
    -- Candidates arrive in interest order. A dated passage without a stronger
    -- subject can be about ordinary work, with other facts admitted by its writer.
    for _, episode in ipairs(routine) do
        local day, phase = ns.DayStart(episode.at), episode.phase
        local daySubjects = ns.ListFor(subjects, phase)
        local subject = daySubjects[day]
        if not subject and not dates[day] and CanLead(phase, episode) then
            choose(episode, false, "quiet-routine-activity")
            if episode.chosen then daySubjects[day] = episode end
        elseif subject then
            local first, second = subject, episode
            if Narrative.Earlier(second, first) then first, second = second, first end
            if Narrative.CanJoin(first, second) then
                choose(episode, false, "continues-routine-activity")
            elseif not dates[day] then
                choose(episode, false)
            elseif trace then
                trace:Decision(episode, "stronger-subject")
            end
        elseif dates[day] then
            ns.ListFor(plan.deferredJoins, phase)[day] = true
            if trace then trace:Decision(episode, "stronger-subject") end
        end
    end
end

local function PlanQuestPickup(episode, owner)
    local pickup = episode.questPickup
    episode.followsQuestItem = pickup.record
    episode.follow = function(previous)
        if previous.questItem ~= pickup.record or episode.manuallyChosen or previous.manuallyChosen or previous.authored
            or (previous.endAt or previous.at) >= episode.at
            or #ns.JournalMemories.EncounterNotes(owner, previous.at, episode.at + 1) > 0 then return end
        for _, member in ipairs(previous.members or {}) do
            if member.manuallyChosen or member.authored then return end
        end
        local claims = previous.claims or {}
        local index = #claims
        local guest = claims[index]
        if guest and guest.predicate == "quest.same-quest" then index = index - 1 else guest = nil end
        local collected = claims[index]
        if not (collected and collected.predicate == "quest.objectives-met" and collected.at == pickup.record.t
            and collected.arguments and collected.arguments.item) then return end
        return pickup.write(previous, index, guest)
    end
end

function Text.PlanOuting(scope, journey, phases, preferences, now, index, checkpoint, trace)
    phases = phases or { scope }
    local candidates, selected, hidden, inferences = {}, {}, {}, {}
    local questDetails, lootDates = {}, {}
    local planDatedStory = scope.kind == "day" and not scope.forRepair
    local owner = scope.me or ns.ownGUID
    if preferences then
        selected, hidden, inferences = preferences.selected or {}, preferences.hidden or {}, preferences.inferences or {}
    end
    local saved = {}
    local writers = Text.Paragraphs()
    local ranks = preferences and preferences.ranks or {}
    for key, id in pairs(selected) do saved[id] = math.max(saved[id] or 0, ranks[key] or 0) end
    local function Add(kind, episode)
        if not episode.outline or type(episode.at) ~= "number" then return end
        episode.order, episode.kind = #candidates + 1, kind
        episode.id = StoryID(episode)
        episode.interestScore, episode.authored = Interest.Score(episode)
        local detail = episode.detailsOnly and not (saved[episode.id] or hidden[episode.id])
        if trace then trace:Candidate(episode, detail and "details-only") end
        if detail and not (planDatedStory and episode.questDevelopment) then return end
        local quest = episode.quest
        if quest and quest.afterProgress and not (episode.follow or episode.questPickup) then
            episode.follow = function(previous)
                local progress = previous.questProgress
                if progress and progress.id == quest.id and progress.cycle == quest.cycle then
                    local setup = quest.beforeProgress
                    if setup and (not progress.started or setup.at > progress.started) then return end
                    local focus = progress.focus
                    if focus and quest.turnedIn and (focus.paired or not quest.witnesses)
                        and not (quest.arc or episode.manuallyChosen or episode.authored
                            or ns.JournalMemories.GetEncounterNote(scope.me or ns.ownGUID, episode.id))
                        and episode.at > focus.fightEnded then
                        return focus.handIn(quest.place), focus.opening, nil, setup and setup.text, nil, setup and setup.claims
                    end
                    if setup then
                        return quest.afterProgress(progress), setup.text .. " " .. progress.afterSetup, setup.at
                    end
                    return quest.afterProgress(progress)
                end
            end
        end
        episode.title = episode.title or L["Story"]
        if detail then
            questDetails[#questDetails + 1] = episode
        else
            candidates[#candidates + 1] = episode
            if planDatedStory and episode.routineLoot and Interest.Automatic(episode)
                and not (hidden[episode.id] or saved[episode.id]) then
                lootDates[ns.DayStart(episode.at)] = true
            end
        end
    end
    for _, spec in ipairs(writers) do
        if checkpoint then checkpoint() end
        if spec.episodes then
            spec.episodes(scope, journey, function(episode)
                Add(spec.key, episode)
                if episode.extraStory then Add(spec.key, Text.Story(episode.extraStory)) end
            end)
        end
    end
    CompanionEpisodes(scope, Add)
    if planDatedStory then QuietFights(scope, index, Add) end
    -- The outing knows about both observations even when the route
    -- divides them into two passages. Tell the crossing on arrival.
    local passage = scope.passage
    if #phases > 1 and passage and passage.kind == "crossing" and not ns.StoryChapters.AddCandidates then
        local line = Text.DayPassage(scope)
        if line then
            Add("crossing", Text.Story({ text = line, priority = 70, person = passage.guid,
                at = passage.after, crossing = true }))
        end
    end
    if ns.StoryChapters.AddCandidates then ns.StoryChapters.AddCandidates(scope, journey, Add, phases) end
    for _, episode in ipairs(questDetails) do
        local add = lootDates[ns.DayStart(episode.at)]
        if not add and episode.questDevelopment == "progress" then
            for _, phase in ipairs(phases) do
                if phase.from <= episode.at and episode.at < phase.to then
                    add = #(phase.stops or {}) > 0
                    break
                end
            end
        end
        if add then
            episode.order = #candidates + 1
            candidates[#candidates + 1] = episode
        end
    end
    table.sort(candidates, function(a, b)
        if a.interestScore ~= b.interestScore then return a.interestScore > b.interestScore end
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)

    local companyScope = {
        approach = scope.partyApproach, exit = scope.partyExit, hidden = hidden,
        companions = scope.partyCompanions,
    }
    local plan = { episodes = {}, stories = {}, claimed = {}, options = {}, hidden = {},
        phaseKeys = {}, priorArrivals = {}, priorPlaces = {}, companyIntroduced = {}, companyScope = companyScope, journey = journey,
        hiddenAccounts = {}, readings = {}, deferredJoins = {}, now = now, index = index }
    local visible, available, hiddenRecords, hiddenOutcomes = {}, {}, {}, {}
    for _, phase in ipairs(phases) do
        plan.options[phase], plan.hidden[phase] = {}, {}
        plan.stories[phase] = {}
        plan.phaseKeys[phase] = phase.passageRef or ns.StoryChapters.Key(scope)
    end
    for _, episode in ipairs(candidates) do
        if checkpoint then checkpoint() end
        for _, phase in ipairs(phases) do
            local finish = phase.to or math.huge
            if episode.at >= (phase.from or -math.huge) and episode.at < finish
                and (not episode.closingScene or episode.endAt < finish) then
                episode.phase = phase
                if episode.id and not available[episode.id] then
                    local list = hidden[episode.id] and plan.hidden[phase] or plan.options[phase]
                    list[#list + 1] = episode
                    available[episode.id] = episode
                    local record = Original(episode.records and episode.records[1])
                    if hidden[episode.id] and record then
                        hiddenRecords[record] = true
                        if episode.sharedOutcome then hiddenOutcomes[episode.sharedOutcome] = true end
                    end
                    episode.inferenceState = inferences[episode.id]
                    if episode.inferenceState and episode.confirmed then episode.inference = true end
                    if episode.inference and episode.inferenceState == "dismiss" then
                        episode.text, episode.outline = episode.observed, nil
                    elseif episode.inference and episode.inferenceState == "confirm" then
                        episode.text, episode.outline = episode.confirmed, nil
                    end
                end
                if not episode.id or (available[episode.id] == episode and not hidden[episode.id]) then
                    visible[#visible + 1] = episode
                elseif trace then
                    trace:Decision(episode, available[episode.id] ~= episode and "duplicate-candidate" or "hidden-by-reader")
                end
                break
            end
        end
        if trace and not episode.phase then trace:Decision(episode, "outside-reading-passage") end
    end
    local function Rejected(episode, reason)
        if trace then trace:Decision(episode, reason) end
    end
    local function Choose(episode, manual, contextual)
        local phase = episode.phase
        if episode.chosen then return end
        if hiddenOutcomes[episode.sharedOutcome] or not manual and hidden[episode.followsStory] then
            return Rejected(episode, "related-story-hidden")
        end
        if not manual and episode.closingScene and ClosingInterrupted(episode, plan.options[phase], saved, owner) then
            return Rejected(episode, "intervening-deed")
        end
        if not manual and not contextual then
            if not CanLead(phase, episode) then
                return Rejected(episode, trace and not Interest.Automatic(episode)
                    and "ineligible-for-automatic-selection" or "cannot-lead-passage")
            end
            if plan.episodes[phase] and episode.interestScore < Interest.main then
                return Rejected(episode, "below-main-threshold")
            end
        end
        for _, rec in ipairs(episode.records or {}) do
            local original = Original(rec)
            local claimed = plan.claimed[original]
            if claimed == true or claimed and not manual then
                return Rejected(episode, "record-claimed-by-another-story")
            end
            if not manual and hiddenRecords[original] then return Rejected(episode, "record-hidden-by-reader") end
        end
        for _, rec in ipairs(episode.evidence or {}) do
            if not manual and hiddenRecords[Original(rec)] then return Rejected(episode, "support-hidden-by-reader") end
        end
        if planDatedStory and not manual and episode.arrivalHandIn then
            ArrivalHandIn(episode, visible, plan, owner, saved, hiddenRecords)
        end
        episode.text, episode.claims = Narrative.Words(episode)
        if not episode.companyInScene then episode.outline = nil end
        episode.chosen = true
        episode.manuallyChosen = manual or nil
        if episode.questPickup then PlanQuestPickup(episode, owner) end
        if trace then trace:Decision(episode, manual and "chosen-by-reader" or contextual or "ranked-selection") end
        local primary = plan.episodes[phase]
        if not primary or primary.outingMilestone and not (episode.outingMilestone or primary.manuallyChosen) then
            plan.episodes[phase] = episode
        end
        local stories = plan.stories[phase]
        stories[#stories + 1] = episode
        if episode.crossing then plan.crossing = episode end
        for _, rec in ipairs(episode.records or {}) do plan.claimed[Original(rec)] = true end
        for _, rec in ipairs(episode.includedRecords or {}) do
            local original = Original(rec)
            -- The story already tells this fact. Keep its explicit choice
            -- available to the reader as a separate passage.
            if not plan.claimed[original] then plan.claimed[original] = episode end
        end
    end
    local manual = {}
    for _, episode in ipairs(visible) do
        if episode.id and saved[episode.id] then manual[#manual + 1] = episode end
    end
    table.sort(manual, function(a, b)
        if saved[a.id] ~= saved[b.id] then return saved[a.id] > saved[b.id] end
        return a.order < b.order
    end)
    for _, episode in ipairs(manual) do Choose(episode, true) end
    local routine = {}
    for _, episode in ipairs(visible) do
        if planDatedStory and Narrative.IsRoutineActivity(episode, owner) then
            routine[#routine + 1] = episode
        elseif not episode.quietFight then
            Choose(episode, false)
        end
    end
    local InTime = Narrative.Earlier
    table.sort(visible, InTime)
    -- Give a recovered date one observed place if its own route is missing.
    -- Keep it at the time it was seen, including when it follows the deed.
    local archivePlaces = {}
    for _, episode in ipairs(visible) do
        if episode.archivePlace and episode.chosen then
            archivePlaces[ns.DayStart(episode.at)] = true
        end
    end
    for _, episode in ipairs(visible) do
        if episode.archivePlace then
            local day = ns.DayStart(episode.at)
            if not archivePlaces[day] then
                Choose(episode, false, "corroborated-archive-arrival")
                if episode.chosen then archivePlaces[day] = true end
            end
        end
    end
    -- Deeds introduce their actors. The separate roster receipt remains in
    -- Details unless the reader chose that join or attached a note to it.
    for _, episode in ipairs(visible) do
        if episode.partyJoin and ns.JournalMemories.GetEncounterNote(scope.me or ns.ownGUID, episode.id) then
            Choose(episode, false, "attached-note")
        end
    end
    for _, episode in ipairs(visible) do
        if episode.supporting and not episode.chosen then
            local before, after
            for _, chosen in ipairs(plan.stories[episode.phase]) do
                if InTime(chosen, episode) then
                    if not before or InTime(before, chosen) then before = chosen end
                elseif not after or InTime(chosen, after) then
                    after = chosen
                end
            end
            if (before and Narrative.CanJoin(before, episode)) or (after and Narrative.CanJoin(episode, after)) then
                Choose(episode, false, "joins-neighbouring-story")
            end
        end
    end
    for _, phase in ipairs(phases) do
        if #plan.hidden[phase] > 0 and not plan.episodes[phase] then
            for _, option in ipairs(plan.options[phase]) do
                if Interest.Automatic(option) and option.interestScore >= Interest.main
                    and not (planDatedStory and Narrative.IsRoutineActivity(option, owner)) then
                    Choose(option, false, "fallback-after-hidden-story")
                end
                if plan.episodes[phase] then break end
            end
        end
    end
    if scope.kind == "day" then
        for _, phase in ipairs(phases) do
            local key = plan.phaseKeys[phase]
            local passage = phase.passage
            local lead = not plan.episodes[phase] and passage and passage.kind == "quest" and Original(passage.record)
            if lead then
                for _, option in ipairs(plan.options[phase]) do
                    if option.researchPassage and option.quest.record == lead then
                        Choose(option, false, "recorded-quest-passage")
                        break
                    end
                end
            end
            if not (plan.episodes[phase] or LeadPassage(phase.passage) or #plan.hidden[phase] > 0
                or #(phase.attempts or {}) > 0 or #(phase.fights or {}) > 0
                or key and hidden["account:" .. key]) and QuestingStop(phase) then
                for _, option in ipairs(plan.options[phase]) do
                    local quest = option.routineTurnIn and option.quest
                    if quest and quest.place and not (quest.record.custom or quest.record.customOf or quest.record.inserted) then
                        Choose(option, false, "questing-stop-hand-in")
                    end
                    if plan.episodes[phase] then break end
                end
            end
        end
        for _, episode in ipairs(visible) do
            if episode.outingMilestone then Choose(episode, false, "outing-milestone") end
        end
        if planDatedStory then PlaceQuietSubjects(visible, Choose, owner) end
        SelectQuestInterludes(visible, Choose)
    end
    if planDatedStory and journey then PlanHuntEndings(scope, journey, visible, Choose, owner, saved, hiddenRecords) end
    PlaceRoutineActivity(plan, phases, routine, owner, Choose, trace)
    PlaceEvents(plan, phases)
    local levelLog = scope.kind == "level" or scope.kind == "week"
    if levelLog then
        local activity = {}
        for _, phase in ipairs(phases) do
            local beats = {}
            for i, episode in ipairs(plan.stories[phase]) do beats[i] = episode end
            activity[phase] = beats
        end
        -- Ordinary hand-ins can support a summary even when none would
        -- be chosen as a story on its own.
        for _, episode in ipairs(visible) do
            if episode.routineTurnIn and not (episode.chosen or episode.researchPassage) then
                local record = Original(episode.records[1])
                if not (plan.claimed[record] or hiddenRecords[record]) then
                    local events = activity[episode.phase]
                    events[#events + 1] = episode
                end
            end
        end
        plan.background = Narrative.OutingBackground(phases, activity, scope.me, true)
        for _, episode in ipairs(visible) do
            if plan.background and plan.background.skip[episode] then Choose(episode, false, "background-summary") end
        end
    elseif scope.kind == "day" then
        plan.background = Narrative.OutingBackground(phases, plan.stories, scope.me)
    end
    for _, spec in ipairs(writers) do
        if spec.refinePlan then spec.refinePlan(scope, journey, phases, plan, hidden) end
    end
    if scope.kind == "day" then
        for _, phase in ipairs(phases) do
            local rest = Interlude(plan.stories[phase], plan.options[phase], plan.background, scope.me)
            if rest then
                Choose(rest, false, "rest-interlude")
                if rest.chosen then break end
            end
        end
        -- Company without a deed of its own can carry a quiet outing.
        -- Across a busier outing it belongs in Details, including when its
        -- first recorded presence was in an earlier, quieter passage.
        for _, stories in pairs(plan.stories) do
            for _, story in ipairs(stories) do
                if not (story.fallback or plan.background and plan.background.skip[story]) then
                    companyScope.hasStory = true
                    break
                end
            end
            if companyScope.hasStory then break end
        end
    end
    local arrival, placeShown
    for _, phase in ipairs(phases) do
        if checkpoint then checkpoint() end
        local stories = plan.stories[phase]
        table.sort(stories, InTime)
        plan.priorArrivals[phase] = arrival
        plan.priorPlaces[phase] = placeShown
        local key = plan.phaseKeys[phase]
        local id = key and ("account:" .. key)
        plan.hiddenAccounts[phase] = id and hidden[id]
        local reading
        if now then
            local primary = plan.episodes[phase]
            if id and (hidden[id] or ((not primary or primary.outingMilestone) and #plan.hidden[phase] == 0)) then
                reading = ComposePassage(phase, now, index, {}, plan.claimed, arrival, plan.crossing,
                    false, false, plan.options[phase], nil, plan.companyIntroduced, plan.companyScope, journey,
                    plan.deferredJoins[phase], placeShown)
                if #reading.lines > 0 then
                    local same
                    if not hidden[id] and reading.origin then
                        for _, option in ipairs(plan.options[phase]) do
                            if Interest.Automatic(option) then
                                for _, rec in ipairs(option.records or {}) do
                                    if Original(rec) == reading.origin then same = option; break end
                                end
                                if same then break end
                            end
                        end
                    end
                    if same then
                        Choose(same, false, "fallback-account-source")
                        -- A newly claimed source can have been shown as
                        -- context in an earlier passage.
                        if same.chosen then plan.readings = {} end
                    end
                    primary = plan.episodes[phase]
                    if not primary or primary.outingMilestone or hidden[id] then
                        local fallback = { id = id, title = L["The outing"],
                            text = table.concat(reading.lines, " "), fallback = true }
                        local options = hidden[id] and plan.hidden[phase] or plan.options[phase]
                        options[#options + 1] = fallback
                        if not hidden[id] then
                            plan.episodes[phase] = fallback
                            table.insert(stories, 1, fallback)
                        end
                    end
                end
            end
        end
        if now then
            local episode = plan.episodes[phase]
            local active = episode and (not episode.fallback or #stories > 1) and stories or {}
            if not reading or #active > 0 or #plan.hidden[phase] > 0 or plan.hiddenAccounts[phase] then
                reading = ComposePassage(phase, now, index, active, plan.claimed, arrival, plan.crossing,
                    #plan.hidden[phase] > 0, plan.hiddenAccounts[phase], plan.options[phase], plan.background,
                    plan.companyIntroduced, plan.companyScope, journey, plan.deferredJoins[phase], placeShown)
            end
            plan.readings[phase] = reading
            for _, guid in ipairs(reading.companyPeople or {}) do
                if not plan.companyIntroduced[guid] then plan.companyIntroduced[guid] = phase.from end
            end
            arrival = UninterruptedArrival(phase, reading.arrival or arrival and arrival.transport and arrival)
            placeShown = UninterruptedArrival(phase, reading.placeShown)
        else
            local last = stories[#stories]
            arrival = last and UninterruptedArrival(phase, last.arrival)
        end
    end
    if now and scope.kind == "day" and not scope.forRepair then
        ApplyOutdoorOutline(plan, scope, phases, scope.me or ns.ownGUID, checkpoint, trace)
    end
    return plan
end

local function Unclaimed(e, claimed)
    if not next(claimed) then return e end
    local rest = {}
    for key, value in pairs(e) do
        if not claimed[Original(value)] then
            rest[key] = value
            if type(value) == "table" then
                local copy
                for i, rec in ipairs(value) do
                    if claimed[Original(rec)] then
                        if not copy then
                            copy = {}
                            for k = 1, i - 1 do copy[k] = value[k] end
                        end
                    elseif copy then
                        copy[#copy + 1] = rec
                    end
                end
                if copy then rest[key] = copy end
            end
        end
    end
    return rest
end

local function CompanyLine(e, crossing)
    for _, person in ipairs(e.people or {}) do
        local name = (not crossing or crossing.person ~= person.guid) and Who(person.guid)
        if name then
            if person.grouped and not person.company then
                local words = person.continuing and L["I was still grouped with %s."]
                    or L["I grouped with %s along the way."]
                return Fmt(words, name), person.sources, { person.guid }
            end
            local words = person.continuing and L["I was still with %s."] or L["I was with %s."]
            return Fmt(words, name), person.sources, { person.guid }
        end
    end
end

local function EarlierCompany(earlier, guid, phase)
    local first = earlier and earlier[guid]
    return first and first < phase.from
end

local function ObservedJoin(row)
    return row and row.context and row.context.observed == true
end

local function RegularCompany(e, scope, earlier, inScene, add)
    local names, people, sources, at = {}, {}, {}, nil
    for _, person in ipairs(e.partyCompany or {}) do
        local evidence = scope.companions[person.guid]
        local name = evidence and not (inScene[person.guid] or EarlierCompany(earlier, person.guid, e)) and Who(person.guid)
        if name then
            names[#names + 1], people[#people + 1] = Text.Written(name), person.guid
            for _, source in ipairs(evidence.sources) do sources[#sources + 1] = source end
            at = math.min(at or person.partyNearAt, person.partyNearAt)
        end
    end
    if #people > 0 then
        local context = add(Fmt(L["I was with %s."], List(names)), "company", at, nil, sources, people)
        context.regularCompany = true
    end
    return people
end

local function BoundaryCompany(phase, scope, stories, named, inScene, add)
    if not scope then return end
    local function Mention(guid)
        local name = Who(guid)
        if not name then return end
        named[guid], inScene[guid] = true, true
        return Text.Written(name)
    end
    local approach = scope.approach
    if approach then
        local chosen = {}
        for _, story in ipairs(stories) do
            if story.partyJoin then chosen[story.records[1]] = true end
        end
        local at, names, people, sources
        local function Tell()
            if not names or #names == 0 then return end
            local form = at == approach.joins[1].row.time and L["I grouped with %s."] or L["%s joined the group."]
            add(Fmt(form, List(names)), "company", at, nil, sources, people)
        end
        for _, join in ipairs(approach.joins) do
            local time = join.row.time
            if time >= phase.to then break end
            local name = Mention(join.guid)
            if name and time >= phase.from and not chosen[join.row] and not scope.hidden[PartyJoinID(time, join.guid)] then
                if time ~= at then
                    Tell()
                    at, names, people, sources = time, {}, {}, { approach.visit }
                end
                names[#names + 1], people[#people + 1] = name, join.guid
                sources[#sources + 1] = join.row
            end
        end
        Tell()
    end
    local exit = scope.exit
    if exit and phase.from <= exit.at and exit.at < phase.to then
        local leaves, stays = {}, {}
        for _, guid in ipairs(exit.leaves) do leaves[#leaves + 1] = Mention(guid) end
        for _, guid in ipairs(exit.stays) do stays[#stays + 1] = Mention(guid) end
        if #leaves == #exit.leaves and #stays == #exit.stays then
            local people = {}
            for _, group in ipairs({ exit.leaves, exit.stays }) do
                for _, guid in ipairs(group) do people[#people + 1] = guid end
            end
            local line = Fmt(L["%1$s left the group. I was still grouped with %2$s."], List(leaves), List(stays))
            local sources = { exit.visit }
            for _, row in ipairs(exit.rows) do sources[#sources + 1] = row end
            add(line, "company", exit.at, nil, sources, people)
        end
    end
end

local function OutingCompany(e, crossing, named, tellJoins, earlier, companions, deferredJoins)
    local party, company, nearby, sources, people = {}, {}, {}, {}, {}
    named = named or {}
    if crossing and crossing.person then named[crossing.person] = true end
    for _, join in ipairs(e.partyJoins or {}) do
        local name = tellJoins and not named[join.guid] and not (deferredJoins and deferredJoins[ns.DayStart(join.t)])
            and (not EarlierCompany(earlier, join.guid, e) or ObservedJoin(join.row)) and Who(join.guid)
        if name then
            party[#party + 1], named[join.guid] = Text.Written(name), true
            people[#people + 1] = join.guid
            if join.row then sources[#sources + 1] = join.row end
            for _, observer in ipairs(e.people or {}) do
                if observer.guid == join.guid then
                    for _, source in ipairs(observer.sources or {}) do sources[#sources + 1] = source end
                    break
                end
            end
        end
    end
    for _, person in ipairs(e.company or {}) do
        local name = not named[person.guid] and not (companions and person.partyNearAt) and Who(person.guid)
        if name then
            local seen = (person.seconds or 0) > 0 and company or nearby
            seen[#seen + 1] = Text.Written(name)
            people[#people + 1] = person.guid
            for _, source in ipairs(person.sources or {}) do sources[#sources + 1] = source end
        end
    end
    local joined, together, seen = List(party, PEOPLE), List(company, PEOPLE), List(nearby, PEOPLE)
    local words = Join(joined and Fmt(L["I grouped with %s."], joined),
        together and Fmt(L["I spent some time with %s."], together))
    return Join(words, seen and Fmt(L["I was with %s."], seen)), sources, people
end

local function IsArrival(arrival, mapID, name, at)
    if not arrival or not mapID then return false end
    if arrival.t and (not at or at < arrival.t or not arrival.transport and at - arrival.t > 5 * 60) then return false end
    name = name and name ~= "" and name or MapName(mapID)
    if arrival.kind == "place" then
        -- Chronicle supplies a zone and subzone name in place of a map ID.
        return arrival.subZone == name and arrival.zone == MapName(ns.ZoneOf(mapID) or mapID)
    end
    return arrival.mapID == mapID and arrival.name and arrival.name == name
end

local function PlaceAlreadyTold(e, arrival, told, mapID, name, at)
    if IsArrival(arrival, mapID, name, at)
        and (not arrival.transport or UninterruptedArrival(e, arrival, at)) then return true end
    -- A later leg can supply the active arrival. The earlier flight still
    -- tells the generic place observation taken at its own landing time.
    for record, landing in pairs(told) do
        if record.kind == "flight" and type(landing) == "table" and landing.t == at
            and IsArrival(landing, mapID, name, at) then return true end
    end
end

local function ObservedPlace(e, record, at)
    if not record.mapID then return end
    local zone = MapName(record.mapID)
    if record.subZone and record.subZone ~= "" and record.subZone ~= zone then return record end
    local supporting
    for _, stop in ipairs(e.stops or {}) do
        local seg = stop.seg
        if seg.mapID == record.mapID and seg.subZone and seg.subZone ~= "" and seg.subZone ~= zone
            and seg.from <= at and at < seg.to then
            if supporting and seg.subZone ~= supporting.subZone then return record end
            supporting = supporting or seg
        end
    end
    return supporting or record, supporting
end

local function ScenePlaceAlreadyTold(e, place, at, previous, roadClaim)
    local zone = ns.ZoneOf(place.mapID) or place.mapID
    local zoneName = MapName(zone)
    local landmark = place.subZone and place.subZone ~= "" and place.subZone ~= zoneName and place.subZone
    if not landmark and roadClaim and roadClaim.arguments.map == zone then return true end
    if not (previous and previous.t and previous.t <= at and ns.DayStart(previous.t) == ns.DayStart(at)) then return end
    local sameZone = previous.mapID and (ns.ZoneOf(previous.mapID) or previous.mapID) == zone
        or previous.zone and previous.zone == zoneName
    return sameZone and (not landmark or (previous.subZone or previous.name) == landmark)
        and UninterruptedArrival(e, previous, at)
end

-- Only add context to the feature's own sentence. An existing compound
-- paragraph may already give the deed a place as part of its story.
local function PlaceStory(e, paragraph, previous, roadClaim)
    local last = paragraph.group[#paragraph.group]
    local reading = last.placeReading
    if not reading then return end
    local opening = paragraph.opening
    local prefix = opening and opening.text .. " " or ""
    if paragraph.text ~= prefix .. last.text then return end
    local place, segment = ObservedPlace(e, reading.record, last.at)
    if not place or ScenePlaceAlreadyTold(e, place, last.at, opening and opening.arrival or previous, roadClaim) then return end
    local words, claims = reading.write(place, segment)
    if not words then return end
    for i = #(opening and opening.claims or {}), 1, -1 do table.insert(claims, 1, opening.claims[i]) end
    paragraph.text, paragraph.claims = prefix .. words, claims
    return { mapID = place.mapID, name = place.subZone ~= "" and place.subZone or MapName(place.mapID), t = last.at }
end

-- A passage boundary inside a recorded visit does not create another stop.
-- The opening passage can still locate an outing that began mid-visit.
local function EarlierStop(e, record)
    return record and record.kind == "stop" and e.outingFrom and e.outingFrom < e.from and record.from < e.from
end

local function StopFallback(e, arrival, told, previous)
    for _, stop in ipairs(e.stops or {}) do
        local seg = stop.seg
        if EarlierStop(e, seg) then
            previous = seg
        -- A second sample in the same place can be a reload or a gap in
        -- recording. A different landmark can still start its own account.
        elseif not (previous and previous.mapID and previous.mapID == seg.mapID and previous.subZone == seg.subZone) then
            local at = math.max(seg.from, e.from or seg.from)
            if PlaceAlreadyTold(e, arrival, told, seg.mapID, seg.subZone, at) then return end
            local where = PassagePlace(seg.mapID, seg.subZone, "at")
            if where then return Fmt(L["I stopped %s.##zone"], where), at, seg, "route.stopped" end
        end
    end
end

local function PlaceLine(e, now, index, arrival, told)
    local seg, where = QuestingStop(e)
    if seg then return Fmt(L["I worked on some quests %s.##zone"], where), seg.from, seg, "route.questing" end
    local passage = e.passage
    if passage and (passage.kind == "stop" or passage.kind == "place") then
        local mapID, name = passage.stopMap, passage.stopName
        if passage.kind == "place" then mapID, name = passage.mapID, passage.name end
        local source
        if passage.kind == "stop" then
            for _, stop in ipairs(e.stops or {}) do
                local segment = stop.seg
                if segment.mapID == mapID and segment.subZone == name and math.max(segment.from, e.from) == passage.t then
                    source = segment
                    break
                end
            end
        else
            for _, place in ipairs(e.places or {}) do
                if place.first == passage.t and place.mapID == mapID and place.name == name then
                    source = place.record
                    break
                end
            end
        end
        if EarlierStop(e, source) then return StopFallback(e, arrival, told, source) end
        if PlaceAlreadyTold(e, arrival, told, mapID, name, passage.t) then return end
        return Text.DayPassage(e, now, index), passage.t, source, passage.kind == "stop" and "route.stopped" or nil
    end
    return StopFallback(e, arrival, told)
end

local function FallbackDetail(keys, e)
    for i, key in ipairs(keys) do
        if key:match("^visit:") then return i end
    end
    local allowed = {}
    for _, spec in ipairs(Text.Paragraphs()) do allowed[spec.key] = spec.outing ~= false and not spec.onlyInDetails end
    for i, key in ipairs(keys) do
        if allowed[key] and key ~= "time" and key ~= "people" and key ~= "quiet"
            and (key ~= "travel" or e.travelPriority) then return i end
    end
end

local function Transport(e, add, told, hasStory)
    local trips = Trips(e)
    -- On a long stretch the last crossings orient the reader. The day's
    -- full travel is still listed with the other details.
    local arrival
    for i = math.max(1, #trips - 2), #trips do
        local trip = trips[i]
        if trip.arrival or not hasStory then
            local record = trip.record
            local claim = Text.TransportClaim(record, trip.at, trip.text)
            local beat = add(trip.text, "time", trip.at, trip.arrival, { record }, nil, { claim })
            if e.kind == "day" then beat.transport = trip end
            told[trip.record] = trip.arrival or true
        end
        arrival = trip.arrival
    end
    return arrival
end

local function LevelAtStop(stories, stop)
    for _, story in ipairs(stories) do
        local level = story.levelMilestone
        local pin = level and level.pin
        if pin and stop.mapID == pin.mapID and stop.subZone == pin.subZone
            and stop.from <= pin.at and pin.at <= stop.to then return true end
    end
end

ComposePassage = function(e, now, index, stories, claimed, priorArrival, crossing, removed, hiddenAccount, options,
    background, earlierCompany, companyScope, journey, deferredJoins, priorPlace)
    local companions = companyScope and companyScope.companions
    local hasStory = false
    for _, beat in ipairs(stories) do
        if not (beat.outingMilestone or beat.fallback) then hasStory = true; break end
    end
    local rest = Unclaimed(e, claimed)
    local passage, lead, origin = e.passage
    if not removed and not hasStory and LeadPassage(passage) and not claimed[Original(passage.record)] then
        lead = Text.DayPassage(e, now, index)
        origin = lead and Original(passage.record)
        if origin then rest = Unclaimed(rest, { [origin] = true }) end
    end
    local detailKeys, detailOrigins, detailClaims = {}, {}, {}
    local details = Text.Lines(rest, now, index, true, detailKeys, detailOrigins, detailClaims, true, e)
    local beats, condensed, fallback = {}, {}, nil
    local travel = paragraphKinds:Get("travel")
    local function Context(line, key, at, arrival, records, people, claims, outline)
        if not (line or outline) then return end
        local beat = { text = line, key = key, at = at or e.from or 0, order = -1000 + #beats,
            arrival = arrival, records = records, people = people, claims = claims, outline = outline }
        beats[#beats + 1] = beat
        return beat
    end

    local told, toldReunions, transportArrival, mainStop, companyPeople = {}, {}, nil, nil, {}
    local companyInScene, sceneContext = {}, {}
    for _, beat in ipairs(stories) do
        if not beat.fallback then
            if background and background.skip[beat] then
                condensed[#condensed + 1] = beat
            else
                beats[#beats + 1] = beat
                if beat.companyInScene then
                    local introduced = {}
                    for _, guid in ipairs(beat.companyInScene) do
                        introduced[guid] = companyInScene[guid] or EarlierCompany(earlierCompany, guid, e)
                        companyInScene[guid] = true
                        companyPeople[#companyPeople + 1] = guid
                    end
                    sceneContext[beat] = introduced
                end
            end
        end
    end
    if not removed or hasStory then
        for _, summary in ipairs(background and background.summaries[e] or {}) do
            Context(summary.text, "routine-turn-ins", summary.at, nil, summary.records)
        end
        if lead then
            local claims
            if passage.kind == "quest" and origin and origin.state == "turnedIn" then
                claims = { Narrative.Claim("quest.turned-in", "recorded-hand-in", passage.t, lead, {
                    { record = origin, fields = { "questID", "cycle", "state", "title", "t" } },
                }, { quest = origin.questID, cycle = origin.cycle }) }
            end
            Context(lead, "story", passage.t, nil, { origin }, nil, claims)
        elseif not hasStory then
            fallback = FallbackDetail(detailKeys, rest)
            if fallback then
                local record = detailOrigins[fallback]
                origin = Original(record)
                local key = detailKeys[fallback]
                local arrival = record and key == "travel" and record.arrival
                if arrival then arrival = { mapID = arrival.mapID, name = arrival.name, t = record.t } end
                Context(details[fallback], key, record and (record.t or record.startedAt), arrival, { origin })
            end
        end
        local key = fallback and detailKeys[fallback]
        local visit = key and key:match("^visit:")
        local named = Narrative.Mentioned(stories)
        local recall = e.reunionRecall
        local companion = recall and Who(recall.guid)
        if companion then
            local beat = Context(nil, "reunion", recall.at, nil, { recall.session }, { recall.guid }, nil,
                Narrative.ReunionOutline(recall, companion))
            beat.priority, beat.questInterlude = recall.deed and 62 or 56, true
            named[recall.guid], companyInScene[recall.guid] = true, true
            companyPeople[#companyPeople + 1] = recall.guid
        end
        local function TellReunion(line, reunion)
            local beat = Context(line, "reunion", reunion.time, nil, reunion.sources, { reunion.guid })
            beat.priority, beat.questInterlude = 56, true
            companyInScene[reunion.guid] = true
            companyPeople[#companyPeople + 1] = reunion.guid
            toldReunions[reunion.guid] = true
        end
        local tellReunion = e.kind == "day" and not (lead or visit) and TellReunion or nil
        local reunionNames = tellReunion and {} or named
        local recalled = e.reunionRecall and e.reunionRecall.guid
        if tellReunion and recalled and named[recalled] then
            reunionNames[recalled], toldReunions[recalled] = true, true
        end
        local reunions, reunited, reunionSources = Reunions(e, reunionNames, tellReunion)
        for guid in pairs(reunited or {}) do named[guid] = true end
        local company, sources, people
        if e.kind == "day" then
            BoundaryCompany(e, companyScope, stories, named, companyInScene, Context)
            if companions and not (companyScope.hasStory or lead or fallback) then
                for _, guid in ipairs(RegularCompany(e, companyScope, earlierCompany, companyInScene, Context) or {}) do
                    companyPeople[#companyPeople + 1] = guid
                end
            end
            company, sources, people = OutingCompany(e, crossing, named, not (hasStory or companions), earlierCompany,
                companions, deferredJoins)
        elseif not (lead or visit) then
            if reunions then
                company, sources, people = reunions, reunionSources, {}
                for guid in pairs(reunited) do people[#people + 1] = guid end
            else
                company, sources, people = CompanyLine(e, crossing)
            end
        end
        if not hiddenAccount then transportArrival = Transport(rest, Context, told, e.kind == "day" and hasStory) end
        if not (lead or visit) and (not hasStory or e.kind ~= "day") then
            local arrival = hasStory and stories[#stories].arrival
                or key == "travel" and rest.travels and rest.travels[1] and rest.travels[1].arrival
                or transportArrival or priorArrival
            local line, at, source, predicate = PlaceLine(e, now, index, arrival, told)
            local claims
            if line and source and predicate then
                local fields = { "kind", "from", "mapID", "subZone" }
                if predicate == "route.stopped" then
                    mainStop = source
                    if e.kind == "day" and source.from >= e.from and source.to <= e.to then
                        local activity = ns.JourneyRecap.MainActivity(source)
                        local where = PassagePlace(source.mapID, source.subZone, "at")
                        if where and activity == "resting" then
                            line, predicate = Fmt(L["I rested %s.##zone"], where), "route.rested"
                        elseif where and activity == "fighting" then
                            if source.act.combat < 120 and LevelAtStop(stories, source) then
                                line, mainStop = nil, nil
                            else
                                local words = source.act.combat < 120 and L["I fought briefly %s.##zone"] or L["I fought %s.##zone"]
                                line, predicate = Fmt(words, where), "route.fought"
                            end
                        end
                        if predicate ~= "route.stopped" then
                            fields[#fields + 1] = "to"
                            fields[#fields + 1] = "act"
                        end
                    end
                end
                if predicate == "route.questing" then fields[#fields + 1] = "act" end
                if line then
                    claims = { Narrative.Claim(predicate, "recorded-route-place", at or e.from, line,
                        { { record = source, fields = fields } }, { map = source.mapID, subzone = source.subZone }) }
                end
            end
            if predicate == "route.stopped" and e.kind == "day" and #beats == 0 and not (company or hasStory or hiddenAccount)
                and #(rest.restedLogins or {}) == 0 and e.stops and e.stops[1] and e.stops[1].seg == source
                and travel and travel.fromStartingStop then
                local words, road, claim = travel.fromStartingStop(rest, source)
                if words then
                    Context(words, "travel", road.t, nil, { road }, nil, { claim })
                    line = nil
                end
            end
            local place = Context(line, "place", at or e.to or e.from, nil, { source }, nil, claims)
            if place and source then
                place.placeShown = { mapID = source.mapID, name = source.subZone or MapName(source.mapID), t = place.at }
            end
        end
        local join = #(e.partyJoins or {}) == 1 and #(e.company or {}) == 0 and e.partyJoins[1]
        local companyAt = not reunions and join and join.t or (not hasStory and e.from or e.to)
        Context(company, "company", companyAt, nil, sources, people)
        if company then
            for _, guid in ipairs(people) do companyPeople[#companyPeople + 1] = guid end
        end
    elseif not hiddenAccount then
        -- Hiding an incident does not remove a route recorded independently.
        Transport(rest, Context, told)
    end

    local loginDetails = {}
    if not hiddenAccount then
        local landing = transportArrival or priorArrival
        for _, login in ipairs(rest.restedLogins or {}) do
            local line, claims, place = RestedLogin(login, e, journey)
            if landing and landing.transport and login.t >= landing.t and UninterruptedArrival(rest, landing, login.t)
                and (not login.mapID or login.mapID == landing.mapID)
                and (not login.zone or login.zone == "" or login.zone == landing.name)
                and (not login.subZone or login.subZone == "" or login.subZone == landing.name) then
                loginDetails[#loginDetails + 1] = { text = line, claims = claims, at = login.t }
            else
                local beat = Context(line, "rested-login", login.t, nil, { login }, nil, claims)
                beat.placeShown = place
            end
        end
    end

    local lines, keys, lineStories, lineGroups, lineEvidence, lineNotes = {}, {}, {}, {}, {}, {}
    local seenKeys, arrival = {}, nil
    local roads, openedRoads = e.kind == "day" and rest.roadArrivals or {}, {}
    local function RoadOpening(beat, previousAt)
        if beat.key or beat.separateFromArrival then return end
        for i = #roads, 1, -1 do
            local road = roads[i]
            if not openedRoads[road] and road.t >= previousAt then
                local line, claim = travel.activityOpening(road, rest, beat)
                if line then return line, claim, road end
            end
        end
    end
    local roadOpening = travel and travel.activityOpening and #roads > 0 and RoadOpening or nil
    local readingOwner = (e.kind == "day" or e.kind == "level" or e.kind == "week") and e.me
    local paragraphs, routineDetails, routineClaims, routineMetadata = Narrative.Compose(beats, readingOwner, sceneContext,
        e.kind == "day" and journey or nil, roadOpening)
    if journey and e.kind == "day" then
        for _, writer in ipairs(Text.Paragraphs()) do
            if writer.refinePassage then writer.refinePassage(e, journey, paragraphs) end
        end
    end
    local previousAt, previousPlace = -math.huge, priorPlace or priorArrival
    for _, paragraph in ipairs(paragraphs) do
        local roadLine, roadClaim, road
        if roadOpening and not (paragraph.opening or paragraph.noteAnchor) then
            roadLine, roadClaim, road = roadOpening(paragraph.group[1], previousAt)
        end
        local last = paragraph.group[#paragraph.group]
        local opening = paragraph.opening
        local scenePlace = PlaceStory(e, paragraph, previousPlace, roadClaim)
        if roadLine then
            openedRoads[road] = true
            paragraph.roadOpening = true
            paragraph.text = roadLine .. " " .. paragraph.text
            paragraph.claims = paragraph.claims or {}
            table.insert(paragraph.claims, 1, roadClaim)
            local mapID = roadClaim.arguments.map
            previousPlace = { mapID = mapID, name = MapName(mapID), t = roadClaim.at }
        end
        previousAt = math.max(previousAt, paragraph.endAt or last.endAt or last.at)
        local beat, i = paragraph.beat, #lines + 1
        lines[i] = paragraph.text
        lineEvidence[i] = paragraph
        lineNotes[i] = paragraph.noteAnchor
        if opening then arrival, previousPlace = opening.arrival, opening.arrival end
        for _, member in ipairs(paragraph.group) do
            if member.arrival then arrival = member.arrival end
            previousPlace = member.placeShown or member.arrival or previousPlace
        end
        previousPlace = scenePlace or previousPlace
        if beat.key then
            local used = seenKeys[beat.key]
            keys[i] = used and beat.key .. ":" .. i or beat.key
            seenKeys[beat.key] = true
        else
            local key = paragraph.noteAnchor and ("event:" .. paragraph.noteAnchor.ref)
                or (#stories == 1 and "story" or "story:" .. (beat.id or beat.order))
            keys[i] = seenKeys[key] and key .. ":" .. i or key
            seenKeys[key] = true
            lineStories[i], lineGroups[i] = beat, paragraph.group
        end
    end

    local extra, extraKeys, extraClaims, extraOrigins, extraTimes = {}, {}, {}, {}, {}
    local function AddDetail(line, key, claims, origin, time)
        if not line then return end
        local at = #extra + 1
        extra[at], extraKeys[at], extraOrigins[at] = line, key, origin
        if type(claims) == "table" then extraClaims[at] = claims end
        extraTimes[at] = time
    end
    local timedFights = e.kind == "day" and #(rest.fights or {}) > 0
    local detailedStops = {}
    for i, line in ipairs(details) do
        if i ~= fallback then
            local key, claims = detailKeys[i], detailClaims[i]
            if key == "time" and timedFights then
                -- A route roundup can span an independent fight. Keep each
                -- stop or trip together while giving it its own place in time.
                local routeIndex = 0
                RouteLines(rest, told, mainStop, function(words, evidence, segment)
                    routeIndex = routeIndex + 1
                    AddDetail(words, "time:" .. routeIndex, evidence)
                    if segment then detailedStops[#detailedStops + 1] = segment end
                end)
            else
                if key == "time" and (mainStop or next(told)) then line, claims = RouteLines(rest, told, mainStop) end
                if key == "people" and (timedFights or next(toldReunions)) then
                    line = PeopleDetails(rest, index, toldReunions, timedFights)
                end
                AddDetail(line, key, claims, detailOrigins[i])
            end
        end
    end
    if timedFights then
        for i, mark in ipairs(rest.fights) do
            local place, supporting = ObservedPlace(e, mark, mark.t)
            local covered
            if place then
                for _, segment in ipairs(detailedStops) do
                    if segment.from <= mark.t and mark.t < segment.to
                        and segment.mapID == place.mapID and (segment.subZone or "") == (place.subZone or "") then
                        covered = true
                        break
                    end
                end
            end
            local fight = Text.Fight(mark, index)
            local template = L["I %1$s %2$s.##fight-place"]
            local where = not covered and Narrative.Place(place, template == "I %1$s %2$s.")
            local words = where and Fmt(template, fight, where) or Fmt(L["I %s."], fight)
            local unit = {}
            local predicate = mark.outcome == "won" and "pvp.victory" or "pvp.defeat"
            local claims = { Narrative.Claim(predicate, "recorded-player-fight", mark.t, words,
                { { record = mark, fields = { "outcome", "t" } } }, { outcome = mark.outcome }, unit) }
            if where then
                claims[2] = Narrative.PlaceClaim("pvp.place", "recorded-fight-place",
                    mark, place, supporting, mark.t, words, unit)
            end
            AddDetail(words, "world-fight:" .. (mark.diaryRecordID or i), claims, mark, mark.t)
        end
    end
    for _, login in ipairs(loginDetails) do AddDetail(login.text, "rested-login:" .. login.at, login.claims, nil, login.at) end
    for i, line in ipairs(routineDetails) do
        local metadata = routineMetadata[i]
        AddDetail(line, metadata and metadata.key or ("routine-action:" .. i), routineClaims[i], nil, metadata and metadata.at)
    end
    for _, beat in ipairs(condensed) do
        local key = "routine:" .. (beat.id or beat.order)
        if beat.events then
            for i, event in ipairs(beat.events) do AddDetail(event.text, key .. ":" .. i, event.claims, nil, event.at) end
        else
            AddDetail(beat.text, key, beat.claims, nil, not beat.endAt and beat.at)
        end
    end
    local function RepeatedRoster(option)
        return option.partyJoin and EarlierCompany(earlierCompany, option.partyJoin, e)
            and not ObservedJoin(option.records[1])
    end
    for _, beat in ipairs(stories) do
        if beat.entryPartyDetail then
            local line, claims = Text.DungeonEntryParty(beat.entryVisit, beat.entryPartyDetail)
            AddDetail(line, "entry-party:" .. beat.entryVisit.id, claims, beat.entryVisit, beat.entryVisit.startedAt)
        end
    end
    local detailsByTime, joined = {}, {}
    for _, join in ipairs(e.partyJoins or {}) do joined[join.guid] = true end
    for _, option in ipairs(options or {}) do
        if option.detail and not option.chosen and (not option.partyJoin or hasStory or companions
            or RepeatedRoster(option) or deferredJoins and deferredJoins[ns.DayStart(option.at)]) then
            detailsByTime[#detailsByTime + 1] = option
        end
    end
    table.sort(detailsByTime, Narrative.Earlier)
    for _, option in ipairs(detailsByTime) do
        if option.detailCoveredBy and claimed[option.detailCoveredBy] then
            AddDetail(option.detailRemainder, option.id)
        elseif RepeatedRoster(option) or companions and option.partyJoin and not ObservedJoin(option.records[1]) then
            AddDetail(Fmt(L["I was in a group with %s."], option.title), option.id, nil, nil, option.at)
        else
            local words, claims = Narrative.Words(option)
            AddDetail(words, option.id, claims, nil, not option.endAt and option.at)
        end
    end
    if companions then
        for _, person in ipairs(e.company or {}) do
            local guid = person.guid
            local name = person.partyNearAt and not (companions[guid] or joined[guid]) and Who(guid)
            if name then
                AddDetail(Fmt(L["I saw %s nearby."], Text.Written(name)), "nearby-party:" .. guid, nil, nil, person.partyNearAt)
            end
        end
    end
    for _, moment in ipairs(rest.companionMoments or {}) do
        local name = moment.kind == "death" and Who(moment.guid)
        if name then
            AddDetail(Fmt(L["%s died during the outing."], Text.Written(name)),
                ("companion-death:%d:%s"):format(moment.rec.time, moment.guid), nil, nil, moment.rec.time)
        end
    end
    return { lines = lines, keys = keys, details = extra, detailKeys = extraKeys, detailClaims = extraClaims,
        detailOrigins = extraOrigins, detailTimes = extraTimes,
        lineStories = lineStories, lineGroups = lineGroups, lineEvidence = lineEvidence, lineNotes = lineNotes,
        origin = origin, arrival = arrival, companyPeople = companyPeople, placeShown = previousPlace }
end

function Text.OutingStory(e, now, index, plan)
    plan = plan or Text.PlanOuting(e, ns.Journey.For(e.me or ns.ownGUID))
    local episode = plan.episodes[e]
    local reading = plan.readings and now == plan.now and index == plan.index and plan.readings[e]
        or ReadPlannedPassage(plan, e, now, index)
    local stories = reading.focusedStories or plan.stories[e] or {}
    if reading.focusedStories then
        local lead
        for _, story in ipairs(stories) do
            if story == episode then lead = story; break end
            if not lead or story.manuallyChosen
                or not lead.manuallyChosen and (story.interestScore or 0) > (lead.interestScore or 0) then lead = story end
        end
        episode = lead
    end
    if plan.background and plan.background.skip[episode] then episode = nil end
    reading.stories = stories
    for _, key in ipairs({ "id", "title", "inference", "inferenceState", "sources", "sourceClaims", "sourceRecords",
        "item", "itemAction", "person", "people", "relatedAt", "relatedLabel", "relatedAvailable" }) do
        if episode then reading[key] = episode[key] end
    end
    return reading
end

function Text.OutingLines(e, now, index)
    local story = Text.OutingStory(e, now, index)
    return story.lines, story.keys
end

function Text.EarlierVisit(visit, mapID, now)
    local day = Day(visit.entry.day, now)
    local zone = visit.zoneFallback and MapName(mapID)
    local label = zone and Fmt(L["See %1$s on %2$s"], zone, day) or Fmt(L["See this place on %s"], day)
    local fact = visit.fact
    if not fact then return label end
    local line
    if fact.kind == "level" then
        local spot = fact.subZone and fact.subZone ~= "" and fact.subZone ~= MapName(mapID)
            and PassagePlace(mapID, fact.subZone, "at")
        line = spot and Fmt(L["I reached level %1$d %2$s.##zone"], fact.level, spot)
            or Fmt(L["I reached level %d."], fact.level)
    else
        line = Text.DayPassage({ passage = fact }, now)
    end
    return line and (label .. "\n" .. line) or label
end

-- "so far" under the level being played now.
function Text.Current(e)
    return e.current and L["so far"] or nil
end

-- JRN-23: the line under a level's prose for a first sighting in
-- hindsight. "I first saw Koko in Mulgore. We met again while I was level 4."
function Text.Hindsight(f)
    local name = Short(f.guid) or L["someone##whom"]
    local zone = MapName(f.mapID)
    local line = zone and Fmt(L["I first saw %1$s %2$s.##zone"], name, ns.ZoneIn(f.mapID, zone))
        or Fmt(L["I first saw %s."], name)
    if f.metLevel and f.level and f.metLevel > f.level then
        return line .. " " .. Fmt(L["We met again while I was level %d."], f.metLevel)
    end
    return line .. " " .. L["We met again before I reached the next level."]
end
