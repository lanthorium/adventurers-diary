-- Quest recipients come from the confirmed hand-in. A trainer is credited
-- only when its requested service matches a subsequent learning receipt.
local _, ns = ...
local Creatures, Journey, History = ns.CreatureHistory, ns.Journey, ns.History
local L, Fmt = ns.L, ns.Fmt
local QUESTS, TRAINING = "questEpisodes", "npcTraining"
local LEARN_WINDOW, CLOSED_TAIL = 5, 2
local TRAINEE_BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player

Journey.RegisterList(TRAINING, { cap = 512 })

local function Text(value, limit)
    value = ns.Diary.Clean(ns.Plain(value), limit)
    if value ~= UNKNOWN and value ~= UNKNOWNOBJECT then return value end
end

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local trainer

local function Live()
    if ns.ownGUID and not ns.dbReadOnly then return Journey.Kept() end
end

local function ClearTrainer()
    trainer = nil
end

ns.RegisterStore("creature training interaction", ClearTrainer)

ns.On("TRAINER_SHOW", function()
    ClearTrainer()
    local j, guid = Live(), Read(UnitGUID, "npc")
    local npc = j and Creatures.FromUnit("npc", guid)
    if not npc then return end
    local pet = Enum and Enum.TrainerType and Enum.TrainerType.Pet
    if pet and Read(C_Trainer and C_Trainer.GetTrainerType) == pet then return end
    trainer = { journey = j, guid = guid, npcID = npc.npcID, name = npc.name, pending = {} }
end)

ns.On("TRAINER_CLOSED", function()
    if trainer and not trainer.closed then trainer.closed = ns.Now() end
end)

for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "GOSSIP_SHOW", "MERCHANT_SHOW", "QUEST_DETAIL", "QUEST_COMPLETE",
    "QUEST_PROGRESS", "PLAYER_LOGOUT" }) do
    ns.On(event, ClearTrainer)
end
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then ClearTrainer() end
end)

local function Timely(started, now, limit)
    return now >= started and now - started <= limit
end

local function Requested(index)
    index = ns.JourneyID(ns.Plain(index))
    if not index or not trainer or trainer.closed or Live() ~= trainer.journey
        or Read(UnitGUID, "npc") ~= trainer.guid or not GetTrainerServiceInfo then return end
    -- Forever's trainer lists availability in result two and a display
    -- suffix such as a spell rank in result five. Tooltip data supplies ID.
    local ok, name, category, _, _, suffix = pcall(GetTrainerServiceInfo, index)
    if not ok or ns.Plain(category) ~= "available" then return end
    name = Text(name, 180)
    local tip = Read(C_TooltipInfo and C_TooltipInfo.GetTrainerService, index)
    local spellID = type(tip) == "table" and ns.JourneyID(ns.Plain(tip.id))
    if not (name and spellID) then return end
    -- A known player spell cannot become newly learnt. Recipes may be
    -- absent from this API and are corroborated by their own event instead.
    if Read(C_SpellBook and C_SpellBook.IsSpellKnown, spellID, TRAINEE_BANK) == true then return end
    local now = ns.Now()
    for id, ticket in pairs(trainer.pending) do
        if not Timely(ticket.at, now, LEARN_WINDOW) then trainer.pending[id] = nil end
    end
    trainer.pending[spellID] = { at = now, name = name, rank = Text(suffix, 60), where = ns.Where() }
end

if hooksecurefunc and type(BuyTrainerService) == "function" then hooksecurefunc("BuyTrainerService", Requested) end

local function Learnt(id)
    id = ns.JourneyID(ns.Plain(id))
    local active = trainer
    local ticket = id and active and active.pending[id]
    if not ticket or Live() ~= active.journey then return end
    active.pending[id] = nil
    local now = ns.Now()
    if not Timely(ticket.at, now, LEARN_WINDOW) then return end
    if active.closed then
        local guid = Read(UnitGUID, "npc")
        if not Timely(active.closed, now, CLOSED_TAIL) or (guid and guid ~= active.guid) then return end
    elseif Read(UnitGUID, "npc") ~= active.guid then
        return
    end
    Journey.Append(active.journey, TRAINING, { kind = "training", t = now, spellID = id,
        title = ticket.name, rank = ticket.rank, npcID = active.npcID, name = active.name }, ticket.where)
    ns.Fire("SD_CREATURE_HISTORY_CHANGED", active.npcID)
end

local function Optional(event, callback)
    if not C_EventUtils or not C_EventUtils.IsEventValid or Read(C_EventUtils.IsEventValid, event) then
        ns.On(event, callback)
    end
end

