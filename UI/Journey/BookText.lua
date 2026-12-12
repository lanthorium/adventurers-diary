-- Compose and project literal dated editions. Authored notes, Details and
-- links still come from their owners, so an edition never copies their data.
local _, ns = ...
local Diary, Text = ns.UI.YourDiary, ns.UI.JourneyText
local Book, Days, Journey = ns.PublishedBook, ns.JourneyDays, ns.Journey
local L, Fmt = ns.L, ns.Fmt
local Reading = {}
Diary.BookText = Reading
local SETTLE = 120

local function Copy(value)
    local copy = {}
    for key, field in pairs(value) do copy[key] = field end
    return copy
end

function Reading.Source(id)
    if ns.JourneyID(id) then return ("r:%.0f"):format(id) end
end

local Digest = Book.Signature

local function RecordRef(owner, record, signature, sourceSignature)
    local ref = ns.History.RefFor(owner, record)
    if ref then return ref end
    -- A projected copy can keep the source ID. Bind it only when the
    -- selected owner's exact retained fact agrees with the projection.
    ref = ns.History.Ref(record)
    if ref and (signature or Digest(record)) == (sourceSignature or Book.SourceSignature(owner))(ref) then
        return ref
    end
end

local headingRefs = { route = "r:", arrival = "r:", level = "r:", mark = "r:", card = "r:",
    visit = "v:", match = "m:" }

local headingNames = { "subZone", "name", "title", "zone", "mapName" }
local headingMaps = { "mapID", "mapID1", "mapID2", "map" }
local headingTimes = { "from", "to", "t", "at", "startedAt", "time" }

local function HeadingClaims(chapter, title, ref, fact)
    local record = fact.record
    local label, field, map, clock
    local function Match(name, binding, namedMap)
        if type(name) ~= "string" or name == "" then return end
        local written = Text.Written(name)
        if written == title then
            label, field, map = written, binding, namedMap
        elseif not chapter.multiDate and Fmt(L["%1$s, %2$s"], ns.UI.Format.Clock(chapter.from), written) == title then
            label, field, map, clock = written, binding, namedMap, true
        end
        return label
    end
    for _, key in ipairs(headingNames) do if Match(record[key], key) then break end end
    if not label then
        for _, key in ipairs(headingMaps) do
            local id = record[key]
            if type(id) == "number" then
                local zone = ns.ZoneOf(id) or id
                if Match(ns.MapName(id), key, id) or (zone ~= id and Match(ns.MapName(zone), key, zone)) then break end
            end
        end
    end
    if not label then return end
    local time
    if clock then
        for _, key in ipairs(headingTimes) do
            if record[key] == chapter.from then time = key; break end
        end
    end
    local unit, words = time and {} or nil, time and title or label
    local claims = { Text.Narrative.Claim("heading.subject", "recorded-heading-label", fact.at, words,
        { { ref = ref, fields = { field } } }, { domain = fact.domain, label = label, map = map }, unit) }
    if time then
        claims[2] = Text.Narrative.Claim("heading.started-at", "recorded-heading-time", chapter.from, words,
            { { ref = ref, fields = { time } } }, { start = chapter.from }, unit)
    end
    return claims
end

local function Heading(chapter, owner)
    local title, source, fallback = Diary.ChapterTitle(chapter, true)
    local heading = { title = title }
    local ref
    if type(source) == "table" then
        ref = RecordRef(owner, Text.Narrative.Source(source))
    elseif type(source) == "string" then
        local kind, id = source:match("^(%a+):(%d+)$")
        if headingRefs[kind] then ref = headingRefs[kind] .. id end
    end
    if ref then
        local support, people = Book.Dependencies(owner, { ref })
        if support[ref] then
            heading.titleSupport, heading.titlePeople, heading.fallbackTitle = support, people, fallback
            local fact = ns.History.Resolve(owner, ref)
            if fact then
                heading.titleClaims, heading.titleClaimsComplete = Book.Claims(owner, title,
                    HeadingClaims(chapter, title, ref, fact), support)
            end
        end
    end
    return heading
end

-- Details are live prose. Bind their claims for the current reading without
-- storing the words in an edition or assigning identities to transient facts.
function Reading.DetailEvidence(owner, phase)
    local sourceSignature, resolve
    local function Ref(record)
        sourceSignature = sourceSignature or Book.SourceSignature(owner)
        return RecordRef(owner, Text.Narrative.Source(record), nil, sourceSignature)
    end
    return function(line, descriptions)
        if not descriptions or #descriptions == 0 then return end
        resolve = resolve or ns.History.Resolver(owner)
        local support = {}
        for _, claim in ipairs(descriptions) do
            for _, source in ipairs(claim.sources) do
                local ref = source.ref or source.record and Ref(source.record)
                local row = ref and resolve(ref)
                if row and support[ref] == nil then support[ref] = Digest(row.record) end
            end
        end
        if next(support) == nil then return end
        local claims, complete = Book.Claims(owner, line, descriptions, support, Ref, resolve, phase.to, true)
        return { text = line, support = support, claims = claims, claimsComplete = complete }
    end
end

