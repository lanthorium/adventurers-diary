-- A minimal client boundary, not a WoW emulator. Production Narrative.lua is
-- loaded unmodified; source-shaped feature beats are constructed by fixtures.
local H = {}
local function Fmt(pattern, ...)
    local args = { ... }
    if pattern:find("%%[1-9]%%$") then error("invalid fixture format") end
    if pattern:find("%%[1-9]%$") then
        local result = pattern:gsub("%%(%d+)%$([sd])", function(index, kind)
            local value = args[tonumber(index)]
            return kind == "d" and string.format("%d", value) or tostring(value)
        end)
        return result
    end
    return string.format(pattern, ...)
end
local function Capital(s) return (s:gsub("^%l", string.upper)) end
local function ItemWord(n, label)
    if n == 1 or label:find("[Oo]re$") or label:find("[Cc]loth$") or label:find("[Ff]ish$") then return label end
    if label:sub(-1) == "s" then return label end
    return label .. "s"
end

function H.New(root, baseline, locale)
    local ns = { UI = { JourneyText = {}, Format = {} }, ownGUID = "Player-Test-A", wipeGeneration = 1 }
    ns.Fmt = Fmt
    ns.L = setmetatable({}, { __index = function(_, key) return key:gsub("##.*$", "") end })
    ns.Locale = { Is = function(id) return id == (locale or "enUS") or id == "enUS" and locale == "enGB" end }
    ns.JournalMemories = {
        GetEncounterNote = function(_, id) return ns.notesByID and ns.notesByID[id] end,
        EncounterNotes = function(_, from, to)
            local out = {}
            for _, n in ipairs(ns.notes or {}) do if n.at >= from and n.at < to then out[#out + 1] = n end end
            return out
        end,
    }
    ns.Journey = { At = function(j, at)
        for _, stop in ipairs(j.stops or {}) do if stop.from <= at and at < stop.to then return stop end end
    end }
    ns.DayStart = function(at) return math.floor((at - 18000) / 86400) * 86400 + 18000 end
    ns.ZoneOf = function(id) return id end
    ns.MapName = function(id) return ({ [1] = "Westfall", [2] = "Lakeshire" })[id] end
    ns.CapitalMap = function() return false end
    ns.ZoneIn = function(_, name, prep) return (prep or "in") .. " " .. name end
    ns.Gathering = { NotableYield = function(_, item) return item.notable == true end }
    ns.Workmanship = { Title = function(r) return r.name or r.recipeName end }
    local t = ns.UI.JourneyText
    t.Written = function(s) return s end
    t.Capital, t.MapName, t.ItemWord = Capital, ns.MapName, ItemWord
    ns.UI.Format.List = function(items) return table.concat(items, " and ") end
    local function Load(path) return assert(loadfile(path))("AdventurersDiary", ns) end
    Load(baseline .. "/UI/Journey/Text/Narrative.lua")
    H.baselineCompose = t.Narrative.Compose
    Load(root .. "/UI/Journey/Text/Narrative.lua")
    for _, path in ipairs({ "Core/CompositionalMeaning.lua", "UI/Journey/Text/CompositionalEnglish.lua", "UI/Journey/Text/Compositional.lua", "UI/Journey/Text/CompositionalRepair.lua",
        "Features/Gathering/Meaning.lua", "Features/Workmanship/Meaning.lua", "Features/LevelUps/Meaning.lua", "Features/Quests/Meaning.lua" }) do
        Load(root .. "/" .. path)
    end
    ns.CompositionalMeaning.OriginalCompose = H.baselineCompose
    ns.Load = Load
    return ns
end

function H.Environment(at)
    at = at or 20000
    local stop = { diaryRecordID = "stop-" .. at, kind = "stop", from = at - 100, to = at + 3600,
        mapID = 1, subZone = "Sentinel Hill" }
    local phase = { from = at - 100, to = at + 3600, me = "Player-Test-A" }
    return { stops = { stop } }, phase, stop
end

local serial = 0
function H.Beat(ns, kind, at, label, extras)
    serial = serial + 1
    local r = { diaryRecordID = "fixture-" .. serial, t = at, mapID = 1, subZone = "Sentinel Hill", me = ns.ownGUID }
    local beat = { id = r.diaryRecordID, at = at, order = serial, priority = 30, records = { r }, title = label }
    if kind == "herbalism" or kind == "mining" or kind == "skinning" then
        r.skill, r.subject, r.site, r.outcome, r.gatheredAt = kind, label, "site-" .. serial, "gathered", at
        beat.routineActivity, beat.backgroundGathering = true, true
        beat.text = "I " .. (kind == "mining" and "mined " or kind == "herbalism" and "picked " or "skinned ") .. label .. "."
    elseif kind == "craft" or kind == "fish" or kind == "learn" then
        r.kind, r.name, r.quantity, r.itemID, r.recipeID = kind, label, 1, serial, serial
        beat.routineActivity = kind == "craft"
        local verb, predicate = "made", "work.made"
        if kind == "fish" then verb, predicate = "caught", "work.caught" end
        if kind == "learn" then verb, predicate = "learned", "work.learned" end
        beat.text = "I " .. verb .. " " .. label .. "."
        beat.claims = { ns.UI.JourneyText.Narrative.Claim(predicate, "recorded-profession-action", at, beat.text,
            { { record = r, fields = { "kind", "t", "name", "quantity", "itemID", "recipeID" } } }) }
    elseif kind == "level" then
        r.at = at
        beat.levelMilestone = { pin = r, level = tonumber(label) }
        beat.outingMilestone, beat.priority = true, 55
        beat.text = "I reached level " .. label .. "."
        beat.claims = { ns.UI.JourneyText.Narrative.Claim("character.leveled", "recorded-level-milestone", at, beat.text,
            { { record = r, fields = { "at", "$level", "mapID", "subZone" } } }, { level = tonumber(label) }) }
    elseif kind == "quest" then
        r.questID, r.cycle, r.state, r.title = serial, 1, "turnedIn", label
        beat.quest = { id = r.questID, cycle = 1, title = label, quoted = "“" .. label .. "”", record = r, handIn = r, turnedIn = true }
        beat.text = "I turned in “" .. label .. "”."
        beat.claims = { ns.UI.JourneyText.Narrative.Claim("quest.turned-in", "hand-in-at-recorded-place", at, beat.text,
            { { record = r, fields = { "questID", "cycle", "state", "title", "t", "mapID", "subZone" } } }) }
    else
        beat.text = label
    end
    for k, v in pairs(extras or {}) do r[k] = v end
    return beat, r
end
function H.Copy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}; seen[v] = out
    for k, value in pairs(v) do out[k] = H.Copy(value, seen) end
    return out
end
function H.Text(paragraphs)
    local lines = {}
    for i, p in ipairs(paragraphs) do lines[i] = p.text end
    return table.concat(lines, "\n\n")
end
return H
