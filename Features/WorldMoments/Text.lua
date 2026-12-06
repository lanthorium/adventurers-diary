-- The outing and its map describe what the character could observe. A
-- creature found dead has no credited killer, and a bystander has no part
-- in the duel's result. Realm-wide announcements establish the event's
-- status. A speaker gives the announcement a place only when nearby.
local _, ns = ...
local WorldMoments, Text, L, Fmt = ns.WorldMoments, ns.UI.JourneyText, ns.L, ns.Fmt

local EVENT_ACTIONS = {
    violetDust = { L["I threw violet dust into a campfire."], L["Violet dust at the campfire"], "spellID" },
    faireTalk = { L["I spoke to Sayge at the Darkmoon Faire."], L["Darkmoon Faire"], "npcID" },
    noblegardenEgg = { L["I opened one of the Noblegarden eggs."], L["Noblegarden"], "objectID" },
}

local function AnnouncementWords(rec, detail)
    if type(rec.title) ~= "string" then return end
    local title = Text.Written(rec.title)
    if title == "" then return end
    if rec.state == "reported" then
        local speaker = Text.Written(rec.name)
        local line = rec.source == "nearby" and speaker ~= ""
            and Fmt(L["I heard %1$s bring word of %2$s."], speaker, title)
            or Fmt(L["Word reached me of %s."], title)
        return line, Fmt(L["News of %s"], title)
    end
    if rec.state ~= "began" and rec.state ~= "ended" then return end
    local began = rec.state == "began"
    if rec.source == "nearby" then
        local label = Fmt(began and L["Opening announced for the %s"] or L["End announced for the %s"], title)
        local speaker = Text.Written(rec.name)
        if speaker ~= "" then
            return Fmt(began and L["I heard %1$s announce that the %2$s had begun."]
                or L["I heard %1$s announce that the %2$s had ended."], speaker, title), label
        end
        return Fmt(began and L["I heard an announcement that the %s had begun."]
            or L["I heard an announcement that the %s had ended."], title), label
    elseif rec.source == "realm" then
        local label = Fmt(L["Realm-wide news of the %s"], title)
        if detail then
            return Fmt(began and L["I heard the public announcement that the %s had begun."]
                or L["I heard the public announcement that the %s had ended."], title), label
        end
        return Fmt(began and L["The %s had begun."] or L["The %s had ended."], title), label
    elseif rec.source == "news" then
        return Fmt(began and L["Word reached me that the %s had begun."]
            or L["Word reached me that the %s had ended."], title), Fmt(L["News of the %s"], title)
    end
end

-- The first nearby sample and a later deliberate discovery can have different places.
local function FallenObservation(rec, through)
    local nearby, found = rec.fallenAt, rec.fallenDirectAt
    if type(nearby) ~= "number" or through and nearby >= through then return end
    if type(found) == "number" and found >= nearby and (not through or found < through) then
        return found, rec.fallenDirectWhere or rec.fallenWhere, true
    end
    return nearby, rec.fallenWhere, false
end