Optional("LEARNED_SPELL_IN_SKILL_LINE", function(_, spellID, _, guildPerk)
    if ns.Plain(guildPerk) == false then Learnt(spellID) end
end)
Optional("NEW_RECIPE_LEARNED", function(_, recipeID) Learnt(recipeID) end)

local book, cache = nil, {}

local function Before(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.npcID ~= b.npcID then return a.npcID < b.npcID end
    if a.title ~= b.title then return a.title < b.title end
    return a.ref < b.ref
end

local function ReadMilestones(owner, j, checkpoint)
    local quests, lessons = Journey.List(j, QUESTS), Journey.List(j, TRAINING)
    local result = { all = {}, byNPC = {}, complete = true, journey = j,
        edit = Journey.readingRevision, revision = ns.HistoryRevisions.CreatureStatisticsRevision(owner) }
    local added, skip, accepted = {}, {}, {}

    local function Add(record, domain, ref)
        if not ref or record.hidden or record.custom or record.customOf or record.inserted
            or (record.me and record.me ~= owner) then return end
        local t, title = record.t, Text(record.title, 180)
        if type(t) ~= "number" or t < 0 or t >= math.huge then return end
        local kind, id, name, quest, spell, key, attempt
        if domain == QUESTS then
            quest = ns.JourneyID(record.questID)
            local cycle = ns.JourneyID(record.cycle)
            if not (quest and cycle) then return end
            attempt = ("q:%.0f:%.0f"):format(quest, cycle)
            if record.state == "accepted" then
                local prior = accepted[attempt]
                if prior == nil then accepted[attempt] = t elseif prior ~= t then accepted[attempt] = false end
                kind, id, name = "questAccepted", ns.JourneyID(record.giverNPCID), Text(record.giverName, 120)
            elseif record.state == "turnedIn" then
                kind, id, name = "questTurnIn", ns.JourneyID(record.handInNpcID), Text(record.handInNpcName, 120)
            else
                return
            end
            key = attempt .. ":" .. kind
        else
            if record.kind ~= "training" then return end
            kind, id, name = "training", ns.JourneyID(record.npcID), Text(record.name, 120)
            spell = ns.JourneyID(record.spellID)
            if not spell then return end
            local rank = Text(record.rank, 60)
            if rank then title = Fmt(L["%1$s (%2$s)"], title, rank) end
            key = ref
        end
        if not (id and name and title) or added[key] then return end
        added[key] = true
        local row = { kind = kind, title = title, npcID = id, npcName = name, t = t, ref = ref,
            questID = quest, spellID = spell, attempt = attempt }
        if kind == "questTurnIn" then
            row.delivery = ns.Quests.RecordedDelivery(owner, record)
            row.moneyReward, row.xpReward, row.acceptedAt = ns.JourneyID(record.moneyReward), ns.JourneyID(record.xpReward), record.acceptedAt
            for _, receipt in ipairs(record.itemRewards or {}) do
                local name = type(receipt.link) == "string" and Creatures.LootName(receipt.link)
                if name and ns.JourneyID(receipt.quantity) then
                    row.items = row.items or {}
                    row.items[#row.items + 1] = { name = name, quantity = receipt.quantity, quality = ns.Timeline.Quality(receipt.link) }
                end
            end
        end
        local rows = result.byNPC[id] or {}
        rows[#rows + 1], result.byNPC[id] = row, rows
        result.all[#result.all + 1] = row
    end

    local function Collect(domain, live)
        for _, record in ipairs(live) do
            if checkpoint then checkpoint() end
            local ref = History.Ref(record, domain)
            if ref then
                skip[ref] = true
                if not History.IsErased(owner, ref) then Add(record, domain, ref) end
            end
        end
        local rows, complete = History.RetainedDomain(owner, domain, { skip = skip, checkpoint = checkpoint })
        result.complete = result.complete and complete
        for _, row in ipairs(rows) do
            if checkpoint then checkpoint() end
            Add(row.record, domain, row.ref)
        end
    end
    Collect(QUESTS, quests)
    Collect(TRAINING, lessons)

    for _, row in ipairs(result.all) do
        local start = row.attempt and accepted[row.attempt]
        if row.kind == "questTurnIn" and start and start == row.acceptedAt and start < row.t then row.elapsed = row.t - start end
    end

    table.sort(result.all, Before)
    for _, rows in pairs(result.byNPC) do table.sort(rows, Before) end
    if not result.complete then result.retryAt = ns.Now() + 2 end
    return result
end

function Creatures.HandInMemory(row)
    if row.delivery then return Fmt(L["I brought them %s."], ns.Quests.DeliveryObject(row.delivery)) end
    local title = ns.UI.JourneyText.Written(row.title)
    if row.elapsed and row.elapsed >= 14 * ns.DAY then
        return Fmt(L["I handed in “%s” to them weeks after taking it on."], title)
    elseif row.elapsed and row.elapsed >= 2 * ns.DAY then
        return Fmt(L["I handed in “%s” to them days after taking it on."], title)
    end
    return Fmt(L["I turned in “%s” to them."], title)
end

function Creatures.NPCQuestInsights(owner, id, checkpoint, milestones)
    milestones = milestones or Creatures.NPCMilestones(owner, id, checkpoint)
    local summary = { accepted = 0, turnedIn = 0, sections = {} }
    for _, row in ipairs(milestones) do
        if checkpoint then checkpoint() end
        if row.kind == "questAccepted" then
            summary.accepted = summary.accepted + 1
        elseif row.kind == "questTurnIn" then
            summary.turnedIn = summary.turnedIn + 1
            if row.elapsed and (not summary.longest or row.elapsed > summary.longest.elapsed) then summary.longest = row end
            if row.moneyReward and (not summary.topCoin or row.moneyReward > summary.topCoin.moneyReward) then summary.topCoin = row end
            if row.xpReward and (not summary.topXP or row.xpReward > summary.topXP.xpReward) then summary.topXP = row end
            for _, item in ipairs(row.items or {}) do
                if item.quality and (not summary.topItem or item.quality > summary.topItem.quality) then
                    summary.topItem = { name = item.name, quality = item.quality, quest = row.title }
                end
            end
        end
    end
    if summary.accepted + summary.turnedIn == 0 then return summary end
    local Format, Text = ns.UI.Format, ns.UI.JourneyText
    local rows = {
        { key = "accepted", title = ns.Plural(summary.accepted, L["%d quest accepted|%d quests accepted##plural"]) },
        { key = "returned", title = ns.Plural(summary.turnedIn, L["%d quest turned in|%d quests turned in##plural"]) },
    }
    local longest = summary.longest
    if longest then
        local quest, elapsed = Text.Written(longest.title), Text.Spoken(longest.elapsed)
        rows[#rows + 1] = { key = "longest", title = L["Longest time to hand-in"],
            detail = Fmt(L["“%1$s” took %2$s from acceptance to hand-in."], quest, elapsed) }
        if longest.elapsed >= 2 * ns.DAY then
            summary.line = Creatures.HandInMemory(longest)
        end
    end
    if summary.topCoin then
        rows[#rows + 1] = { key = "coin", title = L["Largest coin reward"],
            detail = Fmt(L["%1$s from “%2$s”"], Format.Money(summary.topCoin.moneyReward), Text.Written(summary.topCoin.title)) }
    end
    if summary.topXP then
        rows[#rows + 1] = { key = "xp", title = L["Largest experience reward"],
            detail = Fmt(L["%1$d XP from “%2$s”"], summary.topXP.xpReward, Text.Written(summary.topXP.title)) }
    end
    if summary.topItem then
        local item, quest = Text.Written(summary.topItem.name), Text.Written(summary.topItem.quest)
        rows[#rows + 1] = { key = "item", title = L["Rarest recorded item reward"],
            detail = Fmt(L["%1$s from “%2$s”"], item, quest) }
        if not summary.line and summary.topItem.quality >= 3 then
            summary.line = Fmt(L["I received %1$s from them for “%2$s”."], item, quest)
        end
    end
    summary.sections[1] = { key = "npc-quests", title = L["Quest records"], rows = rows }
    return summary
end

-- Milestones are grouped once per book revision. Legacy archived hand-ins
-- can lack a creature posting, but the hand-in payload names its recipient.
-- Callers treat these detached reading rows as read-only.
function Creatures.NPCMilestones(owner, id, checkpoint)
    if not (ns.history and not ns.dbReadOnly and ns.SafeGUID(owner)) then return {}, false end
    if id ~= nil and not ns.JourneyID(id) then return {}, true end
    if book ~= ns.history then book, cache = ns.history, {} end
    local j, result = Journey.For(owner), cache[owner]
    local revision = ns.HistoryRevisions.CreatureStatisticsRevision(owner)
    if not result or result.journey ~= j or result.edit ~= Journey.readingRevision or result.revision ~= revision
        or (result.retryAt and ns.Now() >= result.retryAt) then
        local current = cache
        result = ReadMilestones(owner, j, checkpoint)
        if cache == current and revision == ns.HistoryRevisions.CreatureStatisticsRevision(owner) then cache[owner] = result end
    end
    return id and (result.byNPC[id] or {}) or result.all, result.complete
end
