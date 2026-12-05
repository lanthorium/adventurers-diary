-- A dungeon run's page in Your Diary's words (ns.UI.JourneyText): the
-- keepsake page (.claude/ui-proposal/super-plate.md, B, round 5, 28 Oct;
-- UI/Journey/Run.lua). The user's own wording, taken as written: no
-- /copywriter pass (their decision, 28 Oct).
--
-- The module and its siblings: UI/Journey/Text/Grammar.lua.

local addonName, ns = ...

local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local G = ns.Locale.grammar

-- Numbers a person says in words, up to twenty; past that, figures. Where
-- a sentence takes "one", it has its own template (a translation's "one"
-- changes with its noun).
local SAID = { L["one"], L["two"], L["three"], L["four"], L["five"], L["six"], L["seven"], L["eight"], L["nine"],
    L["ten"], L["eleven"], L["twelve"], L["thirteen"], L["fourteen"], L["fifteen"], L["sixteen"], L["seventeen"],
    L["eighteen"], L["nineteen"], L["twenty"] }
local function Said(n)
    return SAID[n] or tostring(n)
end
Text.RunSaid = Said

-- How long, in hours and minutes: "35 minutes", "1 hour 52 minutes",
-- "2 hours"; under a minute, "a minute".
function Text.RunDuration(seconds)
    local minutes = math.floor((seconds or 0) / 60 + 0.5)
    if minutes < 1 then return L["a minute"] end
    local h, m = math.floor(minutes / 60), minutes % 60
    local hours = ns.Plural(h, L["%d hour|%d hours##plural"])
    local mins = ns.Plural(m, L["%d minute|%d minutes##plural"])
    if h > 0 and m > 0 then return Fmt(L["%1$s %2$s##hours minutes"], hours, mins) end
    return h > 0 and hours or mins
end

-- The subtitle: the level span and the time inside, no date (the user):
-- "Level 22–23, 1 hour 52 minutes", or "Level 22, 35 minutes".
function Text.RunSubtitle(from, to, seconds)
    local time = Text.RunDuration(seconds)
    if not from then return time end
    if to and to > from then return Fmt(L["Level %1$d\226\128\147%2$d, %3$s"], from, to, time) end
    return Fmt(L["Level %1$d, %2$s"], from, time)
end

-- The boss strip: "4 out of 7 bosses slain", or "Full run" (underlined by
-- the page in ink, never by the font).
function Text.RunBosses(k, m, full)
    if full then return L["Full run"] end
    return Fmt(L["%1$d out of %2$d bosses slain"], k or 0, m or 0)
end

-- An illustrated run note uses only the observation it is beside. Echo
-- neither the route of a map nor the outcome of an unobserved encounter.
function Text.RunStudyLine(observation)
    local kind = observation.kind
    if kind == "entry" then return L["I went inside."] end
    if kind == "exit" then return L["I left.##dungeon visit"] end
    if kind == "boundary" then return L["My notes from inside end here."] end
    local name = Text.Written(observation.source.name)
    if observation.outcome == "success" then return Fmt(L["I got through the encounter with %s."], name) end
    if observation.outcome == "failure" then return Fmt(L["I faced %s, but the attempt failed."], name) end
    return Fmt(L["I encountered %s."], name)
end

-- The slip pinned to the last keepsake: "and eleven more".
function Text.RunMore(n)
    return ns.Plural(n, L["and one more|and %s more##plural"], Said(n))
end

-- Whose a keepsake is: "yours at last", "yours", "Brom's" ("Atlas'").
function Text.RunWhose(item, name)
    if item.mine then return item.atLast and L["yours at last"] or L["yours"] end
    if not name or name == "" then return L["someone's"] end
    if G.Genitive then return G.Genitive(name) end
    return name:find("s$") and (name .. "'") or (name .. "'s")
end

-- The fallen note counts individual party deaths.
function Text.RunFell(n)
    return ns.Plural(n, L["%d party death|%d party deaths##plural"])
end

