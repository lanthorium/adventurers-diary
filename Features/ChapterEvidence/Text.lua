-- Details offered here can also support a quest or a journey assembled
-- elsewhere. A party log sample belongs with a verified own quest step.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

function Text.QuestCompanySource(record)
    return { record = record, fields = { "kind", "me", "guid", "questID", "cycle", "t", "state",
        "nearby", "mapID", "step", "actionAt" } }
end

local function QuestSource(record)
    return { record = record, fields = { "questID", "cycle", "t", "state", "mapID", "title" } }
end

local function AddQuestPartyReunion(entry, step, company, proof, name, story, add)
    local at = proof.joined.time
    if at < (entry.from or 0) then return end
    local words = Fmt(L["I grouped with %s again."], Text.Written(name))
    local partyFields = { "me", "time", "type", "context.observed", "context.party", "context.raid" }
    local sources = {
        { record = proof.earlierJoin, fields = partyFields },
        { record = proof.left, fields = { "me", "time", "type", "context.observed", "context.partyRemaining" } },
        { record = proof.joined, fields = partyFields },
        Text.QuestCompanySource(proof.company), Text.QuestCompanySource(company),
        QuestSource(proof.step), QuestSource(step),
    }
    add(Text.Story({ id = "quest-party-reunion:" .. proof.joined.diaryRecordID,
        at = at, title = Text.Written(step.title), priority = 58, person = company.guid, records = { proof.joined },
        text = words, followsStory = story, separateFromArrival = true,
        claims = { Text.Narrative.Claim("party.reunited", "recorded-quest-party-reunion", at,
            words, sources, { companion = company.guid }) } }))
end

function Text.PartyQuestCompany(entry, journey, step)
    if entry.kind ~= "day" or not step.title or not step.diaryRecordID
        or not (step.state == "progress" or step.state == "objectivesMet") then return end
    local owner = entry.me or ns.ownGUID
    local people = {}
    for _, rec in ipairs(entry.chapterEvidence or {}) do
        local work = rec.kind == "partyQuestWork" and rec.step == step.diaryRecordID
        if work or ns.Journey.PartyQuestHeldAt(rec, step, owner) then
            local join = not work and ns.ChapterEvidence.QuestPartyJoin(owner, rec)
            if (work or join and join.time >= (entry.from or 0))
                and ns.ChapterEvidence.QuestWorkStep(journey, owner, rec) == step then
                local name = ns.Characters.FullName(rec.guid)
                if name and (work or not people[rec.guid]) then
                    people[rec.guid] = { rec = rec, name = name, joined = join or nil }
                end
            end
        end
    end
    return next(people) and people or nil
end