local function Words(rec, through, atFirstObservation, detail)
    local action = EVENT_ACTIONS[rec.kind]
    if action then return action[1], action[2] end
    if rec.kind == "announcement" then return AnnouncementWords(rec, detail) end
    if rec.kind == "fishingExtravaganza" then
        if rec.state == "fished" then
            -- The two sources can observe the same catch. Use the best
            -- supported total without adding overlapping tallies together.
            local count = WorldMoments.FishingCount(rec)
            local amount = count == 1 and L["one"] or count <= 10 and Text.WORDS[count] or tostring(count)
            local line = count > 0 and Fmt(L["I caught %s Speckled Tastyfish in the Stranglethorn Fishing Extravaganza."], amount)
                or L["I fished in the Stranglethorn Fishing Extravaganza."]
            return line, L["Stranglethorn Fishing Extravaganza"]
        elseif rec.state == "closed" then
            return L["The Stranglethorn Fishing Extravaganza ended without a winning place for me."], L["Stranglethorn Fishing Extravaganza"]
        elseif rec.state == "won" then
            return L["I earned a winning place in the Stranglethorn Fishing Extravaganza."], L["Stranglethorn Fishing Extravaganza"]
        elseif rec.state == "cashed" then
            local paid = rec.tastyfishSpent
            if type(paid) ~= "number" or paid <= 0 then return end
            local amount = paid == 1 and L["one"] or paid <= 10 and Text.WORDS[paid] or tostring(paid)
            return Fmt(L["I traded %s Speckled Tastyfish to Jang for coins."], amount), L["Stranglethorn Fishing Extravaganza"]
        elseif rec.state == "likelyLost" then
            return L["I probably finished the Stranglethorn Fishing Extravaganza without a winning place."], L["Stranglethorn Fishing Extravaganza"]
        elseif rec.state == "unconfirmed" then
            return L["I have no confirmed result for the Stranglethorn Fishing Extravaganza."], L["Stranglethorn Fishing Extravaganza"]
        end
        return
    end
    if rec.kind == "rare" or rec.kind == "rareFallen" then
        if type(rec.name) ~= "string" or rec.name == "" then return end
        local name = Text.Written(rec.name)
        local direct = rec.direct ~= false and not (through and type(rec.directAt) == "number" and rec.directAt >= through)
        if atFirstObservation and rec.directAtStart == false then direct = false end
        local place = rec.directAtStart and Text.Narrative.Place(rec)
        if rec.kind == "rareFallen" then
            if not direct then
                return Fmt(L["I was near %s’s remains."], name), Fmt(L["Near the remains of %s"], name)
            end
            if place then
                return Text.Capital(Fmt(L["%1$s, I found %2$s dead.##zone"], place, name)), Fmt(L["Found %s dead"], name)
            end
            return Fmt(L["I found %s dead."], name), Fmt(L["Found %s dead"], name)
        end
        local fallen, _, found
        if not atFirstObservation then fallen, _, found = FallenObservation(rec, through) end
        if fallen then
            if found and direct then
                return Fmt(L["I saw %s alive and later found it dead."], name),
                    Fmt(L["Found %s dead after seeing it alive"], name)
            elseif found then
                return Fmt(L["I was near %s while it was alive. Later I found it dead."], name),
                    Fmt(L["Found %s dead"], name)
            elseif direct then
                return Fmt(L["I saw %s alive. Later I was near its remains."], name),
                    Fmt(L["Saw %s alive and was near its remains"], name)
            end
            return Fmt(L["I was near %s while it was alive and later near its remains."], name),
                Fmt(L["Near %s before and after its death"], name)
        end
        if not direct then
            return Fmt(L["I was near %s."], name), Fmt(L["Near %s"], name)
        end
        if place then return Text.Capital(Fmt(L["%1$s, I spotted %2$s.##zone"], place, name)), Fmt(L["Spotted %s"], name) end
        return Fmt(L["I spotted %s."], name), Fmt(L["Spotted %s"], name)
    end
    if rec.kind ~= "duel" and rec.kind ~= "duelFled" then return end
    local winner = rec.winnerGUID and ns.Characters.FullName(rec.winnerGUID)
    local loser = rec.loserGUID and ns.Characters.FullName(rec.loserGUID)
    winner, loser = winner and Text.Written(winner), loser and Text.Written(loser)
    local fled = rec.kind == "duelFled"
    if winner and loser then
        local people = { rec.winnerGUID, rec.loserGUID }
        if fled then
            return Fmt(L["I was nearby when %1$s fled a duel with %2$s."], loser, winner),
                Fmt(L["%1$s fled a duel with %2$s"], loser, winner), people
        end
        return Fmt(L["I was nearby when %1$s beat %2$s in a duel."], winner, loser),
            Fmt(L["%1$s beat %2$s in a duel"], winner, loser), people
    end
    if loser then
        return Fmt(fled and L["I was nearby when %s fled a duel."] or L["I was nearby when %s lost a duel."], loser),
            Fmt(fled and L["%s fled a duel"] or L["%s lost a duel"], loser), { rec.loserGUID }
    end
    if winner then
        return Fmt(fled and L["I was nearby when %s’s opponent fled a duel."]
            or L["I was nearby when %s won a duel."], winner),
            Fmt(fled and L["%s’s opponent fled a duel"] or L["%s won a duel"], winner), { rec.winnerGUID }
    end
    if fled then return L["I was nearby when one of the fighters fled a duel."], L["A duel ended in retreat"] end
    return L["I was nearby when a duel ended."], L["A duel nearby"]
end

local function Claim(rec, form, words)
    local fields
    local action = EVENT_ACTIONS[rec.kind]
    if action then
        fields = { "kind", "t", action[3], "mapID" }
    elseif rec.kind == "announcement" then
        fields = { "kind", "t", "title", "state", "source", "name" }
    elseif rec.kind == "fishingExtravaganza" then
        fields = { "kind", "state", "t", "itemID", "caughtAt", "source", "tastyfishNative", "tastyfishJournal",
            "tastyfishSpent", "tastyfishLeft", "cashOutAt" }
    elseif rec.kind == "rare" or rec.kind == "rareFallen" then
        fields = { "kind", "t", "name", "npcID", "direct", "directAt", "directAtStart", "fallenAt", "fallenDirectAt",
            "mapID", "zone", "subZone" }
    else
        fields = { "kind", "t", "winnerGUID", "loserGUID" }
    end
    return Text.Narrative.Claim("world." .. rec.kind, form, rec.t, words, { { record = rec, fields = fields } })
end