-- One of the fallen with how often: "you", "you twice", "Brom thrice",
-- "Zuri four times".
function Text.RunFallenOne(name, times)
    if times == 1 then return name end
    if times == 2 then return Fmt(L["%s twice"], name) end
    if times == 3 then return Fmt(L["%s thrice"], name) end
    return ns.Plural(times, L["%1$s %2$s time|%1$s %2$s times##plural"], name, Said(times))
end

-- Everyone who fell, as many as `fits(words)` lets in, the rest counted:
-- "you twice, Brom twice, Zuri, Grimble", "…, and three others". `names`
-- is each one's words (RunFallenOne). Returns the words.
function Text.RunFallen(names, fits)
    for take = #names, 1, -1 do
        local rest = #names - take
        local words = names[1]
        for i = 2, take do words = Fmt(L["%1$s, %2$s##list"], words, names[i]) end
        if rest > 0 then words = ns.Plural(rest, L["%1$s, and %2$s other|%1$s, and %2$s others##plural"], words, Said(rest)) end
        if take == 1 or not fits or fits(words) then return words end
    end
    return ""
end

-- A death in the fallen note's tooltip: "Grimble died to Overlord Ramtusk".
function Text.RunDiedTo(name, killer)
    -- "you" takes its own verb in a translation ("du starbst").
    if name == Text.RUN.you then
        if killer and killer ~= "" then return Fmt(L["you died to %s"], killer) end
        return L["you died"]
    end
    if killer and killer ~= "" then return Fmt(L["%1$s died to %2$s"], name, killer) end
    return Fmt(L["%s died"], name)
end

-- After the names: members a run saved no name for, "and one you didn't
-- keep"; and who has no room on this turn of the list, "and 34 others".
function Text.RunStrangers(n)
    return ns.Plural(n, L["and one you didn't keep|and %s you didn't keep##plural"], Said(n))
end
function Text.RunOthers(n)
    return ns.Plural(n, L["and %d other|and %d others##plural"])
end

function Text.EarlierParty(names, earlier, current)
    local days = math.floor((ns.DayStart(current.startedAt) - ns.DayStart(earlier.startedAt)) / ns.DAY + 0.5)
    local when = L["earlier that day"]
    if days == 1 then
        when = L["the day before"]
    elseif days > 60 then
        when = Fmt(L["on %s"], ns.UI.Format.DayMonth(earlier.startedAt, current.startedAt))
    elseif days > 1 then
        when = ns.Plural(days, L["%d day earlier|%d days earlier##plural"])
    end
    local where = earlier.name or ns.Dungeons.Name(earlier.instanceID, earlier.wing)
    local who = ns.UI.Format.List(names)
    if not where then return Fmt(L["I was with %1$s %2$s."], who, when) end
    return Fmt(L["I was with %1$s %2$s %3$s."], who, ns.ZoneIn(nil, where), when),
        Fmt(L["%1$s, %2$s, %3$s##earlier run"], where, who, when)
end

Text.RUN = {
    nobody = L["Nobody fell."],
    nothing = L["No noteworthy drops."],
    you = L["you"],
    someone = L["someone"],
    open = L["Click to open its map."],
    sheet = L["Click to open its sheet."],
    add = L["+ Add"],
    earlier = L["Open the earlier run"],
    back = L["Back to the later run"],
}