local function PartyWork(entry, journey, add)
    if entry.kind ~= "day" then return end
    local owner = entry.me or ns.ownGUID
    local told = {}
    for _, step in ipairs(entry.questEpisodes or {}) do
        local company = Text.PartyQuestCompany(entry, journey, step)
        if company then
            local guids = {}
            for guid in pairs(company) do guids[#guids + 1] = guid end
            table.sort(guids)
            local title = Text.Written(step.title)
            for _, guid in ipairs(guids) do
                local actor = company[guid]
                local rec, name = actor.rec, Text.Written(actor.name)
                -- A companion needs one introduction per quest and party.
                -- Use the named kill when both signals attest the same step.
                local party = actor.joined or ns.ChapterEvidence.QuestPartyJoin(owner, rec)
                local visit = party and party.diaryRecordID or step.diaryRecordID
                local key = ("%d:%d:%s:%d"):format(step.questID, step.cycle, guid, visit)
                if not told[key] then
                    told[key] = true
                    local story = "quest-party-work:" .. rec.diaryRecordID
                    local helped = rec.kind == "partyQuestWork"
                    local at = helped and rec.actionAt or step.t
                    local words = helped and Fmt(L["%1$s helped me with “%2$s”."], name, title)
                        or Fmt(L["I was on “%1$s” with %2$s."], title, name)
                    local sources = { QuestSource(step), Text.QuestCompanySource(rec) }
                    local predicate = helped and "quest.party-help" or "quest.same-quest"
                    local form = helped and "observed-party-objective-credit" or "observed-party-quest-log"
                    local synced = Text.PartyQuestObjectiveReports(entry, step)
                    if not synced then
                        add(Text.Story({ id = story, at = at, title = title, priority = 57, text = words,
                            person = guid, records = { rec }, evidence = { step },
                            claims = { Text.Narrative.Claim(predicate, form, at, words, sources,
                                { quest = step.questID, cycle = step.cycle }) } }))
                    end
                    local reunion = ns.ChapterEvidence.QuestPartyReunion(journey, owner, rec, step)
                    if reunion then AddQuestPartyReunion(entry, step, rec, reunion, actor.name, story, add) end
                end
            end
        end
    end
end

function Text.QuestRegroup(entry, record, candidate)
    local matches, time = {}, nil
    for _, rec in ipairs(entry.chapterEvidence or {}) do
        if rec.kind == "questRegroup" and rec.questID == record.questID and rec.cycle == record.cycle
            and rec.t == record.t and rec.mapID == record.mapID and type(rec.returnedAt) == "number"
            and rec.returnedAt >= (entry.from or 0) and ns.Characters.FullName(rec.guid) then
            if not time or rec.returnedAt > time then matches, time = {}, rec.returnedAt end
            if rec.returnedAt == time then matches[#matches + 1] = rec end
        end
    end
    if #matches == 0 then return end
    table.sort(matches, function(a, b) return a.guid < b.guid end)
    local names, people, sources = {}, {}, {}
    for _, rec in ipairs(matches) do
        names[#names + 1] = Text.Written(ns.Characters.FullName(rec.guid))
        people[#people + 1] = rec.guid
        sources[#sources + 1] = { record = rec,
            fields = { "guid", "questID", "cycle", "t", "firstAt", "awayAt", "returnedAt", "mapID", "subZone" } }
    end
    local company = ns.UI.Format.List(names, Text.PEOPLE)
    local place = Text.Narrative.Place(matches[1])
    local words = place and Fmt(L["I doubled back and found %1$s %2$s.##zone"], company, place)
        or Fmt(L["I doubled back and found %s again."], company)
    candidate.automatic, candidate.priority = true, math.max(candidate.priority, 50)
    candidate.extraStory = Text.Story({ text = words, title = candidate.title, at = time, records = matches,
        people = people, priority = 55, followsStory = candidate.id, separateFromArrival = true,
        claims = { Text.Narrative.Claim("party.regrouped", "observed-return", time, words, sources) } })
end

local function ReportSource(rec)
    return { record = rec, fields = { "guid", "questID", "cycle", "title", "t", "nearby", "joint", "mapID", "peerAt" } }
end

function Text.PartyQuestObjectiveReports(entry, record)
    if record.state ~= "objectivesMet" or not record.title or not record.cycle or not record.mapID
        or record.custom or record.customOf or record.inserted then return end
    local reports, seen = {}, {}
    for _, rec in ipairs(entry.chapterEvidence or {}) do
        if ns.ChapterEvidence.MatchesQuestObjective(entry.me, rec, record)
            and not seen[rec.guid] and ns.Characters.FullName(rec.guid) then
            reports[#reports + 1], seen[rec.guid] = rec, true
        end
    end
    if #reports == 0 then return end
    table.sort(reports, function(a, b) return a.guid < b.guid end)
    return reports
end

function Text.PartyQuestObjectives(entry, record)
    local reports = Text.PartyQuestObjectiveReports(entry, record)
    if not reports then return end
    local people, names, sources = {}, {}, {
        { record = record, fields = { "questID", "cycle", "title", "t", "state", "mapID" } },
    }
    for _, rec in ipairs(reports) do
        people[#people + 1] = rec.guid
        names[#names + 1] = Text.Written(ns.Characters.FullName(rec.guid))
        sources[#sources + 1] = ReportSource(rec)
    end
    local title = Text.Written(record.title)
    local words = #names == 1 and Fmt(L["%1$s and I both finished our objectives for “%2$s”."], names[1], title)
        or Fmt(L["I finished my objectives for “%1$s” and so did %2$s."], title, ns.UI.Format.List(names))
    return { text = words, records = reports, people = people,
        claims = { Text.Narrative.Claim("quest.shared-objectives", "matched-party-objectives",
            record.t, words, sources, { quest = record.questID, cycle = record.cycle }) } }
end

function Text.PartyQuestHandIns(entry, record, candidate, accepted, acceptance)
    local quest = candidate.quest
    if quest.finale then return end
    local reports = {}
    for _, rec in ipairs(entry.chapterEvidence or {}) do
        if rec.kind == "partyQuestHandIn" and rec.joint and rec.nearby
            and rec.questID == record.questID and rec.cycle == record.cycle
            and rec.t == record.t and rec.mapID == record.mapID and ns.Characters.FullName(rec.guid) then
            reports[#reports + 1] = rec
        end
    end
    if #reports == 0 then return end
    table.sort(reports, function(a, b) return a.guid < b.guid end)
    local names, people, actors = {}, {}, candidate.actors or {}
    local sources = { { record = record, fields = { "questID", "cycle", "state", "title", "t", "mapID" } } }
    local function Detail(words, claim)
        candidate.sources, candidate.sourceClaims = candidate.sources or {}, candidate.sourceClaims or {}
        candidate.sources[#candidate.sources + 1] = words
        if claim then candidate.sourceClaims[#candidate.sources] = { claim } end
    end
    for _, rec in ipairs(reports) do
        local name = Text.Written(ns.Characters.FullName(rec.guid))
        names[#names + 1], people[#people + 1], actors[rec.guid] = name, rec.guid, true
        sources[#sources + 1] = ReportSource(rec)
        candidate.records[#candidate.records + 1] = rec
    end
    if accepted and (not candidate.sources or candidate.sources[1] ~= accepted) then Detail(accepted, acceptance) end
    if quest.startedEarlier then
        local start = quest.startedEarlier
        local words = ns.DayStart(start.t) == ns.DayStart(record.t) and L["I’d taken it on earlier that day."]
            or Fmt(L["I’d taken it on %s."], ns.UI.Format.DayMonth(start.t, record.t))
        Detail(words, Text.Narrative.Claim("quest.accepted", "recorded-quest-acceptance", start.t,
            words, { { record = start, fields = { "questID", "cycle", "state", "t" } } },
            { quest = record.questID, cycle = record.cycle }))
    elseif quest.earlierStep then
        local words = ns.StoryChapters.EarlierHandIn(quest.earlierStep, record)
        if words then Detail(words) end
    end
    local words = #names == 1 and Fmt(L["%1$s and I handed in “%2$s”."], names[1], candidate.title)
        or Fmt(L["I handed in “%1$s” with %2$s."], candidate.title, ns.UI.Format.List(names, Text.PEOPLE))
    candidate.text = words
    candidate.claims = { Text.Narrative.Claim("quest.shared-hand-in", "matched-party-hand-ins",
        record.t, words, sources, { quest = record.questID, cycle = record.cycle }) }
    candidate.people, candidate.actors = people, actors
    candidate.automatic, candidate.detailsOnly, candidate.priority = true, nil, math.max(candidate.priority, 57)
    candidate.separateFromArrival = true
    candidate.join, candidate.compose, candidate.routineTurnIn, candidate.supporting = nil, nil, nil, nil
    quest.afterProgress, quest.handIn = nil, nil
end

local function Describe(rec, entry)
    if rec.kind == "dialogue" and rec.title then
        for _, step in ipairs(entry.questEpisodes or {}) do
            if step.questID == rec.questID and step.state == "accepted"
                and step.t >= rec.t and step.t - rec.t <= 5 * 60 then return end
        end
        local title = Text.Written(rec.title)
        if rec.giver then
            return Fmt(L["%1$s told me about “%2$s”."], Text.Written(rec.giver), title), title
        end
        return Fmt(L["I opened the description of “%s”."], title), title
    end
    local fullName = rec.guid and ns.Characters.FullName(rec.guid)
    if not fullName then return end
    local name = Text.Written(fullName)
    if rec.kind == "invite" and (rec.friend or ns.Diary.IsDiary(rec.guid)) then
        return Fmt(L["%s invited me to a party."], name), name
    end
    if rec.kind == "partyQuest" and rec.state == "acceptedShare" and rec.title then
        local title = Text.Written(rec.title)
        return Fmt(L["%1$s accepted “%2$s” after I shared it."], name, title), title
    end
end

local function SameRecipient(a, b)
    return a.sharedQuest and b.sharedQuest and a.person == b.person and a.sharedQuest ~= b.sharedQuest
        and not (a.manuallyChosen or b.manuallyChosen or a.authored or b.authored
            or ns.JournalMemories.GetEncounterNote(ns.ownGUID, a.id)
            or ns.JournalMemories.GetEncounterNote(ns.ownGUID, b.id))
        and b.at - a.at <= 5 * 60
end

local function ShareSource(record)
    return { record = record, fields = { "guid", "questID", "cycle", "state", "title", "t" } }
end

local function ShareClaim(record, words, unit)
    return Text.Narrative.Claim("quest.accepted-share", "recorded-party-acceptance", record.t,
        words, { ShareSource(record) },
        { quest = record.questID, cycle = record.cycle, person = record.guid }, unit)
end

local function SharedQuests(group)
    local name = ns.Characters.FullName(group[1].person)
    if not name then return end
    local quests, seen, titles = {}, {}, {}
    for _, beat in ipairs(group) do
        if not seen[beat.sharedQuest] then
            if titles[beat.title] then
                local lines, claims = {}, {}
                for _, original in ipairs(group) do
                    lines[#lines + 1], claims[#claims + 1] = original.text, original.claims[1]
                end
                return table.concat(lines, " "), claims
            end
            seen[beat.sharedQuest], titles[beat.title] = true, true
            quests[#quests + 1] = Fmt(L["“%s”"], beat.title)
        end
    end
    local words = Fmt(L["I shared %1$s with %2$s, who took them on."], ns.UI.Format.List(quests), Text.Written(name))
    local claims, unit = {}, {}
    for _, beat in ipairs(group) do claims[#claims + 1] = ShareClaim(beat.questShare, words, unit) end
    return words, claims
end

Text.RegisterLines("chapter-evidence", {
    at = 52,
    outing = false,
    lines = function(entry)
        local lines, claims = {}, {}
        for _, rec in ipairs(entry.chapterEvidence or {}) do
            local line = Describe(rec, entry)
            if line then lines[#lines + 1] = line end
            if #lines == 3 then break end
        end
        for _, rec in ipairs(entry.chapterEvidence or {}) do
            local handIn = rec.kind == "partyQuestHandIn"
            local name = (handIn or rec.kind == "partyQuestObjectives") and rec.title and ns.Characters.FullName(rec.guid)
            if name then
                local template = handIn and L["%1$s reported handing in “%2$s”."]
                    or L["%1$s reported finishing the objectives for “%2$s”."]
                local words = Fmt(template, Text.Written(name), Text.Written(rec.title))
                lines[#lines + 1] = words
                local predicate = handIn and "quest.peer-reported-hand-in" or "quest.peer-reported-objectives"
                claims[#claims + 1] = Text.Narrative.Claim(predicate, "attributed-party-report",
                    rec.t, words, { ReportSource(rec) }, { quest = rec.questID, person = rec.guid })
            end
        end
        if #lines > 0 then return table.concat(lines, " "), nil, claims end
    end,
    episodes = function(entry, journey, add)
        PartyWork(entry, journey, add)
        for _, rec in ipairs(entry.chapterEvidence or {}) do
            -- An invitation or open quest window supplies context. The
            -- companion's actual acceptance is a deed in its own right.
            local shared = rec.kind == "partyQuest" and rec.state == "acceptedShare"
            local line, title = Describe(rec, entry)
            if line then
                local combine = shared and rec.questID and ns.Locale.Is("enUS") and entry.kind == "day"
                local quest = combine and ("%s:%s"):format(rec.questID, rec.cycle or "")
                local receipt
                if shared then
                    receipt = Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(rec.t, true), line)
                    line = Fmt(L["I shared %2$s with %1$s, who took it on."],
                        Text.Written(ns.Characters.FullName(rec.guid)), Fmt(L["“%s”"], title))
                end
                add(Text.Story({ text = line, title = title, at = rec.t, priority = shared and 50 or 24,
                    automatic = shared, detailsOnly = not shared, person = rec.guid, records = { rec },
                    questShare = shared and rec or nil, claims = shared and { ShareClaim(rec, line) } or nil,
                    sources = receipt and { receipt }, sourceRecords = receipt and { rec },
                    sourceClaims = receipt and { { ShareClaim(rec, receipt) } },
                    sharedQuest = quest, join = combine and SameRecipient, compose = combine and SharedQuests }))
            end
        end
    end,
})
