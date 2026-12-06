-- The reader supplies actual candidates, decisions and dated rows. Keep this
-- reporting logic outside the shipped addon and do not infer links from prose.
local Decisions = {}
local Trace = {}
Trace.__index = Trace

function Decisions.New(ns)
    return setmetatable({ ns = ns, candidates = {}, byEpisode = {}, details = {}, lines = {},
        byID = {}, byRef = {}, byRecord = {}, joined = {} }, Trace)
end

function Trace:Candidate(episode, reason)
    local entry = { episode = episode, decision = reason, links = {} }
    self.candidates[#self.candidates + 1], self.byEpisode[episode] = entry, entry
end

function Trace:Decision(episode, reason)
    local entry = self.byEpisode[episode]
    if entry then entry.decision = reason end
end

function Trace:Composition(episode, reason)
    local entry = self.byEpisode[episode]
    if entry then entry.composition = reason end
end

function Trace:Detail(phase, key, moments)
    self.ns.ListFor(self.details, phase)[key] = moments
end

function Trace:DetailMoments(phase, key)
    return self.details[phase] and self.details[phase][key]
end

local function Ref(ns, value)
    local record = ns.UI.JourneyText.Narrative.Source(value)
    if type(record) ~= "table" then return end
    return ns.History.RefFor(ns.ownGUID, record) or ns.History.Ref(record)
        or type(record.id) == "string" and record.id:match("^chronicle:") and record.id or nil
end

local function Unique(list, value)
    if not value then return end
    for _, old in ipairs(list) do if value == old then return end end
    list[#list + 1] = value
end

local function BoundMember(ns, binding)
    if not (binding.collection and binding.match and next(binding.match)) then return end
    local record = ns.UI.JourneyText.Narrative.Source(binding.record)
    if not record and binding.ref then
        local row = ns.History.Resolve(ns.ownGUID, binding.ref)
        record = row and row.record
    end
    local collection = record and record[binding.collection]
    local found
    for _, member in ipairs(type(collection) == "table" and collection or {}) do
        if type(member) == "table" then
            local exact = true
            for key, value in pairs(binding.match) do
                if member[key] ~= value then exact = false; break end
            end
            if exact then
                if found then return end
                found = member
            end
        end
    end
    return found
end

function Trace:Row(item, copied)
    local ns, source, block = self.ns, item.decisionSources or {}, item.publishedBlock
    local episodes, ids, refs, members = {}, {}, {}, {}
    for _, beat in ipairs(source.moments or {}) do
        local candidate = self.byEpisode[beat]
        if candidate then Unique(episodes, candidate) end
        Unique(ids, beat.id)
        for _, record in ipairs(beat.records or {}) do
            Unique(refs, Ref(ns, record))
        end
    end
    for _, id in ipairs(block and block.stories or {}) do Unique(ids, id) end
    Unique(ids, item.readBlock)
    Unique(ids, item.encounter and item.encounter.ref)
    local claims = block and block.claims or not block and (source.claims or item.detailEvidence and item.detailEvidence.claims)
    for _, claim in ipairs(claims or {}) do
        for _, binding in ipairs(claim.sources or {}) do
            Unique(refs, binding.ref or Ref(ns, binding.record))
            if binding.collection then Unique(members, BoundMember(ns, binding)) end
        end
    end
    Unique(refs, Ref(ns, source.origin))
    Unique(refs, item.copySource)
    local index = #self.lines + 1
    self.lines[index] = { section = item.expandedDetail and "details" or "main",
        text = self.ns.UI.YourDiary.PlainOutingText(item.text), at = item.detailAt or item.readSourceAt or item.readAt,
        copied = not not copied, settled = block ~= nil, sources = refs }
    for _, entry in ipairs(episodes) do entry.links[index] = true end
    self.joined[index] = (#(source.moments or {}) > 1 or block and #block.stories > 1) or nil
    for _, id in ipairs(ids) do ns.ListFor(self.byID, id)[index] = true end
    for _, ref in ipairs(refs) do ns.ListFor(self.byRef, ref)[index] = true end
    for _, member in ipairs(members) do ns.ListFor(self.byRecord, member)[index] = true end
end

local function AddLinks(links, source)
    for index in pairs(source or {}) do links[index] = true end
end

local function Place(trace, moment, direct, source, decision, composition, selected)
    local main, detail, sourceMain, sourceDetail
    for index in pairs(direct) do moment.lines[#moment.lines + 1] = index end
    table.sort(moment.lines)
    local sourceLines = {}
    for index in pairs(source) do
        if not direct[index] then sourceLines[#sourceLines + 1] = index end
    end
    table.sort(sourceLines)
    for _, index in ipairs(moment.lines) do
        if trace.lines[index].section == "main" then
            main = main or index
        else
            detail = detail or index
        end
    end
    for _, index in ipairs(sourceLines) do
        if trace.lines[index].section == "main" then sourceMain = true else sourceDetail = true end
    end
    if main then
        moment.destination = "main"
        moment.reason = trace.lines[main].settled and "settled-passage"
            or trace.joined[main] and "combined-in-scene"
            or selected and decision or "record-used-in-main"
    elseif detail then
        moment.destination = "details"
        moment.reason = composition or (not selected and decision) or "recorded-detail"
    elseif (sourceMain or sourceDetail) and decision ~= "record-claimed-by-another-story" then
        moment.destination = sourceMain and "main" or "details"
        moment.reason = sourceMain and "record-used-in-main" or composition or decision or "recorded-detail"
    else
        moment.destination = "omitted"
        moment.reason = composition or (not selected and decision)
            or (selected and "selected-without-attributed-line" or "no-attributed-line")
    end
    moment.selection = decision
    moment.sourceLines = #sourceLines > 0 and sourceLines or nil
end

function Trace:Finish()
    if not self.from then return end -- Older addon revisions do not expose the trace hooks.
    local moments, represented = {}, {}
    local byID, byRef = self.byID, self.byRef
    for _, entry in ipairs(self.candidates) do
        local episode = entry.episode
        local direct, source, refs = entry.links, {}, {}
        if entry.decision ~= "duplicate-candidate" then AddLinks(direct, byID[episode.id]) end
        for _, record in ipairs(episode.records or {}) do Unique(refs, Ref(self.ns, record)) end
        -- A shared record can be used by another candidate. Report that as
        -- record use only for the candidate's primary record and only when
        -- the candidate was not expressly hidden or rejected as a duplicate.
        if not (entry.decision == "duplicate-candidate" or entry.decision == "hidden-by-reader"
            or entry.decision == "record-hidden-by-reader" or entry.decision == "related-story-hidden"
            or entry.decision == "support-hidden-by-reader") then
            AddLinks(source, byRef[refs[1]])
            local primary = self.ns.UI.JourneyText.Narrative.Source(episode.records and episode.records[1])
            AddLinks(direct, self.byRecord[primary])
        end
        if not self.contains or self.contains(episode.at) or next(direct) then
            local moment = { id = episode.id, title = episode.title, kind = episode.kind, at = episode.at,
                score = episode.interestScore, sources = refs, lines = {} }
            Place(self, moment, direct, source, entry.decision, entry.composition, episode.chosen)
            moments[#moments + 1] = moment
            if refs[1] then represented[refs[1]] = true end
        end
    end

    local range = self.dateRange or self
    local cursor
    repeat
        local page = self.ns.History.Query(self.ns.ownGUID, { from = range.from, to = range.to, checkpoint = false, cursor = cursor })
        for _, row in ipairs(page.rows) do
            if row.ref and not represented[row.ref] and row.at >= range.from
                and (not self.contains or self.contains(row.at)) then
                local record = row.record
                local moment = { id = row.ref, at = row.at, kind = row.kind, domain = row.domain,
                    title = record.title or record.name or record.subZone, sources = { row.ref }, lines = {} }
                Place(self, moment, {}, byRef[row.ref] or {}, row.hidden and "record-hidden-by-reader" or nil)
                if moment.destination == "omitted" and not row.hidden then moment.reason = "no-story-candidate-or-attributed-line" end
                moments[#moments + 1] = moment
                represented[row.ref] = true
            end
        end
        cursor = page.cursor
    until not cursor

    local order = {}
    for i, moment in ipairs(moments) do order[moment] = i end
    table.sort(moments, function(a, b) return a.at < b.at or a.at == b.at and order[a] < order[b] end)
    return { moments = moments, lines = self.lines }
end

function Decisions.Markdown(result)
    local lines = {}
    for i, outing in ipairs(result.outings) do
        local day = outing.reading and outing.reading.date or date("%Y-%m-%d", outing.at)
        lines[#lines + 1] = ("## Outing %d · %s"):format(i, day)
        local trace = outing.decisionTrace
        if trace then
            for _, moment in ipairs(trace.moments) do
                local title = moment.title or moment.id or moment.kind
                lines[#lines + 1] = ("- %s · **%s** · %s · %s (%s)"):format(date("%H:%M:%S", moment.at),
                    moment.destination, title, moment.reason, moment.id or moment.kind)
                if moment.selection and moment.selection ~= moment.reason then
                    lines[#lines + 1] = "  - Selection · " .. moment.selection
                end
                for _, index in ipairs(moment.lines) do
                    local line = trace.lines[index]
                    lines[#lines + 1] = ("  - %s%s · %s"):format(line.section, line.copied and "" or " (reader only)", line.text)
                end
                for _, index in ipairs(moment.sourceLines or {}) do
                    local line = trace.lines[index]
                    lines[#lines + 1] = ("  - %s evidence · %s"):format(line.section, line.text)
                end
            end
        else
            lines[#lines + 1] = "This addon revision does not expose a decision trace."
        end
        lines[#lines + 1] = ""
    end
    return table.concat(lines, "\n")
end

return Decisions
