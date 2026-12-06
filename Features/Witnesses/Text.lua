-- Witnesses' words on Your Diary's plates: the witness card's (Card.lua)
-- in the margin words' register, the timeline's own verbs (Kind.lua's
-- rows) so the card and the profile's row say the same thing: who (the
-- subject, in the hand), what they did (the hand), what it was against
-- (small print); its tooltip; and the caption's sentence where the card
-- has no room (Text.RegisterCaption, UI/Journey/Text/Caption.lua). `w` is the
-- plate's witness (Card.lua's Choose). A creature's name in a sentence
-- ("a Ragged Young Wolf") is the core's Text.KillerName. Copy changes go
-- through the copywriter skill, as every player-read word does.

local addonName, ns = ...

local Witnesses = ns.Witnesses
local Text = ns.UI.JourneyText
local Capital, Glue, Health, NUMBER, Short, When, Who =
    Text.Capital, Text.Glue, Text.Health, Text.NUMBER, Text.Short, Text.When, Text.Who
local L, Fmt = ns.L, ns.Fmt

-- Their first name, "Someone" where the buffer no longer has it. A witness the
-- player wrote in (Kind.lua's Written) goes by the name as written, which is all
-- a typed name has, and all that is left of a picked one once they are forgotten.
function Witnesses.Name(w)
    return w and w.name or Short(w and w.guid) or L["Someone"]
end

-- How many more were there, after the name on the card's one line:
-- "& another", "& two others" (the user's words, 14 Oct); nil for none.
-- `prose`: as a sentence says it, "and another", "and two others".
function Witnesses.Others(n, prose)
    n = n or 0
    if n < 1 then return nil end
    local word = NUMBER[n] or tostring(n)
    if prose then return Fmt(L["and %s##others"], ns.Plural(n, L["another|%s others##plural"], word)) end
    return ns.Plural(n, L["& another|& %s others##plural"], word)
end

-- The player's own annotation may say they saw the death. Automatic
-- targeting observations leave the duration for the tooltip.
function Witnesses.Look(w)
    return w and w.type == Witnesses.WATCHED and w.written and "saw" or nil
end

-- Directly attributed actions describe what the person did. Targeting
-- describes presence around a death, with its timing in the tooltip.
-- The player's own interpretation keeps its existing words.
--
-- `form` is how the sentence takes it, where English says the same words
-- and another language does not:
--   nil      after one name, or under it: "Numa saved you"
--   "many"   after several, the verb theirs: "Numa and another saved you"
--   "line"   a line of its own with no one named before it: "Saved you"
local DEEDS_SAID = {
    one = { saw = L["saw you die"], watched = L["watched you die"], saved = L["saved you"], tried = L["tried to save you"],
        heal = L["healed you"], absorb = L["shielded you"], dispel = L["removed a harmful effect from you"] },
    many = { saw = L["saw you die##many"], watched = L["watched you die##many"], saved = L["saved you##many"],
        tried = L["tried to save you##many"], heal = L["healed you##many"], absorb = L["shielded you##many"],
        dispel = L["removed a harmful effect from you##many"] },
    line = { saw = L["saw you die##line"], watched = L["watched you die##line"], saved = L["saved you##line"],
        tried = L["tried to save you##line"], heal = L["healed you##line"], absorb = L["shielded you##line"],
        dispel = L["removed a harmful effect from you##line"] },
}
local SEEN_SAID = {
    one = { died = L["was seen around the time you died"], survived = L["was seen during the fight"] },
    many = { died = L["were seen around the time you died##many"], survived = L["were seen during the fight##many"] },
    line = { died = L["was seen around the time you died##line"], survived = L["was seen during the fight##line"] },
}
--
-- The deed holds no name, so a locale whose verb agrees with the witness
-- writes <they:he/she> and it is picked here by their record's sex.
local function Theirs(w, text, under)
    local record = w and w.guid and ns.Characters.Get and ns.Characters.Get(w.guid)
    return ns.Locale.They(text, record and record.sex or nil), under
end

local function KillDeed(w, form)
    local words = form == "many" and L["finished off your foe|finished off %d foes##many##plural"]
        or (form == "line" and L["finished off your foe|finished off %d foes##line##plural"]
            or L["finished off your foe|finished off %d foes##plural"])
    return ns.Plural(w.kills or 1, (Theirs(w, words)))
end

function Witnesses.Deed(w, form)
    local role = Witnesses.Role(w and w.type, w)
    if w and w.written then
        role = w.type == Witnesses.WATCHED and "saw" or (w.type == Witnesses.SAVED and "saved" or "tried")
    end
    if role == "kill" then return KillDeed(w, form) end
    local said = DEEDS_SAID[form] or DEEDS_SAID.one
    if said[role] then return Theirs(w, said[role]) end
    said = SEEN_SAID[form] or SEEN_SAID.one
    return Theirs(w, said[role])
end

-- A written interpretation may connect the person to a creature. The one
-- automatic creature clause is an attributed killing blow on that exact
-- threat; it never connects the threat to the user's cause of death.
function Witnesses.Foe(w)
    local name = w and w.creature and Text.KillerName(w.creature)
    if not name then return nil end
    if not w.written then
        -- This is the exact threat killed, not the killer inferred from a
        -- target. A separate clause keeps that distinction on a fatal aid.
        if Witnesses.Proven(w) and (w.kills or 1) == 1 and ((w.kills or 0) > 0 or w.action == "kill") then
            return Fmt(Theirs(w, L["finished off %s"]), name)
        end
        return nil
    end
    return Fmt(w.type == Witnesses.WATCHED and L["to %s##witness"] or L["from %s##witness"], name)
end

-- The witness in a sentence of its own after the caption's, where the card
-- has no room: "Grisha was seen around the time you died.", or the player's own
-- "Numa and another tried to save you." for a written witness.
function Witnesses.Caption(w)
    local who = Witnesses.Name(w)
    local others = Witnesses.Others(w and w.others, true)
    if others then who = Fmt(L["%1$s %2$s##name and others"], who, others) end
    return Fmt(L["%1$s %2$s."], who, (Witnesses.Deed(w, others and "many" or nil)))
end

-- The card's tooltip: their full name, who they are, the qualifying
-- observation or actions, and when. Old targeting snapshots do not gain
-- proof merely by being read. One the player wrote in keeps their
-- interpretation, distinct from the automatic observation. Its
-- mark's tooltip is this too, where the card may have found no room, so the deed
-- and the creature are spelt out.
-- What a written witness did, with its creature: "Saved you from Hogger".
-- `form`: Witnesses.Deed's ("line" where the deed starts a line).
-- Resolve aid from existing People rows when writing an outcome. This
-- keeps the claim tied to one fight and follows the diary's forgetting rules.
function Witnesses.AidForFight(ctx, started, ended, mapID)
    if not (type(started) == "number" and type(ended) == "number" and type(mapID) == "number") then return nil end
    ctx.outcomeWitnesses = ctx.outcomeWitnesses or ns.Journey.WitnessIndex()
    local me = ctx.me or ns.ownGUID
    local best
    for _, w in ipairs(ctx.outcomeWitnesses) do
        if w.t > ended then break end
        local row, c = w.row, w.row.context
        if w.t == ended and row.me == me and (row.type == Witnesses.AID or row.type == Witnesses.HELPED)
            and Witnesses.Proven(c) and c.action ~= "witness" and c.started == started and c.ended == ended
            and (ns.ZoneOf(row.mapID) or row.mapID) == mapID
            and (not best or w.guid < best.guid) then
            best = w
        end
    end
    return best
end

function Witnesses.OutcomeAid(w)
    local c = w.row.context
    -- The action may be the same on either side of the outcome. Avoid
    -- turning a verified heal or shield into a claim about what it prevented.
    local observed = { guid = w.guid, type = Witnesses.AID, evidence = c.evidence,
        method = c.method, action = c.action, kills = c.kills,
        creature = c.name and { name = c.name, rank = c.rank } }
    local foe = Witnesses.Foe(observed)
    return foe and Fmt(L["%1$s %2$s."], Witnesses.Name(observed), foe) or Witnesses.Caption(observed)
end

local JOURNAL_AID = {
    heal = L["%s healed me."],
    absorb = L["%s shielded me."],
    dispel = L["%s removed a harmful effect from me."],
}

function Witnesses.JournalAid(w)
    local c = w.row.context
    local name = Text.Written(c.grouped and c.action == "kill" and ns.Characters.FullName(w.guid) or Witnesses.Name(w))
    if c.action == "kill" then
        local foe = (c.kills or 1) == 1 and Text.KillerName(c)
        if foe then return Fmt(L["%1$s brought down %2$s."], name, Text.Written(foe)) end
        return ns.Plural(c.kills or 1, L["%s finished off one of my attackers.|%s finished off several of my attackers.##plural"], name)
    end
    local words = JOURNAL_AID[c.action]
    if words then return Fmt(words, name) end
end

local function SeriousAid(w, entry, j)
    local c = w.row.context
    if w.row.type == Witnesses.HELPED and c.ended == w.t then return true, L["I died in the fight."] end
    local substantial = c.substantial or (c.action == "kill" and c.name)
    if type(c.started) ~= "number" or c.ended ~= w.t then return substantial end
    local mapID = ns.ZoneOf(w.row.mapID) or w.row.mapID
    if not mapID then return substantial end
    local call = ns.CloseCalls.Match(j, c.started, c.ended, mapID)
    if call then
        local words, details = ns.CloseCalls.JournalStory(call)
        return true, words, call, details
    end
    for _, pull in ipairs(entry.badPulls or {}) do
        if pull.started == c.started and pull.t == c.ended and pull.mapID == mapID
            and (pull.outcome == "died" or pull.outcome == "survived") then return true end
    end
    return substantial
end

local function OutingAidDetails(e, _, _, _, original)
    local lines, seen = {}, {}
    for _, w in ipairs(e.observedAid or {}) do
        local pvp = ns.WorldPvP and ns.WorldPvP.AidContact(original or e, w)
        local line = not pvp and Witnesses.JournalAid(w)
        if line and not seen[line] then
            seen[line] = true
            lines[#lines + 1] = line
            if #lines == 3 then break end
        end
    end
    return #lines > 0 and table.concat(lines, " ") or nil
end

Text.RegisterLines("witness-aid", { at = 69, outing = false, lines = OutingAidDetails, episodes = function(e, j, add)
    for _, w in ipairs(e.observedAid or {}) do
        local who = ns.Characters.Name(w.guid)
        if who then
            local c = w.row.context
            -- Match the suffix used by the diary's Forget handler.
            local id = ("witness-aid:%s:%s:%s"):format(w.t, c.started or "", w.guid)
            local automatic, outcome, related, sources = SeriousAid(w, e, j)
            local words = Witnesses.JournalAid(w)
            if words then
                add(Text.Story({ text = outcome and (outcome .. " " .. words) or words, at = w.t, person = w.guid, title = who,
                    id = id, records = { w.row, related }, sources = sources, priority = related and 59 or 38, automatic = automatic,
                    relationshipDeed = "aid",
                    followsStory = c.encounter and ("fight:" .. c.encounter) }))
            end
        end
    end
end })

local function Did(w, form)
    local foe = Witnesses.Foe(w)
    local deed = Witnesses.Deed(w, form)
    return foe and Fmt(L["%1$s %2$s##deed and foe"], deed, foe) or deed
end

-- What the qualifying observation actually supplied. A tooltip can keep
-- several contributions even though the short deed chooses one. Counts
-- and amounts are deliberately not made into a claim about health left.
local function AidLines(w, lines)
    if (w.healed or 0) > 0 or w.action == "heal" then lines[#lines + 1] = Theirs(w, L["healed you##line"]) end
    if (w.absorbed or 0) > 0 or w.action == "absorb" then lines[#lines + 1] = Theirs(w, L["shielded you##line"]) end
    if (w.dispelled or 0) > 0 or w.action == "dispel" then
        lines[#lines + 1] = Theirs(w, L["removed a harmful effect from you##line"])
    end
    if (w.kills or 0) > 0 or w.action == "kill" then
        lines[#lines + 1] = Witnesses.Foe(w) or KillDeed(w, "line")
    end
end

function Witnesses.Tip(w, now)
    if w.written then
        local lines = { Capital(Did(w, "line")) }
        if ns.Witnesses.Card.Evidence(w) then lines[#lines + 1] = Fmt(L["You came out of it with %s"], Health(w)) end
        lines[#lines + 1] = When(w.t, w.level, now)
        return Who(w.guid) or Witnesses.Name(w), lines
    end
    local record = ns.Characters.Get and ns.Characters.Get(w.guid) or nil
    local lines = {}
    if record then
        local who = {}
        if record.level then who[#who + 1] = Fmt(L["Level %d"], record.level) end
        who[#who + 1] = ns.UI.Format.RaceName(record)
        who[#who + 1] = ns.UI.Format.ClassName(record)
        if #who > 0 then lines[#lines + 1] = table.concat(who, " ") end
    end
    local proved = Witnesses.Proven(w)
    local first = #lines + 1
    if proved and w.method == "target_streak" then
        lines[#lines + 1] = Fmt(Theirs(w, L["Had you or a foe targeted for %s"]),
            Glue(Fmt(L["%s seconds"], ns.UI.Format.Decimal(w.watched or 0, 1))))
    elseif proved then
        AidLines(w, lines)
    else
        lines[#lines + 1] = L["Had you or a foe targeted"]
    end
    for i = first, #lines do lines[i] = Capital(lines[i]) end
    local more = w.others or 0
    if more > 0 then
        lines[#lines + 1] = ns.Plural(more, proved and L["One other was there too|%s others were there too##plural"]
            or L["One other was seen too|%s others were seen too##plural"],
            Capital(NUMBER[more] or tostring(more)))
    end
    local at = w.death or w.call
    lines[#lines + 1] = When(w.t, at and at.level, now)
    return Who(w.guid) or Witnesses.Name(w), lines
end

-- The written witnesses' mark on a plate (Card.lua's `witnessed`): every
-- one on the spot together, `list` as Witnesses.Written reads them (9 Nov
-- 2026: two on one spot each said their name and time again). Who, then
-- what they did, each deed once with how often ("Saved you from Hogger
-- twice"), then when and at what level (ns.Deaths.Foot, the ending the
-- death-side marks share). One person: their name, a line a deed, the
-- health a rescue left where there was one rescue (DEEDS of them, the last
-- "And more besides" where there were more). Several: "Two
-- witnesses", a line each ("Grisha saved you from Hogger"), PEOPLE of them,
-- then "Others were there too". Four lines at most.
local PEOPLE, DEEDS = 3, 3

-- A person's deeds, each once: { text, n }, in the order first done.
local function Deeds(ws, form)
    local by, list = {}, {}
    for _, w in ipairs(ws) do
        local did = Did(w, form)
        if not by[did] then
            by[did] = { text = did, n = 0 }
            list[#list + 1] = by[did]
        end
        by[did].n = by[did].n + 1
    end
    return list
end

local function Often(d)
    return d.n > 1 and Fmt(L["%1$s %2$s##times"], d.text, ns.UI.Format.Times(d.n)) or d.text
end

function Witnesses.Tips(list, now)
    local people, of = {}, {}
    for _, w in ipairs(list) do
        local key = w.guid or Witnesses.Name(w)
        if not of[key] then
            of[key] = {}
            people[#people + 1] = of[key]
        end
        of[key][#of[key] + 1] = w
    end
    local lines = {}
    if #people == 1 then
        local ws = people[1]
        local deeds = Deeds(ws, "line")
        for i = 1, math.min(#deeds, DEEDS) do lines[i] = Capital(Often(deeds[i])) end
        if #deeds > DEEDS then lines[DEEDS] = L["And more besides"] end
        if #ws == 1 and ns.Witnesses.Card.Evidence(ws[1]) then
            lines[#lines + 1] = Fmt(L["You came out of it with %s"], Health(ws[1]))
        end
        lines[#lines + 1] = ns.Deaths.Foot(list, now)
        return Who(ws[1].guid) or Witnesses.Name(ws[1]), lines
    end
    for i, ws in ipairs(people) do
        if i == PEOPLE and #people > PEOPLE then
            lines[i] = L["Others were there too"]
            break
        end
        local deeds = Deeds(ws)
        local said = {}
        for k, d in ipairs(deeds) do said[k] = Often(d) end
        lines[i] = Fmt(L["%1$s %2$s##name and deed"], Witnesses.Name(ws[1]), ns.UI.TimelineText.Join(said, L["%1$s and %2$s"]))
    end
    lines[#lines + 1] = ns.Deaths.Foot(list, now)
    return Capital(ns.Plural(#people, L["%s witness|%s witnesses##plural"],
        NUMBER[#people] or tostring(#people))), lines
end

-- Someone who was there at a death or a close call on the plate
-- (Card.lua's Choose) whose card found no room beside it: `said.witness`,
-- told in a sentence of its own after the rest, in the timeline's words
-- ("Two deaths, to a Sunscale Lashtail. Grisha was seen around the time you
-- died."). With the card beside the plate the words say nothing of them;
-- the creature the card names is the margin's to leave out (`said.death`,
-- `said.close`), as with the killer's. A coda (`at` 10) and nothing else:
-- it gathers no moment of the plate's.
Text.RegisterCaption("witness", {
    coda = { at = 10, say = function(c)
        local w = c.said.witness
        return w and Witnesses.Caption(w) or nil
    end },
})

-- Witnesses the player wrote in (Kind.lua's Written) whose cards found no room:
-- each a sentence of its own, as a detected one's, after it (coda 20). Written
-- ones are told separately from `said.witness` because a plate may hold one real
-- witness and any number of written ones. With its card shown nothing is said.
Text.RegisterCaption("witnessed", {
    coda = { at = 20, say = function(c)
        local left = c.said.witnessed
        if not (left and left[1]) then return nil end
        local sentences = {}
        for i, w in ipairs(left) do sentences[i] = Witnesses.Caption(w) end
        return table.concat(sentences, " ")
    end },
})