local function Blocks(story, phase, checkpoint)
    local out = {}
    local owner = phase.me or ns.ownGUID
    local sourceSignature = Book.SourceSignature(owner)
    local resolve = ns.History.Resolver(owner)
    for i, line in ipairs(story.lines) do
        if checkpoint then checkpoint() end
        local paragraph = story.lineEvidence and story.lineEvidence[i]
        local descriptions = paragraph and paragraph.claims
        local anchor = paragraph and paragraph.beat.at or phase.from
        local support, people, stories = {}, {}, {}
        local function Use(record)
            record = Text.Narrative.Source(record)
            if type(record) ~= "table" then return end
            local signature = Digest(record, people)
            local ref = RecordRef(owner, record, signature, sourceSignature)
            if ref then support[ref] = signature end
        end
        local function Beat(beat)
            if not beat then return end
            if beat.id then stories[#stories + 1] = beat.id end
            if beat.person then people[beat.person] = true end
            for _, guid in ipairs(beat.people or {}) do people[guid] = true end
            for _, record in ipairs(beat.records or {}) do Use(record) end
            for _, record in ipairs(beat.evidence or {}) do Use(record) end
        end
        if paragraph then
            for _, beat in ipairs(paragraph.group) do Beat(beat) end
            if paragraph.opening and paragraph.opening.key then Beat(paragraph.opening) end
            for _, claim in ipairs(descriptions or {}) do
                for _, source in ipairs(claim.sources) do
                    if source.record then
                        Use(source.record)
                    elseif source.ref then
                        local row = resolve(source.ref)
                        if row then support[source.ref] = Digest(row.record, people) end
                    end
                end
            end
        end
        if next(support) == nil then
            for _, stop in ipairs(phase.stops or {}) do Use(stop.seg) end
            if phase.longestRoad then Use(phase.longestRoad.seg) end
        end
        -- Context can name people through an unkeyed group/visit projection.
        -- Retain their identities for immediate erasure of the affected block.
        if story.keys[i] == "company" or next(stories) == nil then
            for _, who in ipairs(phase.people or {}) do people[who.guid] = true end
            for _, join in ipairs(phase.partyJoins or {}) do people[join.guid] = true end
            for _, who in ipairs(phase.additions or {}) do people[who.guid] = true end
        end
        people[phase.me] = nil
        -- Bind against the raw line that will be stored, including any client
        -- markup that was present when the sentence positions were emitted.
        local claims, complete = Book.Claims(owner, line, descriptions, support, function(record)
            return RecordRef(owner, Text.Narrative.Source(record), nil, sourceSignature)
        end, resolve, phase.to, nil, checkpoint)
        out[i] = { key = tostring(story.keys[i] or i), text = line, support = support, people = people,
            stories = stories, at = math.max(phase.from, math.min(phase.to - 1, anchor)),
            claims = claims, claimsComplete = complete }
    end
    return out
end

local function Phases(chapter, journey, ctx, from, to, passages)
    local phases = {}
    for _, phase in ipairs(passages or Days.Passages(chapter, journey, ctx)) do
        if ctx.checkpoint then ctx.checkpoint() end
        local a, b = math.max(from, phase.from), math.min(to, phase.to)
        if a < b then phases[#phases + 1] = Days.ReadingSlice(chapter, phase, journey, ctx, a, b) end
    end
    return phases
end

local function Compose(chapter, ctx, fights, from, to, passages, repair, repairSupport)
    local journey = Journey.For(ctx.me)
    local phases = Phases(chapter, journey, ctx, from, to, passages)
    local key = ns.StoryChapters.Key(chapter)
    local preferences = key and ns.StoryChapters.ReadingPreferences(ctx.me, chapter, key)
    local scope = chapter
    if from ~= chapter.from or to ~= chapter.to then
        scope = Days.ReadingSlice(chapter, chapter, journey, ctx, from, to, true)
    end
    -- Imported hand-ins currently lack durable History refs. Their richer
    -- reading is available in the live view and Copy without sealing it.
    scope = Copy(scope)
    scope.forEdition, scope.forRepair, scope.repairSupport = true, repair, repairSupport
    local plan = Text.PlanOuting(scope, journey, phases, preferences, ctx.now, fights, ctx.checkpoint)
    local parts = {}
    for i, phase in ipairs(phases) do
        local story = Text.OutingStory(phase, ctx.now, fights, plan)
        parts[i] = { from = phase.from, to = phase.to, blocks = Blocks(story, phase, ctx.checkpoint) }
    end
    return parts
end

local function Covered(owner, from, to, replacements)
    local covered = {}
    for key in pairs(Book.Editions(owner) or {}) do
        local edition = (replacements and replacements[key]) or Book.Get(owner, key)
        if edition and edition.through > from then
            for _, part in ipairs(edition.parts) do
                if part.from < to and part.to > from then
                    covered[#covered + 1] = { key = key, edition = edition, part = part }
                end
            end
        end
    end
    table.sort(covered, function(a, b) return a.part.from < b.part.from end)
    return covered
end

local function Uncovered(owner, from, to)
    local intervals = {}
    for _, cover in ipairs(Covered(owner, from, to)) do
        if cover.part.from > from then intervals[#intervals + 1] = { from = from, to = cover.part.from } end
        from = math.max(from, cover.part.to)
    end
    if from < to then intervals[#intervals + 1] = { from = from, to = to } end
    return intervals
end

local function ClosedThrough(ranges, cutoff)
    local through
    for _, range in ipairs(ranges) do
        if range.to - 1 > cutoff or range.sitting and range.sitting.to > cutoff then break end
        through = range.to
    end
    return through
end

function Reading.Title(chapter, owner, forReading)
    if not chapter.from then return end
    local function SafeTitle(edition)
        if edition.titleSupport then
            edition = Book.RepairHeading(edition, Book.SourceSignature(owner), function()
                return Heading(chapter, owner)
            end)
        end
        if forReading then
            -- The stored heading still certifies the original place and time.
            -- In the reading, use the place label certified by that heading.
            for _, claim in ipairs(edition.titleClaims or {}) do
                if claim.predicate == "heading.subject" and claim.form == "recorded-heading-label" then
                    return claim.arguments.label, edition.titleSupport
                end
            end
            if edition.title == edition.fallbackTitle then return end
            -- Older entries may have a generated heading without claims.
            if edition.title == Diary.ChapterTitle(chapter, true) then
                local place, _, named = Diary.ChapterTitle(chapter, false)
                if named then return place, edition.titleSupport end
                return
            end
        end
        return edition.title, edition.titleSupport
    end
    local active = Book.Get(owner, Days.OutingRef(chapter))
    local opening = active and active.parts[1]
    if opening and opening.from >= chapter.from and opening.from < chapter.to then return SafeTitle(active) end
    local covered = Covered(owner, chapter.from, chapter.from + 1)
    local first = covered[1]
    if first and first.edition.parts[1].from == chapter.from then return SafeTitle(first.edition) end
end

-- The reader's dynamic passage plan can acquire a new boundary as a chapter
-- grows. Freeze the old words at their recorded times; cut only the draft.
function Reading.Phases(chapter, journey, ctx, covered, passages)
    local phases = {}
    local function Add(phase, from, to)
        if from >= to then return end
        local sliced = Days.ReadingSlice(chapter, phase, journey, ctx, from, to)
        phases[#phases + 1] = sliced
        return sliced
    end
    local saved = {}
    for _, phase in ipairs(passages or Days.Passages(chapter, journey, ctx)) do
        local from = phase.from
        for _, cover in ipairs(covered) do
            local part = cover.part
            if part.from >= phase.to then break end
            if part.to > from then
                Add(phase, from, math.min(part.from, phase.to))
                local stop = math.min(part.to, phase.to)
                local frozen = Add(phase, math.max(from, part.from), stop)
                if frozen then saved[frozen] = part end
                from = stop
            end
        end
        Add(phase, from, phase.to)
    end
    return phases, saved
end

-- A later note can be placed inside a displayed edition when a stored
-- claim pins its original action to a whole sentence within the block.
local function EncounterEnd(block, episode, owner)
    if not block.claimsComplete then return end
    local refs = {}
    for _, record in ipairs(episode.records or {}) do
        local ref = ns.History.RefFor(owner, Text.Narrative.Source(record))
        if ref then refs[ref] = true end
    end
    local last
    for _, claim in ipairs(block.claims or {}) do
        if claim.at == episode.at then
            for _, source in ipairs(claim.sources) do
                if refs[source.ref] then
                    last = math.max(last or 0, claim.last)
                    break
                end
            end
        end
    end
    if not last then return end
    if last == #block.text then return last end
    local mark = block.text:sub(last - 2, last)
    if mark ~= "。" and mark ~= "！" and mark ~= "？"
        and not (block.text:sub(last, last):match("[.!?]") and block.text:sub(last + 1, last + 1):match("%s")) then return end
    for _, claim in ipairs(block.claims) do
        if claim.first <= last and claim.last > last then return end
    end
    return last
end

local function BlockSlice(block, group, first, last)
    if first == 1 and last == #block.text then return block end
    local slice = Copy(block)
    slice.text, slice.key = block.text:sub(first, last), block.key .. ":" .. first
    slice.stories, slice.claims, slice.support = {}, {}, {}
    for _, episode in ipairs(group) do slice.stories[#slice.stories + 1] = episode.id end
    for _, claim in ipairs(block.claims) do
        if claim.first >= first and claim.last <= last then
            local projected = Copy(claim)
            projected.first, projected.last = claim.first - first + 1, claim.last - first + 1
            slice.claims[#slice.claims + 1] = projected
            for _, source in ipairs(claim.sources) do slice.support[source.ref] = block.support[source.ref] end
        end
    end
    return slice
end

local function ProjectNotes(block, group, phase, datedNotes, emit)
    local noted, ends = {}, {}
    local owner = phase.me or ns.ownGUID
    if #block.stories > 1 then
        for i, episode in ipairs(group) do
            local note = ns.JournalMemories.GetEncounterNote(owner, episode.id)
            if note and note.at >= phase.from and note.at < phase.to then noted[i] = true end
        end
    end
    if next(noted) == nil then emit(block, group); return end
    if #group ~= #block.stories then
        for i in pairs(noted) do datedNotes[group[i].id] = true end
        emit(block, group)
        return
    end
    for i, episode in ipairs(group) do ends[i] = EncounterEnd(block, episode, owner) end
    local first, segment = 1, {}
    for i, episode in ipairs(group) do
        segment[#segment + 1] = episode
        if noted[i] then
            local last = ends[i]
            local prior, following = ends[i - 1], ends[i + 1]
            if not last or last < first or (i > 1 and (not prior or prior >= last))
                or (i < #group and (not following or following <= last)) then
                datedNotes[episode.id] = true
            else
                local nextFirst = block.text:find("%S", last + 1)
                if nextFirst then
                    emit(BlockSlice(block, segment, first, last), segment)
                    first, segment = nextFirst, {}
                end
            end
        end
    end
    emit(BlockSlice(block, segment, first, #block.text), segment)
end

local function SameScenePlan(owner, paragraph, block)
    if not (paragraph and paragraph.text == block.text and block.claimsComplete) then return end
    local plan = paragraph.scenePlan
    for _, action in ipairs(plan.actions) do
        local ref = RecordRef(owner, Text.Narrative.Source(action.record))
        local found
        if not ref then return end
        for _, claim in ipairs(block.claims or {}) do
            if claim.predicate == action.predicate and claim.at == action.at then
                for _, source in ipairs(claim.sources) do
                    if source.ref == ref then found = true; break end
                end
            end
            if found then break end
        end
        if not found then return end
    end
    return plan
end

function Reading.Project(story, part, phase, options)
    if not part then return story end
    local view = Copy(story)
    view.lines, view.keys, view.lineStories, view.lineGroups, view.lineBlocks = {}, {}, {}, {}, {}
    view.lineNotes, view.lineScenePlans = {}, {}
    view.stories, view.id, view.datedNotes = {}, nil, {}
    view.chapterFrom, view.chapterTo = part.chapterFrom, part.chapterTo
    local episodes, seen = {}, {}
    local owner = phase.me or ns.ownGUID
    local planned = {}
    for i, paragraph in ipairs(story.lineEvidence or {}) do
        if paragraph.scenePlan then planned[story.keys[i]] = paragraph end
    end
    for _, episode in ipairs(options or {}) do episodes[episode.id] = episode end
    for _, episode in ipairs(story.stories or {}) do episodes[episode.id] = episode end
    for _, block in ipairs(part.blocks) do
        if block.at >= phase.from and block.at < phase.to then
            local group = {}
            for _, id in ipairs(block.stories) do
                local episode = episodes[id]
                if episode then
                    group[#group + 1] = episode
                    if not seen[id] then
                        seen[id] = true
                        view.stories[#view.stories + 1] = episode
                    end
                end
            end
            local ref = block.key:match("^event:(.+)$")
            local anchor = ref and ns.JournalMemories.GetEncounterNote(owner, ref)
            if anchor and (anchor.at ~= block.at or anchor.at < phase.from or anchor.at >= phase.to) then anchor = nil end
            ProjectNotes(block, group, phase, view.datedNotes, function(line, members)
                local i = #view.lines + 1
                view.lines[i], view.keys[i], view.lineBlocks[i] = line.text, line.key, line
                view.lineStories[i], view.lineGroups[i] = members[1], members
                if line == block then
                    view.lineNotes[i] = anchor
                    view.lineScenePlans[i] = SameScenePlan(owner, planned[block.key], block)
                end
            end)
        end
    end
    -- An older edition can still tell a passage the current writer leaves
    -- in Details. Keep its saved wording in one place in the expanded view.
    local published = {}
    for i, line in ipairs(view.lines) do ns.ListFor(published, line)[view.lineBlocks[i].at] = true end
    local detailFields = { "details", "detailKeys", "detailClaims", "detailTimes", "detailOrigins" }
    local omitted
    for i, line in ipairs(story.details or {}) do
        local key = story.detailKeys and story.detailKeys[i]
        if key and key:match("^background:") and published[line] and published[line][story.detailTimes[i]] then
            if not omitted then
                for _, key in ipairs(detailFields) do view[key] = Copy(story[key]) end
            end
            omitted = (omitted or 0) + 1
        elseif omitted then
            for _, key in ipairs(detailFields) do view[key][i - omitted] = story[key][i] end
        end
    end
    if omitted then
        for i = #story.details - omitted + 1, #story.details do
            for _, key in ipairs(detailFields) do view[key][i] = nil end
        end
    end
    return view
end

function Reading.DraftStory(chapter, story, phase)
    local key = Days.OutingRef(chapter)
    local draft = key and Book.Draft(phase.me, key)
    if not draft then return story end
    for _, part in ipairs(draft.parts) do
        if part.from == phase.from and part.to == phase.to then
            local current = Blocks(story, phase)
            if #part.blocks ~= #current then return story end
            for i, block in ipairs(part.blocks) do
                local live = current[i]
                if live.key ~= block.key or live.at ~= block.at or Digest(live.support) ~= Digest(block.support)
                    or Digest(live.people) ~= Digest(block.people)
                    or (next(block.support) == nil and live.text ~= block.text) then return story end
            end
            local view = Reading.Project(story, part, phase)
            -- A lookback in the prose does not extend the date of this draft.
            view.chapterFrom, view.chapterTo = nil, nil
            return view
        end
    end
    return story
end

local function ClosingWorkRepair(blocks, original, part)
    for _, block in ipairs(blocks) do
        if block.stories[1] == original.stories[1] and block.claimsComplete
            and part.from <= block.at and block.at < part.to then
            local kinds, supported = {}, true
            for _, claim in ipairs(block.claims) do kinds[claim.predicate] = true end
            for ref in pairs(block.support) do
                if not original.support[ref] then supported = false; break end
            end
            if supported and kinds["route.travelled"] and kinds["recipe.learned"] and kinds["work.made"] then
                -- This paragraph already covers its learning and craft receipts.
                return { block }
            end
        end
    end
    return blocks
end

local function Repair(edition, chapter, ctx, fights, signature, undo, passages)
    local candidates = {}
    local function InRange(block)
        return undo or block.at >= chapter.from and block.at < chapter.to
    end
    local function Rebuild(part, original)
        local first, through, key = part.from, part.to, part
        local earlierHunt, closingWork, repairSupport
        for _, claim in ipairs(original.claims or {}) do
            if claim.form == "recorded-gathering-total" and type(claim.arguments.from) == "number" then
                first, through, key = math.min(first, claim.arguments.from), original.at + 1, original
                break
            end
            if (claim.form == "hand-in-after-arrival-for-work" or claim.form == "hand-in-after-recorded-hunt")
                and type(claim.arguments.contextFrom) == "number" then
                first, key = math.min(first, claim.arguments.contextFrom), original
                earlierHunt = claim.arguments.hunt
                closingWork = claim.form == "hand-in-after-arrival-for-work"
                break
            end
            if claim.form == "recorded-gathering-incident" or claim.form == "recorded-replacement-of-tracked-copy" then
                -- A surviving action may have fallen below the live story
                -- threshold once it lost the evidence that raised it.
                key, repairSupport = original, original.support
                break
            end
        end
        if not candidates[key] then
            local blocks = {}
            if first >= chapter.from and through <= chapter.to then
                for _, newPart in ipairs(Compose(chapter, ctx, fights, first, through, passages, true, repairSupport)) do
                    for _, block in ipairs(newPart.blocks) do
                        if earlierHunt and block.at < part.from then
                            for _, id in ipairs(block.stories) do
                                if id == earlierHunt then
                                    -- The old combined passage stored the hunt in this
                                    -- later part. Repair it there using its real claims.
                                    block.at = original.at
                                    break
                                end
                            end
                        end
                        blocks[#blocks + 1] = block
                    end
                end
            end
            candidates[key] = closingWork and ClosingWorkRepair(blocks, original, part) or blocks
        end
        return candidates[key]
    end
    local opening = edition.parts[1]
    return Book.RepairEdition(edition, signature, InRange, Rebuild,
        undo or (opening and opening.from >= chapter.from and opening.from < chapter.to),
        function() return Heading(chapter, ctx.me) end)
end

local function Coverage(chapter, ctx, fights, signature, preview, passages)
    local journey = Journey.For(ctx.me)
    if not journey or journey.test then return {} end
    local covered = Covered(ctx.me, chapter.from, chapter.to)
    local checked, changed, replacements = {}, false, preview and {} or nil
    for _, cover in ipairs(covered) do
        if not checked[cover.key] then
            checked[cover.key] = true
            signature = signature or Book.SourceSignature(ctx.me)
            if preview and not passages then passages = Days.Passages(chapter, journey, ctx, true) end
            local edition = Repair(cover.edition, chapter, ctx, fights, signature, nil, passages)
            if edition ~= cover.edition then
                if preview then replacements[cover.key] = edition
                elseif Book.Write(ctx.me, cover.key, edition, "repair") then changed = true end
            end
        end
    end
    if changed then Book.RepairApplied(ctx.me) end
    if changed or (replacements and next(replacements)) then
        return Covered(ctx.me, chapter.from, chapter.to, replacements)
    end
    return covered
end

function Reading.Coverage(chapter, ctx, fights, signature)
    return Coverage(chapter, ctx, fights, signature)
end

-- An archive preview verifies the same evidence without opening or rewriting
-- the saved reading. Repaired wording stays in the temporary preview.
function Reading.PreviewCoverage(chapter, ctx, fights, passages)
    return Coverage(chapter, ctx, fights, nil, true, passages)
end

-- The selected diary date owns whole reading ranges. A sitting can cross
-- civil midnight and a chapter can return on a later diary date.
function Reading.DateScope(entry, outing)
    local slice = Days.ChapterDate(entry, outing)
    local ranges = slice.ranges or { slice }
    return { day = entry.day, slice = slice, Contains = function(at)
        if type(at) ~= "number" then return end
        for _, range in ipairs(ranges) do
            if range.from <= at and at < range.to then return true end
        end
    end }
end

function Reading.ChapterPlan(page, chapter, journey, phases, trace, checkpoint)
    local key = ns.StoryChapters.Key(chapter)
    local preferences = key and ns.StoryChapters.ReadingPreferences(page.ctx.me, chapter, key)
    local plan = Text.PlanOuting(chapter, journey, phases, preferences, page.now, page.fights, checkpoint, trace)
    return plan, key, preferences
end

-- Keep a few recent plans for display-only changes and turning back to a
-- neighbouring chapter. Repairs and previews still check their own evidence.
local function ReaderPlan(page, chapter, journey, phases, trace, checkpoint, cacheable)
    if not cacheable or trace then
        return Reading.ChapterPlan(page, chapter, journey, phases, trace, checkpoint)
    end
    local phaseKey = #phases == 1 and phases[1] == chapter and chapter or phases
    local inputs = { chapter, phaseKey, page.ctx, journey or false, page.now or false, page.fights or false,
        ns.history, ns.wipeGeneration, ns.dataVersion, ns.Journey.version, ns.Journey.readingRevision,
        ns.seenVersion, ns.Locale.id, Book.ViewRevision(), ns.History.InvalidationRevision(), ns.BufferDays() }
    local recent = page.chapterPlans
    if not recent then recent = {}; page.chapterPlans = recent end
    for position, cached in ipairs(recent) do
        local same = true
        for i = 1, #inputs do
            if cached.inputs[i] ~= inputs[i] then same = false; break end
        end
        if same then
            if position > 1 then table.remove(recent, position); table.insert(recent, 1, cached) end
            return cached.plan
        end
    end
    local plan = Reading.ChapterPlan(page, chapter, journey, phases, nil, checkpoint)
    table.insert(recent, 1, { inputs = inputs, plan = plan })
    recent[4] = nil
    return plan
end

function Reading.WarmChapterPlan(page, chapter, ctx)
    if #Covered(page.ctx.me, chapter.from, chapter.to) > 0 then return end
    local journey = Journey.For(page.ctx.me)
    local phases = Days.Passages(chapter, journey, ctx)
    if ctx.checkpoint then ctx.checkpoint(true) end
    ReaderPlan(page, chapter, journey, phases, nil, ctx.checkpoint, true)
end

function Reading.Chapter(page, chapter, preview, trace, checkpoint)
    local journey = Journey.For(page.ctx.me)
    local passages, covered
    if preview then
        local ctx = page.ctx
        if checkpoint then
            ctx = {}
            for key, value in pairs(page.ctx) do ctx[key] = value end
            ctx.checkpoint = checkpoint
        end
        passages = Days.Passages(chapter, journey, ctx, true)
        covered = Reading.PreviewCoverage(chapter, page.ctx, page.fights, passages)
    else
        if chapter.kind == "day" and not chapter.estimateSlice then
            covered = Reading.Coverage(chapter, page.ctx, page.fights)
        end
        passages = Days.Passages(chapter, journey, page.ctx)
    end
    local phases, published = passages, {}
    if covered and #covered > 0 then
        phases, published = Reading.Phases(chapter, journey, page.ctx, covered, passages)
    end
    return { chapter = chapter, phases = phases, published = published,
        plan = ReaderPlan(page, chapter, journey, phases, trace, checkpoint, not preview and phases == passages) }
end

-- A prose block belongs to its passage. Its evidence can recall an
-- observation from another time without moving the paragraph to that date.
function Reading.Passage(page, reading, phase, date)
    local anchor = phase.from
    if date and not date.Contains(anchor) then return end
    local story = Text.OutingStory(phase, page.now, page.fights, reading.plan)
    local part = reading.published[phase]
    if part then
        local published = Reading.Project(story, part, phase, reading.plan.options and reading.plan.options[phase])
        -- New evidence can establish an event chapter inside an older edition.
        -- If the edition has no text in its opening, the new reading can fill it.
        if #published.lines > 0 or reading.chapter.focusKind ~= "world-event" or phase.from ~= reading.chapter.from then
            story = published
        end
    elseif not reading.chapter.estimateSlice then
        story = Reading.DraftStory(reading.chapter, story, phase)
    end
    return story, anchor
end

-- Locate the displayed paragraph through its exact receipt binding. A
-- projected edition can retain the draft's line evidence at the same index.
function Reading.ReceiptBlock(page, chapter, date, ref, at)
    local reading = Reading.Chapter(page, chapter, true)
    local function Bound(claims)
        for _, claim in ipairs(claims or {}) do
            if claim.at == at then
                for _, source in ipairs(claim.sources) do
                    if source.ref == ref then return true end
                end
            end
        end
    end
    for _, phase in ipairs(reading.phases) do
        if at >= phase.from and at < phase.to then
            local story = Reading.Passage(page, reading, phase, date)
            if not story then return end
            local found
            for i = 1, #story.lines do
                local block = story.lineBlocks and story.lineBlocks[i]
                local evidence = block or story.lineEvidence and story.lineEvidence[i]
                if evidence and (Bound(evidence.claims) or block and not block.claimsComplete
                    and block.at == at and block.support[ref]) then
                    if found then return end
                    found = { from = phase.from, key = story.keys[i] or i }
                end
            end
            return found
        end
    end
end

-- The player's existing passage choices authorize changing that passage.
-- Reuse its saved scope and leave every other sealed part literal.
function Reading.ApplyChoice(chapter, phase, ctx, fights)
    for _, cover in ipairs(Covered(ctx.me, phase.from, phase.to)) do
        local part = cover.part
        local from, to = math.max(part.from, phase.from), math.min(part.to, phase.to)
        local active = Book.Get(ctx.me, cover.key)
        local changed = Copy(active)
        changed.parts = {}
        local function Keep(a, b)
            if a >= b then return end
            local preserved = Copy(part)
            preserved.from, preserved.to, preserved.blocks = a, b, {}
            for _, block in ipairs(part.blocks) do
                if block.at >= a and block.at < b then preserved.blocks[#preserved.blocks + 1] = block end
            end
            changed.parts[#changed.parts + 1] = preserved
        end
        for _, current in ipairs(active.parts) do
            if current == part then
                Keep(part.from, from)
                for _, added in ipairs(Compose(chapter, ctx, fights, from, to)) do
                    changed.parts[#changed.parts + 1] = added
                end
                Keep(to, part.to)
            else
                changed.parts[#changed.parts + 1] = current
            end
        end
        Book.Write(ctx.me, cover.key, changed)
    end
    Book.DiscardDraftParts(ctx.me, Days.OutingRef(chapter), phase.from, phase.to)
    Diary.ClearOutingCopy()
end

local function AsText(edition, through)
    local words = { edition.title }
    for _, part in ipairs(edition.parts) do
        if through and part.to > through then break end
        for _, block in ipairs(part.blocks) do words[#words + 1] = block.text end
    end
    for i, value in ipairs(words) do words[i] = Diary.PlainOutingText(value) end
    return table.concat(words, "\n\n")
end

local function ChapterScope(chapter, owner, now)
    local key = Days.OutingRef(chapter)
    if not key then return end
    local active = Book.Get(owner, key)
    if active and active.through <= chapter.to and active.parts[1] and active.parts[1].from >= chapter.from
        and active.parts[1].from < chapter.to then return chapter, key, active end
    if not active and ClosedThrough(chapter.chapterRanges, now - ns.Sittings.GAP - SETTLE) == chapter.to
        and #Covered(owner, chapter.from, chapter.to) == 0 then return chapter, key end
end

local function ReadableBook(page, entry)
    return not ns.dbReadOnly and page and page.mode ~= "full" and entry and entry.kind == "day"
        and page.ctx and page.ctx.me == ns.ownGUID
end

local function Scope(page, entry)
    if not ReadableBook(page, entry) then return end
    local chapter = Diary.OpenPieceOf(entry)
    if chapter then return ChapterScope(chapter, page.ctx.me, ns.Now()) end
end

function Diary.BookRewriteAvailable(page, entry)
    local chapter, _, active = Scope(page, entry)
    if chapter then return active and true or "publish" end
end

local function Ranges(chapter, active, selected)
    if selected then
        if not active then return end
        local ranges, changes = {}, false
        for _, part in ipairs(active.parts) do
            local replace
            for _, range in ipairs(selected) do
                if part.from < range.to and range.from < part.to then
                    if part.from < range.from or part.to > range.to then return end
                    replace = true
                    break
                end
            end
            changes = changes or replace
            ranges[#ranges + 1] = { from = part.from, to = part.to, preserved = not replace and part or nil }
        end
        return changes and ranges or nil
    end
    if not active then return { { from = chapter.from, to = chapter.to } } end
    local ranges = {}
    for _, part in ipairs(active.parts) do
        local last = ranges[#ranges]
        if last and last.to == part.from then last.to = part.to
        else ranges[#ranges + 1] = { from = part.from, to = part.to } end
    end
    return ranges
end

local function Replacement(chapter, ranges, through, ctx, fights, literalHeading)
    local parts = {}
    for _, range in ipairs(ranges) do
        if range.preserved then
            parts[#parts + 1] = range.preserved
        else
            for _, part in ipairs(Compose(chapter, ctx, fights, range.from, range.to)) do parts[#parts + 1] = part end
        end
    end
    local edition = literalHeading and Copy(literalHeading) or Heading(chapter, ctx.me)
    edition.through, edition.parts = through, parts
    return edition
end

local function Authored(owner, chapter, through)
    local notes = ns.JournalMemories.EncounterNotes(owner, chapter.from, through)
    local attachments, seen = {}, {}
    for _, range in ipairs(chapter.chapterRanges or {}) do
        local slice = range.entry and Days.ChapterDate(range.entry, range.outing)
        if range.from < through and slice and slice.index then
            for _, attachment in ipairs(ns.JournalMemories.OutingAttachments(owner, range.entry, slice.index)) do
                local memory = attachment.memory
                if attachment.ref < through and memory and not seen[memory] then
                    seen[memory] = true
                    attachments[#attachments + 1] = attachment
                end
            end
        end
    end
    local words = {}
    local function Note(text, writtenAt, eventAt, heading)
        if type(text) == "string" and text ~= "" then
            words[#words + 1] = (heading or ns.L["Your note"]) .. "\n" .. ns.UI.Format.DatedNote(text, writtenAt, eventAt)
        end
    end
    for _, attachment in ipairs(attachments) do Note(attachment.memory.note) end
    for _, note in ipairs(notes) do
        Note(note.note, note.writtenAt, note.at, note.questID and ns.UI.Format.EncounterNoteHeading(note))
    end
    return Digest({ notes, attachments }), #words > 0 and "\n\n" .. table.concat(words, "\n\n") or ""
end

local function Proposal(chapter, key, ctx, fights, selected, signature)
    local owner = ctx.me
    local active = Book.Get(owner, key)
    if active and not selected then
        Reading.Coverage(chapter, ctx, fights, signature)
        active = Book.Get(owner, key)
    end
    local ranges = Ranges(chapter, active, selected)
    if not ranges then return end
    local literalHeading = selected and { title = active.title, titleSupport = active.titleSupport,
        titlePeople = active.titlePeople, fallbackTitle = active.fallbackTitle,
        titleClaims = active.titleClaims, titleClaimsComplete = active.titleClaimsComplete } or nil
    local replacement = Replacement(chapter, ranges, active and active.through or chapter.to, ctx, fights, literalHeading)
    local notes, authored = Authored(owner, chapter, replacement.through)
    return { owner = owner, key = key, from = chapter.from, through = replacement.through,
        ranges = ranges, initial = not active, before = active and AsText(active) or "", after = AsText(replacement),
        evidence = Digest(replacement, nil, true), notes = notes, authored = authored, literalHeading = literalHeading }, replacement
end

function Diary.BookRewritePreview(page, entry)
    local chapter, key = Scope(page, entry)
    if not chapter then return end
    local proposal, replacement = Proposal(chapter, key, page.ctx, page.fights)
    proposal.token = Book.Preview(page.ctx.me, key, replacement, proposal.initial)
    if not proposal.token then return end
    proposal.data, proposal.route, proposal.locale = ns.dataVersion, Journey.version, ns.Locale.id
    return proposal
end

local function BookIndex(owner)
    local journey = Journey.For(owner)
    if not journey then return end
    local ctx = ns.JourneyRecap.Context(owner)
    return { journey = journey, ctx = ctx, index = Days.Build(journey, ctx), fights = Journey.FightIndex(),
        signature = Book.SourceSignature(owner) }
end

local function CurrentChapter(book, key, from)
    local entry, i = Days.ResolveOuting(book.index, key, from)
    if not entry then return end
    local chapter = Days.Prepare(book.index, entry, book.journey, book.ctx).pieces[i]
    if chapter and (not from or chapter.from == from) and Days.OutingRef(chapter) == key then
        return chapter
    end
end

local function ScopeAvailable(proposal)
    return not proposal.initial or #Covered(proposal.owner, proposal.from, proposal.through) == 0
end

local function ScopeValid(proposal, book, token)
    local chapter = CurrentChapter(book, proposal.key, proposal.from)
    if not chapter or chapter.to < proposal.through then return false end
    if not proposal.literalHeading then Reading.Coverage(chapter, book.ctx, book.fights, book.signature) end
    if not Book.Valid(token) or Authored(proposal.owner, chapter, proposal.through) ~= proposal.notes then return false end
    local replacement = Replacement(chapter, proposal.ranges, proposal.through, book.ctx, book.fights, proposal.literalHeading)
    return Digest(replacement, nil, true) == proposal.evidence and AsText(replacement) == proposal.after
end

local function SelectedDates(chapter, firstDay, lastDay)
    if not firstDay then return end
    local selected, outside = {}, false
    for _, range in ipairs(chapter.chapterRanges or {}) do
        local day = range.entry and range.entry.day
        if day and day >= firstDay and day <= lastDay then
            local last = selected[#selected]
            if last and last.to == range.from then last.to = range.to
            else selected[#selected + 1] = { from = range.from, to = range.to } end
        else
            outside = true
        end
    end
    return outside and selected or nil
end

local function ReviewChapters(book, now, firstDay, lastDay, visit, pause)
    local seen = {}
    for _, entry in ipairs(book.index.entries) do
        if not firstDay or entry.day >= firstDay and entry.day <= lastDay then
            for i, outing in ipairs(entry.outings) do
                if not seen[outing] and outing.from < now then
                    seen[outing] = true
                    local chapter = Days.Prepare(book.index, entry, book.journey, book.ctx).pieces[i]
                    local _, key, active = ChapterScope(chapter, book.ctx.me, now)
                    local selected = SelectedDates(chapter, firstDay, lastDay)
                    if key and visit(chapter, key, active, entry.day, selected) == false then return false end
                    if pause then pause() end
                end
            end
        end
    end
    return true
end

function Diary.BookRewriteBatchAvailable(page, entry)
    return ReadableBook(page, entry) and Journey.For(page.ctx.me) ~= nil
end

function Diary.BookRewriteBatchPreview(page, entry, firstDay, lastDay, pause)
    if not Diary.BookRewriteBatchAvailable(page, entry) then return end
    if firstDay and type(lastDay) ~= "number" then return end
    local owner = page.ctx.me
    local book = BookIndex(owner)
    if not book then return end
    local now, selected = ns.Now(), {}
    local proposals, requests, before, after, skipped = {}, {}, {}, {}, false
    ReviewChapters(book, now, firstDay, lastDay, function(chapter, key, active, day, dates)
        local proposal, replacement = Proposal(chapter, key, book.ctx, book.fights, dates, book.signature)
        if not proposal then
            skipped = true
            selected[key] = { from = chapter.from, days = Digest(dates), skipped = true }
            return
        end
        selected[key] = { from = chapter.from, through = proposal.through, notes = proposal.notes,
            before = proposal.before, days = Digest(dates) }
        if not active then
            local written
            for _, part in ipairs(replacement.parts) do
                if #part.blocks > 0 then written = true; break end
            end
            if not written then return end
        end
        local dateLine = ns.UI.Format.ShortDate(day, true)
        if active then before[#before + 1] = dateLine .. "\n\n" .. proposal.before .. proposal.authored end
        after[#after + 1] = dateLine .. "\n\n" .. proposal.after .. proposal.authored
        if proposal.before == proposal.after then return end
        proposals[#proposals + 1] = proposal
        requests[#requests + 1] = { key = key, edition = replacement, allowNew = not active }
    end, pause)
    local subjectSelection
    if not firstDay then
        subjectSelection = {}
        local subjectBefore, subjectAfter = {}, {}
        for _, review in ipairs(Diary.SubjectHistory.RewriteProposals(owner, now + 1, nil, pause)) do
            subjectSelection[review.key] = {
                base = review.base, evidence = review.evidence, before = review.before, after = review.after,
            }
            if review.before ~= review.after then
                local heading = review.category and review.category .. "\n\n" or ""
                if review.base then subjectBefore[#subjectBefore + 1] = heading .. review.before end
                subjectAfter[#subjectAfter + 1] = heading .. review.after
                requests[#requests + 1] = { key = review.key, edition = review.edition,
                    allowNew = not review.base, subject = true }
            end
        end
        if #subjectBefore > 0 then before[#before + 1] = ns.L["Histories"] .. "\n\n" .. table.concat(subjectBefore, "\n\n") end
        if #subjectAfter > 0 then after[#after + 1] = ns.L["Histories"] .. "\n\n" .. table.concat(subjectAfter, "\n\n") end
    end
    local token = Book.PreviewBatch(owner, requests)
    if not token then return nil, skipped end
    return { token = token, owner = owner, scopes = proposals, selected = selected, cutoff = now,
        subjectSelection = subjectSelection,
        firstDay = firstDay, lastDay = lastDay, before = table.concat(before, "\n\n"), after = table.concat(after, "\n\n"),
        data = ns.dataVersion, route = Journey.version, locale = ns.Locale.id, skipped = skipped }
end

function Diary.StartBookRewriteBatchPreview(page, entry, firstDay, lastDay, visible, done)
    local owner, diary, generation = page.ctx.me, ns.db, ns.wipeGeneration
    local data, route, locale = ns.dataVersion, Journey.version, ns.Locale.id
    local worker = coroutine.create(function()
        return Diary.BookRewriteBatchPreview(page, entry, firstDay, lastDay, coroutine.yield)
    end)
    local function Step()
        if not visible() then return end
        local current = page.recap and page.recap.entries[page.open]
        if diary ~= ns.db or generation ~= ns.wipeGeneration or owner ~= ns.ownGUID or locale ~= ns.Locale.id
            or data ~= ns.dataVersion or route ~= Journey.version or not current or current.day ~= entry.day then
            done(nil, false, true)
            return
        end
        local ok, proposal, skipped = coroutine.resume(worker)
        if not ok then
            if geterrorhandler then geterrorhandler()(proposal) end
            if visible() then done(nil, false, true) end
        elseif coroutine.status(worker) == "dead" then
            done(proposal, skipped)
        else
            ns.After(0, Step)
        end
    end
    ns.After(0, Step)
end

function Diary.BookRewriteValid(proposal)
    if proposal.locale ~= ns.Locale.id or not Book.Valid(proposal.token) then return false end
    for _, scope in ipairs(proposal.scopes or { proposal }) do
        if not ScopeAvailable(scope) then return false end
    end
    if proposal.data == ns.dataVersion and proposal.route == Journey.version then return true end
    local book = BookIndex(proposal.owner)
    if not book then return false end
    if proposal.scopes then
        local live = {}
        if not ReviewChapters(book, proposal.cutoff, proposal.firstDay, proposal.lastDay, function(chapter, key, active, _, dates)
            live[key] = true
            local expected = proposal.selected[key]
            if not expected or expected.from ~= chapter.from or expected.days ~= Digest(dates) then return false end
            return expected.skipped or expected.before == (active and AsText(active, expected.through) or "")
                and expected.notes == Authored(proposal.owner, chapter, expected.through)
        end) then return false end
        for key in pairs(proposal.selected) do if not live[key] then return false end end
        for _, scope in ipairs(proposal.scopes) do
            if not ScopeValid(scope, book, proposal.token) then return false end
        end
        if proposal.subjectSelection then
            local subjects = {}
            for _, review in ipairs(Diary.SubjectHistory.RewriteProposals(proposal.owner, proposal.cutoff + 1,
                proposal.subjectSelection)) do
                local expected = proposal.subjectSelection[review.key]
                if not expected or expected.evidence ~= review.evidence or expected.before ~= review.before
                    or expected.after ~= review.after then return false end
                subjects[review.key] = true
            end
            for key in pairs(proposal.subjectSelection) do if not subjects[key] then return false end end
        end
        return true
    end
    return ScopeValid(proposal, book, proposal.token)
end

function Diary.BookRewriteAccept(proposal)
    return Diary.BookRewriteValid(proposal) and Book.Accept(proposal.token)
end

function Diary.BookRewriteCanUndo(page, entry)
    local _, key = Scope(page, entry)
    return key ~= nil and Book.CanUndo(page.ctx.me, key)
end

function Diary.BookRewriteUndo(page, entry)
    local chapter, key = Scope(page, entry)
    if not key then return false end
    local signature = Book.SourceSignature(page.ctx.me)
    return Book.Undo(page.ctx.me, key, function(edition)
        return Repair(edition, chapter, page.ctx, page.fights, signature, true)
    end)
end

function Diary.BookRewriteBatchCanUndo(page, entry)
    return ReadableBook(page, entry) and Book.CanUndoBatch(page.ctx.me)
end

function Diary.BookRewriteBatchUndo(page, entry)
    if not Diary.BookRewriteBatchCanUndo(page, entry) then return false end
    local book = BookIndex(page.ctx.me)
    if not book then return false end
    local subjects
    return Book.UndoBatch(page.ctx.me, function(key, edition, _, subject, newTail)
        if subject then
            subjects = subjects or Diary.SubjectHistory.RewriteSubjects(page.ctx.me)
            return Diary.SubjectHistory.RewriteUndo(page.ctx.me, key, edition, newTail, subjects)
        end
        local chapter = CurrentChapter(book, key)
        if not chapter then return end
        return Repair(edition, chapter, book.ctx, book.fights, book.signature, true)
    end)
end

local checkedJourney, checkedGeneration, checkedClosure
local function NewWritingFrom(ranges, started)
    for _, range in ipairs(ranges) do
        if range.from >= started and (not range.sitting or range.sitting.from >= started) then return range.from end
    end
end

function Reading.Settle(now)
    local owner, started = ns.ownGUID, Book.StartedAt()
    local journey = ns.Setting("keepRoute") and Journey.For(owner)
    if not started or not journey or journey.test then return end
    local cutoff = now - ns.Sittings.GAP - SETTLE
    local closure
    local sittings = ns.Sittings.List(journey)
    for i = #sittings, 1, -1 do
        if sittings[i].to <= cutoff then closure = sittings[i].to; break end
    end
    if not closure or closure < started then return end
    if checkedJourney == journey and checkedGeneration == ns.wipeGeneration and checkedClosure == closure then return end
    local ctx = ns.JourneyRecap.Context(owner, now)
    local index = Days.Build(journey, ctx)
    local seen, changed, fights = {}, false, Journey.FightIndex()
    for _, entry in ipairs(index.entries) do
        for i, raw in ipairs(entry.outings) do
            local key = Days.OutingRef(raw)
            if key and not seen[raw] and raw.from <= cutoff and raw.to > started then
                seen[raw] = true
                local through = ClosedThrough(raw.ranges, cutoff)
                local active = Book.Get(owner, key)
                local from = active and active.through or NewWritingFrom(raw.ranges, started)
                if through and from and from < through then
                    local chapter = Days.Prepare(index, entry, journey, ctx).pieces[i]
                    local parts = active and Copy(active.parts) or {}
                    for _, range in ipairs(Uncovered(owner, from, through)) do
                        for _, part in ipairs(Compose(chapter, ctx, fights, range.from, range.to)) do
                            parts[#parts + 1] = part
                        end
                    end
                    local edition = active and Copy(active) or Heading(chapter, owner)
                    edition.through, edition.parts = through, parts
                    if #parts > (active and #active.parts or 0)
                        and Book.Write(owner, key, edition, active and "append" or nil) then changed = true end
                end
            end
        end
    end
    checkedJourney, checkedGeneration, checkedClosure = journey, ns.wipeGeneration, closure
    if changed then
        ns.Touch()
        ns.Fire("SD_DIARY_CHANGED")
    end
end

local DRAFT_SLICE_MS = 1.5
local draftJob, draftPrepared

local function SameDraftInputs(input)
    if not (input.book == ns.db and input.generation == ns.wipeGeneration and input.owner == ns.ownGUID
        and input.route == Journey.version and input.data == ns.dataVersion and input.seen == ns.seenVersion
        and input.locale == ns.Locale.id and input.editions == Book.ViewRevision()
        and input.history == ns.History.InvalidationRevision() and input.days == ns.BufferDays()
        and input.journey == Journey.For(input.owner)) then return false end
    local sittings = ns.Sittings.List(input.journey)
    local last = sittings[#sittings]
    return last and last.to == input.last
end

local function DraftInputs(now)
    if draftPrepared and not SameDraftInputs(draftPrepared) then draftPrepared = nil end
    if ns.dbReadOnly or not ns.Setting("keepRoute") then return end
    local owner = ns.ownGUID
    local journey = Journey.For(owner)
    if not journey or journey.test then return end
    local sittings = ns.Sittings.List(journey)
    local last = sittings[#sittings]
    if not last or now - last.to >= ns.Sittings.GAP + SETTLE then return end
    if draftPrepared then return end
    return { book = ns.db, generation = ns.wipeGeneration, owner = owner, journey = journey, last = last.to,
        route = Journey.version, data = ns.dataVersion, seen = ns.seenVersion, locale = ns.Locale.id,
        editions = Book.ViewRevision(), history = ns.History.InvalidationRevision(), days = ns.BufferDays(), now = now }
end

local function PrepareDraft(input, checkpoint)
    local owner, journey = input.owner, input.journey
    local ctx = ns.JourneyRecap.Context(owner, input.now)
    ctx.checkpoint = checkpoint
    local index = Days.Build(journey, ctx)
    local entry, i = Days.OutingAt(index, input.last)
    if not entry then return end
    local chapter = Days.Prepare(index, entry, journey, ctx).pieces[i]
    local key, started = Days.OutingRef(chapter), Book.StartedAt()
    if not key or not started then return end
    local active = Book.Get(owner, key)
    local from = active and active.through or NewWritingFrom(chapter.chapterRanges, started)
    if not from or from >= chapter.to then return end
    local ranges = Uncovered(owner, from, chapter.to)
    local previous = Book.Draft(owner, key)
    -- Claims resolve exact source rows. Prime the shared index in slices before
    -- the first claim can trigger a synchronous cold build.
    if not ns.History.PrepareIndex(owner, checkpoint) then return end
    local draft = Replacement(chapter, ranges, chapter.to, ctx, Journey.FightIndex())
    return key, draft, previous
end

function Reading.PrepareDraft()
    if draftJob then return end
    local after = C_Timer and C_Timer.After
    local clock = after and debugprofilestop
    local input, worker, deadline, checks, retried
    local function Checkpoint()
        checks = checks - 1
        if checks > 0 then return end
        checks = 8
        if clock() >= deadline then coroutine.yield() end
    end
    local function Retry()
        -- Repeated route or sighting changes must not turn a minute job into
        -- steady background work. The next maintenance tick can try again.
        if retried or not after then draftJob = nil; return false end
        input, worker, retried = nil, nil, true
        return true
    end
    local function Step()
        if ns.dbReadOnly or not ns.Setting("keepRoute") or (InCombatLockdown and InCombatLockdown()) then
            draftJob = nil
            return
        end
        if input and not SameDraftInputs(input) then
            if input.book ~= ns.db or input.generation ~= ns.wipeGeneration or input.owner ~= ns.ownGUID then
                draftJob = nil
                return
            end
            if not Retry() then return end
        end
        if not worker then
            input = DraftInputs(ns.Now())
            if not input then draftJob = nil; return end
            worker = coroutine.create(function() return PrepareDraft(input, clock and Checkpoint) end)
        end
        if clock then deadline, checks = clock() + DRAFT_SLICE_MS, 1 end
        local ok, key, draft, previous = coroutine.resume(worker)
        if not ok then
            draftJob = nil
            local handle = geterrorhandler and geterrorhandler()
            if handle then handle(key) else error(key, 0) end
        elseif coroutine.status(worker) ~= "dead" then
            after(0, Step)
        elseif SameDraftInputs(input) then
            if key and Book.Draft(input.owner, key) ~= previous then
                if Retry() then after(0, Step) end
                return
            end
            draftJob, draftPrepared = nil, input
            if draft and #draft.parts > 0 then Book.SaveDraft(input.owner, key, draft) end
        else
            if Retry() then after(0, Step) end
        end
    end
    draftJob = true
    if after then after(0, Step) else Step() end
end

local function Maintain()
    if InCombatLockdown and InCombatLockdown() then return end
    local now = ns.Now()
    Reading.Settle(now)
    Reading.PrepareDraft()
end
ns.On("SD_WORLD_SETTLED", Maintain)
ns.On("PLAYER_LOGIN", function() ns.Every(60, Maintain) end)