-- The title's tooltip, TLN-12's line: "Razorfen Kraul, 35 min, 4 of 6
-- bosses, 6 deaths, with Brom, Kaelith and Zuri".
function Text.RunTip(visit, seconds, k, m, deaths, names)
    local parts = { visit.name or L["A dungeon"], ns.UI.Format.Duration(seconds) }
    if m then parts[#parts + 1] = Fmt(L["%1$d of %2$d bosses"], k, m) end
    if deaths > 0 then parts[#parts + 1] = ns.Plural(deaths, L["%d death|%d deaths##plural"]) end
    local line = parts[1]
    for i = 2, #parts do line = Fmt(L["%1$s, %2$s##list"], line, parts[i]) end
    local with = ns.UI.Format.List(names or {}, { max = 4, shown = 3, more = ns.UI.Format.OTHERS })
    if with then line = Fmt(L["%1$s, with %2$s"], line, with) end
    return line
end

-- Keep encounter results in order. Consecutive attempts can share a
-- sentence when their encounter IDs and recorded times establish a retry.
function Text.EncounterClaim(visit, pull, outcome, words, form, unit, at)
    if not (ns.JourneyID(pull.id) and type(pull.start) == "number" and type(pull.stop) == "number") then return end
    return Text.Narrative.Claim("encounter.outcome", form, at or pull.stop, words, { {
        record = visit, collection = "pulls", match = { id = pull.id, start = pull.start },
        fields = { "name", "stop", "outcome", "killed", "groupDown", "secret", "startObserved", "confirmation", "confirmedAt" },
    } }, { visit = visit.id, encounter = pull.id, attempt = pull.start, outcome = outcome }, unit)
end

function Text.RunTurningPoints(visit)
    local outcomes, hasFailure = {}, false
    for order, pull in ipairs(visit.pulls or {}) do
        if not pull.secret and type(pull.name) == "string" and pull.name ~= "" and type(pull.stop) == "number" then
            local outcome = ns.Instances.PullOutcome(pull)
            if outcome == "failure" or outcome == "success" then
                outcomes[#outcomes + 1] = { at = pull.stop, pull = pull, order = order, outcome = outcome, failures = {} }
                hasFailure = hasFailure or outcome == "failure"
            end
        end
    end
    if not hasFailure then return {} end
    table.sort(outcomes, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)

    local points, victories = {}, {}
    for _, beat in ipairs(outcomes) do
        local pull, previous = beat.pull, points[#points]
        local success = beat.outcome == "success"
        if success then
            victories[pull.name] = true
            if pull.id then victories[pull.id] = true end
        end
        local same = previous and previous.outcome == "failure" and pull.id and previous.pull.id == pull.id
            and previous.at < beat.at
        local wipe = pull.groupDown == true
        local datedStart = type(pull.start) == "number" and pull.start < beat.at
        local separate = same and datedStart and previous.at <= pull.start
        if same and not success and datedStart and not separate and previous.wipe == wipe then
            -- Overlapping copies do not establish separate attempts.
            beat.failures, beat.wipe = previous.failures, previous.wipe
            points[#points] = beat
        elseif separate and (success or previous.wipe == wipe) then
            previous.failures[#previous.failures + 1] = previous.pull
            beat.failures, beat.wipe = previous.failures, previous.wipe
            points[#points] = beat
        else
            beat.wipe = wipe
            points[#points + 1] = beat
        end
    end
    for _, name in ipairs(visit.bossesKilled or {}) do victories[name] = true end

    for i, beat in ipairs(points) do
        local name = Text.Written(beat.pull.name)
        local attempts = #beat.failures
        local line
        if beat.outcome == "success" then
            if attempts == 0 then
                line = Fmt(L["The encounter with %s ended in victory."], name)
            elseif beat.wipe then
                line = ns.Plural(attempts,
                    L["My whole group was dead when the fight with %2$s ended. The encounter ended in victory on a later attempt.|My whole group was dead at the end of %1$s fights with %2$s. The encounter ended in victory on a later attempt.##plural"],
                    Said(attempts), name)
            else
                line = ns.Plural(attempts,
                    L["An earlier attempt against %2$s failed. This time the encounter ended in victory.|After %1$s failed attempts against %2$s, this one ended in victory.##plural"],
                    Said(attempts), name)
            end
        elseif beat.wipe then
            line = ns.Plural(attempts + 1,
                L["My whole group was dead when the fight with %2$s ended.|My whole group was dead at the end of %1$s fights with %2$s.##plural"],
                Said(attempts + 1), name)
        else
            line = ns.Plural(attempts + 1,
                L["One attempt against %2$s ended in defeat.|%1$s attempts against %2$s ended in defeat.##plural"],
                Said(attempts + 1), name)
        end
        local claims, unit = {}, {}
        local form = beat.wipe and "recorded-group-wipe" or attempts > 0 and "distinct-retry-outcomes" or "recorded-encounter-outcome"
        for _, failed in ipairs(beat.failures) do
            local claim = Text.EncounterClaim(visit, failed, "failure", line, form, unit)
            if not claim then claims = nil; break end
            claims[#claims + 1] = claim
        end
        local decisive = Text.EncounterClaim(visit, beat.pull, beat.outcome, line, form, unit)
        if decisive and claims then claims[#claims + 1] = decisive else claims = nil end
        local sentences = { { text = line, claims = claims } }
        if i == #points and beat.outcome == "failure" and type(visit.endedAt) == "number" and visit.endedAt >= beat.at then
            local spans = visit.spans
            local lastSpan = spans and spans[#spans]
            local raw = beat.pull.name
            if (not lastSpan or lastSpan.to) and not (victories[raw] or victories[beat.pull.id] or visit.inferred and visit.inferred[raw]) then
                sentences[#sentences + 1] = { text = Fmt(L["I have no note of beating %s on that visit."], name) }
            end
        end
        local lines, proof = Text.Narrative.Write({ sentences })
        beat.text, beat.title, beat.claims = lines[1], name, proof[1]
    end
    return points
end

-- Pass full lists as written for this locale. A linked killer can still
-- take its article because the standalone form begins with the diarist.
local DungeonWords = {
    opening = function(visit, title)
        if visit.instanceType == "raid" then return Fmt(L["I entered the raid at %s."], title) end
        local zonePhrase = ns.DungeonIn(visit.instanceID, title, "into")
        return zonePhrase and Fmt(L["I went %s.##dungeon entry"], zonePhrase) or L["I went inside."]
    end,
    firstBoss = function(name) return Fmt(L["%s fell first.##dungeon"], name) end,
    bosses = function(names) return Fmt(L["%s went down.##dungeon"], names) end,
    close = function(names, single, full)
        if full and single then return Fmt(L["%s was the last boss to fall."], names) end
        return Fmt(full and L["With %s down, every boss had fallen."] or L["%s fell before the run ended."], names)
    end,
    equip = function(names) return Fmt(L["I put on my %s."], names) end,
    returnInside = L["I made it back inside."],
    returnBoss = function(name, full)
        return Fmt(full and L["After I made it back inside, %s was the last boss to fall."]
            or L["After I made it back inside, %s fell."], name)
    end,
    death = function(killer, shortly)
        if killer then
            return Fmt(shortly and L["I was killed by %s just before the run ended."]
                or L["I was killed by %s."], killer)
        end
        return shortly and L["I died just before the run ended."] or L["I died."]
    end,
    afterBoss = function(names, killer, shortly)
        if killer then
            return Fmt(shortly and L["After %1$s went down, %2$s killed me just before the run ended."]
                or L["After %1$s went down, %2$s killed me."], names, killer)
        end
        return Fmt(shortly and L["After %s went down, I died just before the run ended."]
            or L["After %s went down, I died."], names)
    end,
}

local function RunLink(ref, name)
    return "|H" .. ref .. "|h|cff" .. ns.Style.HEX.accent .. Text.Written(name) .. "|r|h"
end

-- An item receipt says who received it. Equipment and the encounter that
-- supplied an item have their own evidence.
function Text.RunLootDetails(visit, scope)
    local details, copies = {}, {}
    if visit.me ~= (scope.me or ns.ownGUID) or not ns.JourneyID(visit.id) then return details end
    for _, loot in ipairs(visit.loot or {}) do
        local at, guid = loot.time, ns.SafeGUID(loot.guid)
        if guid and type(at) == "number" and scope.from <= at and at < scope.to and type(loot.item) == "string" then
            local ref, name = loot.item:match("|H(item:%d+[%d:%-]*)|h%[(.-)%]|h")
            if name and name ~= "" then
                local item = RunLink("sditem:" .. ref, name)
                local itemID = tonumber(ref:match("^item:(%d+)"))
                local match, fields = { guid = guid, time = at }, { "item" }
                if loot.itemID == itemID then
                    match.itemID = itemID
                else
                    match.item, fields = loot.item, { "itemID" }
                end
                local sources = { { record = visit, collection = "loot", match = match, fields = fields } }
                local words
                if guid == visit.me then
                    words = Fmt(L["I received %s.##instance loot"], item)
                else
                    for _, member in ipairs(visit.members or {}) do
                        if member.guid == guid and type(member.first) == "string" and member.first ~= "" then
                            local who = Text.Written(ns.JoinName(member.first, member.surname))
                            words = Fmt(L["%1$s received %2$s.##instance loot"], who, item)
                            break
                        end
                    end
                    words = words or Fmt(L["Someone in my group received %s.##instance loot"], item)
                end
                local claim = Text.Narrative.Claim("instance.loot-received", "recorded-visit-loot", at, words, sources,
                    { visit = visit.id, item = loot.itemID, recipient = guid })
                local key = ("%s:%s:%s"):format(at, itemID, guid)
                copies[key] = (copies[key] or 0) + 1
                local id = ("run-loot:%d:%s:%s:%d:%s"):format(visit.id, at, itemID, copies[key], guid)
                details[#details + 1] = Text.Story({ id = id, title = Text.Written(name),
                    text = words, at = at, claims = { claim }, records = { loot },
                    itemLink = loot.itemID == itemID and item or nil,
                    priority = 25, automatic = false, detail = true })
            end
        end
    end
    return details
end

-- A personal receipt gets a place in the comeback when the recovered
-- encounter's loot table identifies it and the receipt falls between fights.
function Text.ComebackReceipt(visit, won, following)
    local receipt
    for _, detail in ipairs(Text.RunLootDetails(visit, { me = visit.me,
        from = won.confirmedAt, to = following.start })) do
        local loot = detail.records[1]
        if detail.itemLink and detail.at > won.confirmedAt and loot.guid == visit.me then
            local boss = ns.Dungeons.LootBoss(visit.instanceID, loot.itemID, true)
            if boss and boss.id == won.id and not ns.Dungeons.IsTrash(boss) then
                if receipt then return end
                receipt = detail
            end
        end
    end
    return receipt
end

local function EnemyLink(visitID, kind, ref, name)
    return RunLink(("sdrunenemy:%d:%s:%d"):format(visitID, kind, ref), name)
end

local function ReturnClaim(visit, returned, words, unit)
    local death = returned.death
    return Text.Narrative.Claim("encounter.ghost-return", "recorded-visit-return", returned.at, words, {
        { record = visit, collection = "deathLog", match = { guid = death.guid, time = death.time }, fields = { "deathID" } },
        { record = visit, collection = "spans", match = { from = returned.before.from }, fields = { "to", "ghost" } },
        { record = visit, collection = "spans", match = { from = returned.after.from }, fields = { "to" } },
    }, { visit = visit.id, returned = returned.at }, unit)
end

local function ClosingClaims(visit, sentence, words, full)
    local claims, unit = {}, {}
    if sentence.returned then claims[1] = ReturnClaim(visit, sentence.returned, words, unit) end
    local at
    for _, event in ipairs(sentence.group) do
        local claim = Text.EncounterClaim(visit, visit.pulls[event.ref], "success", words, "recorded-visit-victory", unit)
        if not claim then return end
        claims[#claims + 1], at = claim, event.at
    end
    if full then
        local fields = { "instanceID", "difficultyID", "wing", "bossTotal", "bossesKilled", "pulls" }
        if sentence.kind == "recordedFinale" then
            fields[#fields + 1], fields[#fields + 2] = "endedAt", "inferred"
        end
        claims[#claims + 1] = Text.Narrative.Claim("encounter.last-boss", "counted-visit-encounters", at, words, {
            { record = visit, fields = fields },
        }, { visit = visit.id }, unit)
    elseif not sentence.returned then
        claims[#claims + 1] = Text.Narrative.Claim("encounter.before-exit", "recorded-visit-exit", visit.endedAt, words, {
            { record = visit, fields = { "endedAt" } },
        }, { visit = visit.id }, unit)
    end
    return claims
end

local function WriteDungeonSentence(visit, facts, sentence)
    local kind = sentence.kind
    if kind == "return" then
        local words = DungeonWords.returnInside
        return words, { ReturnClaim(visit, sentence.returned, words) }
    end

    local words
    if sentence.group then
        local names = {}
        for _, event in ipairs(sentence.group) do
            if event.kind == "gear" then
                names[#names + 1] = RunLink("sditem:" .. event.ref, event.name)
            else
                names[#names + 1] = EnemyLink(visit.id, "pull", event.ref, event.name)
            end
        end
        words = ns.UI.Format.List(names)
    end
    local killer
    if sentence.death then
        local death = sentence.death
        local name = death.killer and Text.KillerName(death.killer)
        if name then
            killer = death.ref and EnemyLink(visit.id, "death", death.ref, name) or Text.Written(name)
        end
    end
    if kind == "gear" then return DungeonWords.equip(words) end
    if kind == "close" then
        words = DungeonWords.close(words, #sentence.group == 1, facts.full)
        return words, ClosingClaims(visit, sentence, words, facts.full)
    end
    if kind == "recordedFinale" then
        words = DungeonWords.close(words, true, true)
        return words, ClosingClaims(visit, sentence, words, true)
    end
    if kind == "returnBoss" then
        words = DungeonWords.returnBoss(words, sentence.last and facts.full)
        return words, ClosingClaims(visit, sentence, words, sentence.last and facts.full)
    end
    if kind == "afterBoss" then return DungeonWords.afterBoss(words, killer, sentence.shortly) end
    if kind == "firstBoss" then return DungeonWords.firstBoss(words) end
    if kind == "boss" then return DungeonWords.bosses(words) end
    if kind == "recordedBosses" or kind == "recordedProgress" then
        local place = sentence.place and ns.DungeonIn(visit.instanceID, sentence.place, "in")
        words = place and Fmt(L["%1$s fell %2$s.##dungeon"], words, place)
            or Fmt(kind == "recordedProgress" and L["I made it past %s.##dungeon"] or L["%s fell.##dungeon"], words)
        local claims, unit = {}, {}
        for _, event in ipairs(sentence.group) do
            claims[#claims + 1] = Text.EncounterClaim(visit, visit.pulls[event.ref], "success", words,
                "recorded-visit-victory", unit, event.at)
        end
        if place then
            claims[#claims + 1] = Text.Narrative.Claim("encounter.place", "recorded-instance-name", sentence.group[1].at,
                words, { { record = visit, fields = { "name", "instanceID" } } }, { visit = visit.id }, unit)
        end
        return words, claims
    end
    return DungeonWords.death(killer, sentence.shortly)
end

function Text.WriteDungeonScene(visit, title, facts, paragraphs)
    local written = {}
    for i, paragraph in ipairs(paragraphs) do
        local sentences = {}
        for _, sentence in ipairs(paragraph) do
            if sentence.kind == "opening" or sentence.kind == "recordedOpening" then
                sentences[#sentences + 1] = { write = function()
                    local words = DungeonWords.opening(visit, title)
                    if sentence.kind == "opening" then return words end
                    return words, { Text.Narrative.Claim("instance.visited", "recorded-instance-entry", visit.startedAt,
                        words, { { record = visit, fields = { "startedAt", "name", "instanceID", "instanceType" } } },
                        { visit = visit.id }) }
                end }
                local names = {}
                for j, name in ipairs(facts.names or {}) do names[j] = Text.Written(name) end
                if #names > 0 then
                    sentences[#sentences + 1] = { write = function()
                        local words = Fmt(L["I was in a group with %s."], ns.UI.Format.List(names))
                        if not facts.members then return words end
                        local sources = {}
                        for _, member in ipairs(facts.members) do
                            sources[#sources + 1] = { record = visit, collection = "members",
                                match = { guid = member.guid, joined = member.joined }, fields = { "first", "surname" } }
                        end
                        return words, { Text.Narrative.Claim("instance.entry-party", "recorded-visit-roster", visit.startedAt,
                            words, sources, { visit = visit.id }) }
                    end }
                end
            else
                sentences[#sentences + 1] = { write = function() return WriteDungeonSentence(visit, facts, sentence) end }
            end
        end
        written[i] = sentences
    end
    local lines, groups = Text.Narrative.Write(written)
    local claims = {}
    for i = 1, #lines do
        for _, claim in ipairs(groups[i] or {}) do claims[#claims + 1] = claim end
    end
    return table.concat(lines, "\n\n"), #claims > 0 and claims or nil
end
