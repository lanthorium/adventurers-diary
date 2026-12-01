-- Disposable proof corpus. UTC dates deliberately differ from the in-game
-- diary boundary. Source fixtures are replayed through the real addon in the
-- mock, then projected onto independent proof dates without changing order.
local Corpus = {}

local DAY = 86400
local NOVEMBER = 1793491200 -- 2026-11-01T00:00:00Z
local BOOK, OWNER = "diary", "Aster"
local shapes = { main = true, thin = true, ["no-notes"] = true, ["low-novelty"] = true }

local function Midnight(day)
    return NOVEMBER + (day - 1) * DAY
end

local function Time(day, hour, minute, second)
    return Midnight(day) + (hour or 12) * 3600 + (minute or 0) * 60 + (second or 0)
end

local function ScopedMock(root)
    local mock = dofile(root .. "/tests/wowmock.lua")
    local loadAddon, ns = mock.LoadAddon
    function mock.LoadAddon(addonRoot)
        ns = loadAddon(addonRoot)
        DEFAULT_CHAT_FRAME = setmetatable({ AddMessage = function() end }, { __index = DEFAULT_CHAT_FRAME })
        return ns
    end
    return mock, function() return assert(ns) end
end

local function Ref(label, kind, id)
    return id and label .. ":" .. kind .. ":" .. id
end

local function Location(record)
    if record.subZone and record.subZone ~= "" then return record.subZone end
    if record.zone and record.zone ~= "" then return record.zone end
end