local function RareObservations(rec, through)
    if rec.kind ~= "rare" or type(rec.t) ~= "number" or rec.direct == false or rec.directAtStart == false then return end
    local fallen, where, found = FallenObservation(rec, through)
    if not fallen or fallen <= rec.t then return end
    local origin, destination = Text.Narrative.Place(rec, true), Text.Narrative.Place(where, true)
    if not (origin and destination and origin ~= destination) then return end
    local name = Text.Written(rec.name)
    if not name or name == "" then return end
    local function Spotted()
        local words = L["I spotted %1$s %2$s.##zone"]
        words = Fmt(words, name, words == "I spotted %1$s %2$s." and origin or Text.Narrative.Place(rec))
        return words, { Text.Narrative.Claim("world.rare-sighting", "recorded-rare-location", rec.t, words, {
            { record = rec, fields = { "kind", "t", "name", "npcID", "spawnGUID", "direct", "directAtStart", "mapID", "subZone", "zone" } },
        }) }
    end
    local function Remains()
        local words = found and L["Later I found it dead %s.##zone"] or L["Later, %s, I was near its remains.##zone"]
        local english = words == "Later I found it dead %s." or words == "Later, %s, I was near its remains."
        words = Fmt(words, english and destination or Text.Narrative.Place(where))
        local fields = { "kind", "name", "npcID", "spawnGUID", "fallenAt", "fallenWhere.mapID",
            "fallenWhere.subZone", "fallenWhere.zone" }
        if found then
            fields[#fields + 1] = "fallenDirectAt"
            fields[#fields + 1] = "fallenDirectWhere.mapID"
            fields[#fields + 1] = "fallenDirectWhere.subZone"
            fields[#fields + 1] = "fallenDirectWhere.zone"
        end
        return words, { Text.Narrative.Claim("world.rare-remains", "recorded-rare-location", fallen, words, {
            { record = rec, fields = fields },
        }) }
    end
    return { { write = Spotted }, { write = Remains } }
end

-- A world moment may carry a quiet outing. Busier passages can keep
-- it in Details. The writer omits records claimed by the main account from
-- this paragraph, so the same observation is only told once.
Text.RegisterLines("worldMoment", { at = 83,
    episodes = Text.RecordEpisodes("worldMoments", 46, function(rec, entry)
        local outline = RareObservations(rec, entry.to)
        local line, title, people = Words(rec, entry.to)
        if line then
            outline = outline or { { text = line, claims = { Claim(rec, "recorded-world-moment", line) } } }
            local laterRemains = rec.kind == "rare" and type(rec.fallenAt) == "number" and rec.fallenAt > rec.t
                and (not entry.to or rec.fallenAt < entry.to)
            local sighting = rec.kind == "rare" and rec.direct == true and rec.directAtStart ~= false
                and not FallenObservation(rec, entry.to) and rec or nil
            local beat = { outline = outline, title = title, people = people, interlude = true,
                atmosphereBefore = laterRemains, recipientSighting = sighting,
                priority = rec.kind == "fishingExtravaganza" and 58
                    or rec.kind == "announcement" and rec.source ~= "nearby" and 36 or nil,
                titleClaims = { Claim(rec, "recorded-world-moment-title", title) } }
            if rec.kind == "announcement" and rec.source == "realm" and rec.state ~= "reported" then
                beat.sources, beat.sourceClaims, beat.sourceRecords = { title }, { beat.titleClaims }, { rec }
            end
            return beat
        end
    end),
    lines = function(entry)
        local outline = {}
        for _, rec in ipairs(entry.worldMoments or {}) do
            local observation = RareObservations(rec, entry.to)
            if observation then
                for _, sentence in ipairs(observation) do outline[#outline + 1] = sentence end
            else
                local line = Words(rec, entry.to, nil, true)
                if line then outline[#outline + 1] = { text = line, claims = { Claim(rec, "recorded-world-moment", line) } } end
            end
        end
        local lines, claims = Text.Narrative.Write({ outline })
        return lines[1], nil, claims[1]
    end,
})

function WorldMoments.Tip(rec, now)
    if rec.kind == "announcement" and rec.source ~= "nearby" then return end
    local _, title = Words(rec, nil, true)
    local name = rec.kind == "marked" and rec.rec and rec.rec.placeName
    if rec.kind == "marked" then title = name and Text.Written(name) or L["A moment you marked"] end
    if not title then return end
    local lines = {}
    if rec.kind == "marked" and type(rec.subject) == "string" and rec.subject ~= "" then
        lines[#lines + 1] = Fmt(L["Recently spotted %s"], Text.Written(rec.subject))
    end
    local place = Text.Narrative.Place(rec)
    if place and (not name or name ~= (rec.subZone or ns.MapName(rec.mapID) or rec.zone)) then
        lines[#lines + 1] = Text.Capital(place)
    end
    local time = Text.Foot({ times = { rec.t } }, now)
    if time then lines[#lines + 1] = time end
    return title, lines
end