local function Quest(label, row)
    if not row.title or not ({ accepted = true, progress = true, objectivesMet = true,
        turnedIn = true, failed = true })[row.state] then return end
    local objective = row.objective or (row.objectives and #row.objectives == 1 and row.objectives[1])
    local have = objective and (objective.to or objective.have)
    local remaining = have and objective.need and objective.need - have or nil
    return {
        id = Ref(label, "quest", row.diaryRecordID), kind = "quest", cycle = Ref(label, "cycle", row.cycle),
        title = row.title, state = row.state, encounter = Ref(label, "encounter", row.encounter),
        place = Location(row), remaining = remaining,
    }
end

local function AdaptFixtures(root, addonRoot, put)
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local mock, loaded = ScopedMock(root)
    local traceFile = "Dev/Replay/Examples/QuestOuting.sdr"
    local trace = Trace.Read(root .. "/" .. traceFile)
    local replay = Replay.Run(trace, addonRoot, root, mock)

    local function Emit(day, sourceStart, fixture, fields, originalAt, observedAt)
        assert(fields.id and originalAt, "fixture fact needs a source record and timestamp")
        fields.origin = { fixture = fixture, record = fields.id, at = originalAt,
            observedAt = observedAt }
        local t = Time(day) + originalAt - sourceStart
        local delivery = observedAt and Time(day) + observedAt - sourceStart or t
        put(t, fields, delivery)
    end

    local function EmitFight(day, label, start, fixture, fight)
        local began, ended = fight.started or fight.t, fight.ended
        if type(began) ~= "number" or type(ended) ~= "number" or ended <= began then return end
        local id = Ref(label, "encounter", fight.diaryRecordID)
        if id then
            Emit(day, start, fixture, { id = id, kind = "encounter", ended = Time(day) + ended - start }, began, ended)
        end
    end

    for _, row in ipairs(replay.quests) do
        local fields = Quest("quest-outing", row)
        if fields then Emit(1, trace.epoch, traceFile, fields, row.t) end
    end
    local ns = loaded()
    for _, fight in ipairs(ns.Journey.Mine().combatEncounters or {}) do
        EmitFight(1, "quest-outing", trace.epoch, traceFile, fight)
    end
    for _, row in ipairs(ns.Journey.DeathHistory(ns.ownGUID)) do
        Emit(1, trace.epoch, traceFile, {
            id = Ref("quest-outing", "death", row.id), kind = "death",
            encounter = Ref("quest-outing", "encounter", row.encounterID),
            foe = row.name, place = Location(row),
        }, row.t)
    end

    local wetlandsFile = "tests/fixtures/WetlandsCopy.lua"
    local Wetlands = dofile(root .. "/" .. wetlandsFile)
    local variants = {
        "inCombat", "lateObjective", "noHandIn", "lateNoHandIn",
    }
    for index, label in ipairs(variants) do
        local day = index + 1
        local result = Wetlands.Run(mock, addonRoot, root, label)
        ns = loaded()
        local journey = assert(ns.Journey.Mine())
        local function Name(guid)
            if guid == ns.ownGUID then return OWNER end
            return guid and ns.Characters.FullName(guid) or nil
        end
        local function Add(fields, at, observedAt)
            Emit(day, result.start, wetlandsFile .. "#" .. label, fields, at, observedAt)
        end
        for _, row in ipairs(journey.questEpisodes or {}) do
            local fields = Quest(label, row)
            if fields then Add(fields, row.t) end
        end
        for _, fight in ipairs(result.observations.fights) do
            EmitFight(day, label, result.start, wetlandsFile .. "#" .. label, fight)
            for seq, aid in ipairs(fight.aids or {}) do
                if aid.action == "kill" and aid.name then
                    -- The capture stores owner kills with a nil actor field.
                    -- A named non-owner still needs a resolvable actor identity.
                    local actor = not aid.actor and OWNER or Name(aid.actor)
                    local recipient = Name(aid.recipient)
                    if actor and recipient then
                        Add({
                            id = Ref(label, "encounter-aid", fight.diaryRecordID .. ":" .. seq),
                            encounter = Ref(label, "encounter", fight.diaryRecordID), kind = "deed",
                            actor = actor, recipient = recipient, action = "kill", target = aid.name,
                            place = Location(fight), routine = not aid.actor or nil,
                        }, (assert(aid.at, "kill evidence has no action timestamp")))
                    end
                end
            end
        end
        local participants = {}
        for guid in pairs(ns.history.interactions) do participants[#participants + 1] = guid end
        table.sort(participants)
        for _, guid in ipairs(participants) do
            local person = Name(guid)
            for sequence, row in ipairs(ns.Interactions.For(guid) or {}) do
                local id = Ref(label, "interaction", guid .. ":" .. sequence)
                local context = row.context or {}
                if person and row.me == ns.ownGUID and row.type == "group_join" then
                    Add({ id = id, kind = "group", person = person, place = Location(row) }, row.time)
                elseif person and row.me == ns.ownGUID and row.type == result.observations.witnessAid
                    and context.action == "kill" and context.name and context.actionAt then
                    -- Witnesses.AID records the named character acting toward
                    -- a foe targeting the owner. The row is saved on fight end.
                    Add({ id = id, kind = "deed", actor = person, recipient = OWNER,
                        action = "kill", target = context.name, encounter = Ref(label, "encounter", context.encounter),
                        place = context.subZone or Location(row), routine = true }, context.actionAt, row.time)
                end
            end
        end
    end
    mock.Reset()
end

function Corpus.Build(root, shape, addonRoot)
    shape = shape or "main"
    assert(shapes[shape], "unknown corpus shape: " .. tostring(shape))
    local commands = {}
    local function Command(op, at, fields)
        local command = fields or {}
        command.op, command.at, command.order = op, at, #commands + 1
        commands[#commands + 1] = command
    end
    local function Track(day, owner)
        Command("track", Midnight(day), { book = BOOK, owner = owner or OWNER,
            day = os.date("!%Y-%m-%d", Midnight(day)) })
    end
    local function Supply(at, fields, delivery, operation)
        fields.book, fields.owner, fields.at = BOOK, fields.owner or OWNER, at
        if shape == "thin" then
            if fields.kind == "quest" then fields.encounter, fields.remaining = nil, nil end
            if fields.kind == "trade" then fields.instance = nil end
            if fields.kind == "companion" and fields.action == "fought" then return end
            if fields.kind == "resurrection" and fields.recovered then fields.actor = nil end
            if fields.kind == "expedition" then fields.participants = nil end
        end
        Command(operation or "fact", delivery or at, { fact = fields })
    end
    local function Fact(day, minute, id, kind, fields, delivery)
        fields.id, fields.kind = id, kind
        Supply(Time(day, 12, minute), fields, delivery)
    end
    local function Note(day, hour, minute, id, anchor, wording, delivery)
        if shape == "no-notes" then return end
        local at = Time(day, hour, minute)
        Command("note", delivery or at,
            { note = { id = id, book = BOOK, owner = OWNER, anchor = anchor, at = at, text = wording } })
    end
    local function History(day, minute, perspective, subject)
        Command("history", Time(day, 15, minute), { request = { book = BOOK, owner = OWNER,
            perspective = perspective, subject = subject } })
    end
    local function Fire(day, id, place, at)
        Supply(at or Time(day), { id = id, kind = "fire", place = place })
    end

    for day = 1, 30 do Track(day) end
    Track(24, "Wren")
    AdaptFixtures(root, addonRoot or root, Supply)

    -- The field-work thread resumes after independent acts and an anchored note.
    local survey = { cycle = "reed-survey-first", title = "Surveying the Reed Beds", place = "Fenwatch" }
    local function Survey(day, minute, id, state)
        Fact(day, minute, id, "quest",
            { cycle = survey.cycle, title = survey.title, place = survey.place, state = state })
    end
    Survey(6, 1, "reed-start", "accepted")
    Survey(6, 6, "reed-progress", "progress")
    Fact(6, 12, "potions-trade", "trade", { person = "Sela Finch", item = "Healing Potion",
        quantity = 2, direction = "received", place = "Fenwatch" })
    Note(6, 12, 13, "trade-note", "potions-trade", "Keep one for the walk back. | Ink ran here.")
    Fact(6, 17, "duel-lost", "duel", { person = "Tobin Pike", outcome = "lost", place = "Fenwatch" })
    Fact(6, 22, "duel-won", "duel", { person = "Tobin Pike", outcome = "won", place = "Fenwatch" })
    Survey(6, 30, "reed-finished", "objectivesMet")
    Survey(6, 42, "reed-hand-in", "turnedIn")

    Fact(7, 1, "fork-quest-start", "quest", { cycle = "fork-scout", title = "The South Fork", state = "accepted" })
    Fact(7, 2, "fork-kit-start", "quest", { cycle = "fork-kit", title = "Gather the Kits", state = "accepted" })
    Fact(7, 14, "fork-quest-done", "quest", { cycle = "fork-scout", title = "The South Fork",
        state = "objectivesMet", encounter = "fork-fight", place = "South Fork" })
    Fact(7, 14, "fork-pet", "companion", { subject = "spark", name = "Spark",
        action = "fought", encounter = "fork-fight", place = "South Fork" })
    Fact(7, 15, "fork-death", "death", { encounter = "fork-fight", foe = "Marsh Lurker", place = "South Fork" })
    Fact(7, 15, "fork-incomplete", "quest", { cycle = "fork-kit", title = "Gather the Kits",
        state = "progress", remaining = 1, encounter = "fork-fight", atDeath = "fork-death" })
    local function Recovery(actor, operation, delivery)
        Supply(Time(7, 12, 16), { id = "fork-recovery", kind = "resurrection",
            death = "fork-death", actor = actor, recovered = true }, delivery, operation)
    end
    Recovery("Mira Reed")
    Note(7, 12, 19, "recovery-note", "fork-recovery", "Mira had good timing.")
    Fact(7, 34, "fork-turn-in", "quest", { cycle = "fork-scout", title = "The South Fork", state = "turnedIn" })

    Fact(8, 10, "first-attempt", "expedition", { attempt = "warden-first", title = "The Fen Warden",
        outcome = "failed", participants = { "Mira Reed" }, place = "Flooded Vault" })
    History(8, 10, "person", "Mira Reed")
    History(8, 11, "person", "Nera Vale") -- a request for a subject without qualifying history yet
    Fact(9, 18, "second-attempt", "expedition", { attempt = "warden-second", title = "The Fen Warden",
        outcome = "won", participants = { "Nera Vale" }, place = "Flooded Vault" })
    Recovery("Nera Vale", "correct", Time(9, 13))

    Fact(10, 2, "pouch-craft", "item", { instance = "my-linen-pouch", item = "Linen Pouch",
        action = "made", profession = "Tailoring", place = "Fenwatch" })
    Fact(10, 3, "pouch-equip", "item", { instance = "my-linen-pouch", item = "Linen Pouch",
        action = "equipped", place = "Fenwatch" })
    Fact(11, 3, "plain-pouch-trade", "trade", { person = "Ari Moss", item = "Linen Pouch",
        direction = "received", place = "Salt Quay" })
    if shape ~= "low-novelty" then
        Fact(11, 9, "exact-pouch-trade", "trade", { person = "Sela Finch", item = "Linen Pouch",
            instance = "my-linen-pouch", direction = "gave", place = "Salt Quay" })
    end
    Fact(12, 5, "spark-named", "companion", { subject = "spark", name = "Spark", action = "named", place = "Fenwatch" })
    Fact(12, 20, "quiet-fish", "fishing", { fish = "Longjaw Mud Snapper", count = 3, place = "Salt Quay" })
    Fact(13, 2, "flag-return", "flag", { match = "gulch-01", action = "returned", place = "Warsong Gulch" })
    Fact(13, 15, "gulch-loss", "match", { match = "gulch-01", outcome = "lost", place = "Warsong Gulch" })
    Fact(13, 45, "late-fish", "fishing", { fish = "Oily Blackmouth", count = 2, place = "Salt Quay" })
    Note(13, 12, 49, "fish-note", "late-fish", "Mend the torn net.")

    Fire(14, "pre-update-fire", "Fenwatch")
    local priorPage = { book = BOOK, owner = OWNER, perspective = "dated", day = "2026-11-14" }
    Command("reread", Time(15, 7, 59), { request = priorPage })
    Command("update", Time(15, 8))
    Command("reread", Time(15, 8, 1), { request = priorPage })
    Fire(15, "post-update-fire", "Fenwatch")
    Fact(16, 12, "one-more-sighting", "sighting", { person = "Ari Moss", place = "Salt Quay" })
    Fact(16, 13, "another-sighting", "sighting", { person = "Fenn Sedge", place = "Salt Quay" })
    -- Day 17 intentionally has no deliveries.
    Fact(18, 4, "empty-shore", "sighting", { person = "Fenn Sedge", place = "Salt Quay" })
    Note(18, 12, 5, "note-only", "empty-shore", "The fog stayed low all morning.")
    local function Rematch()
        Fact(19, 8, "duplicate-duel", "duel", { person = "Tobin Pike", outcome = "lost", place = "Fenwatch" })
    end
    Rematch()
    Rematch() -- exact repeated ingestion of the same confirmed action

    -- The previous day is still open when the delayed observation is received.
    Fire(20, "overnight-fire", "Fenwatch", Time(20, 23, 54))
    Command("offline", Time(20, 23, 58))
    Supply(Time(20, 23, 57), { id = "overnight-catch", kind = "fishing", fish = "Oily Blackmouth",
        count = 1, place = "Salt Quay" }, Time(21, 0, 4))
    Note(21, 0, 4, "overnight-note", "overnight-fire", "Save the dry kindling.")
    Command("online", Time(21, 0, 4))
    Fact(21, 6, "moor-group", "group", { person = "Bram Ash", place = "Fenwatch" })
    -- Two acceptances with the same title establish independent cycles.
    Fact(22, 0, "marsh-first", "quest", { cycle = "marsh-1", title = "Marsh Lanterns", state = "accepted" })
    Fact(22, 15, "marsh-progress", "quest", { cycle = "marsh-1", title = "Marsh Lanterns", state = "progress" })
    Fact(23, 0, "marsh-second", "quest", { cycle = "marsh-2", title = "Marsh Lanterns", state = "accepted" })
    Fact(23, 20, "marsh-close", "quest", { cycle = "marsh-2", title = "Marsh Lanterns", state = "turnedIn" })
    Fact(24, 15, "other-owner-trade", "trade", { owner = "Wren", person = "Mira Reed",
        item = "Moonsteel Buckler", direction = "received", place = "Salt Quay" })
    Fire(24, "owner-fire", "Fenwatch")
    Fact(25, 25, "shore-catch", "fishing", { fish = "Longjaw Mud Snapper", count = 4, place = "Salt Quay" })
    Fact(26, 10, "glass-escort-fails", "quest", { cycle = "glass-road", title = "Escort the Glassmaker",
        state = "failed", place = "Salt Quay" })

    Fire(27, "routine-27", "Fenwatch")
    Fire(28, "routine-28", "Fenwatch")
    if shape == "low-novelty" then
        -- Repeat ordinary play without removing the control fixtures,
        -- publication commands or the small number of distinctive moments.
        for _, day in ipairs({ 9, 10, 11, 12, 13, 16, 19, 21, 23, 25, 26 }) do
            Fire(day, "routine-" .. day, "Fenwatch")
        end
    end
    History(28, 0, "person", "Nera Vale")
    History(28, 1, "item", "my-linen-pouch")
    History(28, 2, "quest", "reed-survey-first")
    History(28, 3, "companion", "spark")
    History(28, 4, "profession", "Tailoring")
    History(28, 5, "place", "Flooded Vault")
    History(28, 6, "memoir")

    Fire(29, "staged-day-fire", "Fenwatch")
    Command("reread", Time(29, 12, 45), { request = { book = BOOK, owner = OWNER,
        perspective = "person", subject = "Ari Moss" } })
    Command("stage", Time(29, 13))
    Command("delete", Time(29, 13, 1), { id = "pouch-equip", book = BOOK, owner = OWNER })
    Fact(29, 12, "rewrite-live-tail", "trade", { person = "Bram Ash", item = "Copper Axe",
        direction = "received", place = "Fenwatch" }, Time(29, 13, 2))
    Command("commit", Time(29, 13, 3))
    Fire(30, "last-fire", "Fenwatch")
    Command("tick", Midnight(31) + 121)

    table.sort(commands, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)
    for _, command in ipairs(commands) do command.order = nil end
    return { name = "local-30-day-" .. shape, commands = commands, shape = shape }
end

return Corpus
