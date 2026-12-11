-- The selected diary owns literal prose and source bindings, partitioned by
-- character. Callers own composition and treat editions as immutable.
local _, ns = ...
local Book = {}
ns.PublishedBook = Book

local checked = setmetatable({}, { __mode = "k" })
local previews = setmetatable({}, { __mode = "k" })
local viewRevision = 0
local Appended

function Book.ViewRevision()
    return viewRevision
end

local function Root()
    return ns.db and not ns.dbReadOnly and ns.db.publishedBook
end

local function Ownership(owner)
    local root = Root()
    local home = root and root.owners[owner]
    if type(home) == "table" and type(home.editions) == "table" then return home end
end

local function EnsureOwner(owner)
    local home = Ownership(owner)
    if not home then
        home = { editions = {} }
        Root().owners[owner] = home
    end
    return home
end

local function Writable(owner, key)
    return Root() and owner and owner == ns.ownGUID and type(key) == "string" and key ~= ""
end

local function Time(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

local function Scalar(value)
    return type(value) == "string" or type(value) == "boolean"
        or type(value) == "number" and value > -math.huge and value < math.huge
end

local function DenseArray(list)
    if type(list) ~= "table" or #list == 0 then return false end
    local count = 0
    for key in pairs(list) do
        if type(key) ~= "number" or key < 1 or key > #list or key % 1 ~= 0 then return false end
        count = count + 1
    end
    return count == #list
end

local function Fields(fields)
    if fields == nil then return true end
    if not DenseArray(fields) then return false end
    for _, field in ipairs(fields) do
        if type(field) ~= "string" or not (field:match("^%$?%a[%w_.%-]*$")
            or field:match("^%a[%w_.%-]*%.%*%.%a[%w_]*$")) then return false end
    end
    return true
end

local function Covers(text, claims)
    local from = 1
    for _, claim in ipairs(claims) do
        if claim.first > from and text:sub(from, claim.first - 1):find("%S") then return false end
        from = math.max(from, claim.last + 1)
    end
    return not text:sub(from):find("%S")
end

local function ValidClaims(edition, text, claims, support, complete)
    if claims == nil then return complete == nil end
    if not DenseArray(claims) or type(support) ~= "table" then return false end
    local lastFirst = 0
    for _, claim in ipairs(claims) do
        if type(claim) ~= "table" or type(claim.predicate) ~= "string" or type(claim.form) ~= "string"
            or not Time(claim.at) or (claim.through ~= nil and not Time(claim.through))
            or claim.at >= (claim.through or edition.through) or type(claim.knowledge) ~= "string"
            or not Time(claim.first) or claim.first % 1 ~= 0 or not Time(claim.last) or claim.last % 1 ~= 0
            or claim.first < lastFirst or claim.last < claim.first or claim.last > #text
            or type(claim.arguments) ~= "table" or not DenseArray(claim.sources) then return false end
        lastFirst = claim.first
        for key, value in pairs(claim.arguments) do
            if type(key) ~= "string" or not Scalar(value) then return false end
        end
        for _, binding in ipairs(claim.sources) do
            if type(binding) ~= "table" or type(binding.ref) ~= "string" or support[binding.ref] == nil
                or type(binding.version) ~= "string" or type(binding.digest) ~= "string"
                or not Fields(binding.fields) then return false end
            if binding.collection ~= nil then
                if type(binding.collection) ~= "string" or type(binding.match) ~= "table"
                    or next(binding.match) == nil then return false end
                for field, value in pairs(binding.match) do
                    if type(field) ~= "string" or not Scalar(value) then return false end
                end
            elseif binding.match ~= nil then
                return false
            end
        end
    end
    return complete == nil or complete == true and Covers(text, claims)
end

local function IsEdition(edition)
    if type(edition) ~= "table" then return false end
    if checked[edition] ~= nil then return checked[edition] end
    local valid = type(edition.title) == "string" and Time(edition.through) and type(edition.parts) == "table"
        and (edition.titleSupport == nil or type(edition.titleSupport) == "table")
        and (edition.titlePeople == nil or type(edition.titlePeople) == "table")
        and (edition.subjectPeople == nil or type(edition.subjectPeople) == "table")
        and (edition.fallbackTitle == nil or type(edition.fallbackTitle) == "string")
        and ValidClaims(edition, edition.title, edition.titleClaims, edition.titleSupport, edition.titleClaimsComplete)
    local last = 0
    if valid then
        for _, part in ipairs(edition.parts) do
            if type(part) ~= "table" or not Time(part.from) or not Time(part.to)
                or part.from < last or part.from >= part.to or part.to > edition.through or type(part.blocks) ~= "table" then
                valid = false
                break
            end
            last = part.to
            for _, block in ipairs(part.blocks) do
                if type(block) ~= "table" or type(block.text) ~= "string" or type(block.key) ~= "string"
                    or not Time(block.at) or type(block.support) ~= "table" or type(block.people) ~= "table"
                    or type(block.stories) ~= "table"
                    or not ValidClaims(edition, block.text, block.claims, block.support, block.claimsComplete) then
                    valid = false
                    break
                end
            end
            if not valid then break end
        end
    end
    checked[edition] = valid
    return valid
end

local function Copy(value)
    local copy = {}
    for key, field in pairs(value) do copy[key] = field end
    return copy
end

-- The same stable digest is used for legacy and new manuscript supports.
-- Presentation data is not evidence of a change to a recorded fact.
local ignored = { x = true, y = true, display = true, customOf = true }
function Book.Signature(value, people, compareKnowledge, exact)
    local a, b, seen = 0, 0, {}
    local function Add(words)
        for i = 1, #words do
            local byte = words:byte(i)
            a = (a * 131 + byte) % 2147483647
            b = (b * 257 + byte) % 2147483629
        end
    end
    local function Visit(field)
        local kind = type(field)
        if kind == "table" and not seen[field] then
            seen[field] = true
            local keys = {}
            for key, item in pairs(field) do
                local k, t = type(key), type(item)
                if (k == "string" or k == "number") and (exact or not ignored[key]) and not (compareKnowledge and key == "knowledge")
                    and (t == "number" or t == "boolean" or t == "string" or t == "table") then
                    keys[#keys + 1] = key
                end
            end
            table.sort(keys, function(x, y)
                if type(x) ~= type(y) then return type(x) < type(y) end
                return x < y
            end)
            Add("{")
            for _, key in ipairs(keys) do
                Visit(key)
                Visit(field[key])
            end
            Add("}")
            seen[field] = nil
        elseif kind ~= "table" then
            if people and kind == "string" and field:match("^Player%-%d+%-%x+$") then people[field] = true end
            local words = exact and kind == "number" and ("%.17g"):format(field) or tostring(field)
            Add(kind .. #words .. ":" .. words)
        end
    end
    Visit(value)
    return ("%08x%08x"):format(a, b)
end

local function FieldValue(value, path)
    for part in path:gmatch("[^.]+") do value = type(value) == "table" and value[part] or nil end
    return value
end

local function Projection(source, binding)
    if not source then return end
    local selected = source.record
    if binding.collection then
        local target
        local members = FieldValue(selected, binding.collection)
        if type(members) == "table" then
            for _, member in ipairs(members) do
                if type(member) == "table" then
                    local matches = true
                    for field, value in pairs(binding.match) do
                        if member[field] ~= value then matches = false; break end
                    end
                    if matches then
                        if target then return end
                        target = member
                    end
                end
            end
        end
        selected = target
    end
    if not selected then return end
    if not binding.fields then return Book.Signature(selected) end
    local values = {}
    for _, name in ipairs(binding.fields) do
        local row = name:sub(1, 1) == "$"
        local value, path = row and source or selected, row and name:sub(2) or name
        -- Bind an ordered list of gameplay fields without binding unrelated labels on its members.
        local array, field = path:match("^(.-)%.%*%.(%a[%w_]*)$")
        value = FieldValue(value, array or path)
        if field and type(value) == "table" then
            local members = {}
            for i, member in ipairs(value) do members[i] = type(member) == "table" and member[field] or false end
            value = members
        end
        values[name] = value
    end
    return Book.Signature(values)
end

function Book.SourceSignature(owner)
    local resolve = ns.History.Resolver(owner)
    local signatures = {}
    return function(ref, binding)
        if ns.History.IsErased and ns.History.IsErased(owner, ref) then return false end
        if binding then
            local source = resolve(ref)
            -- A live row with an absent or ambiguous member invalidates the
            -- claim. A provisionally unavailable row may merely have aged out.
            return source and (Projection(source, binding) or false)
        end
        if signatures[ref] == nil then
            local source = resolve(ref)
            signatures[ref] = source and Book.Signature(source.record) or false
        end
        return signatures[ref] or nil
    end
end

function Book.Dependencies(owner, refs)
    local resolve = ns.History.Resolver(owner)
    local support, people = {}, {}
    for _, ref in ipairs(refs) do
        local source = resolve(ref)
        if source then
            support[ref] = Book.Signature(source.record, people)
        end
    end
    if owner then people[owner] = nil end
    return support, people
end

-- Descriptions are emitted by the construction that wrote the words. A
-- candidate without exact retained evidence cannot become a certificate.
function Book.Claims(owner, text, descriptions, support, recordRef, resolve, through, requireUniqueWords, checkpoint)
    if not (descriptions and ns.History.Version) then return end
    local claims, search, previous = {}, 1, nil
    resolve = resolve or ns.History.Resolver(owner)
    local missed, placed
    for _, description in ipairs(descriptions) do
        if checkpoint then checkpoint() end
        local words, span = description.words, description.span
        local first, last
        if span then
            -- A position belongs to the exact emitted paragraph. Never
            -- search for the same words elsewhere when that layout changed.
            if type(span) == "table" and span.text == text and Time(span.first) and Time(span.last) and span.first % 1 == 0
                and span.last % 1 == 0 and span.first <= span.last and span.last <= #text
                and (span.first >= search or span == placed and search == span.last + 1)
                and text:sub(span.first, span.last) == words then
                first, last = span.first, span.last
                search, placed = last + 1, span
            end
        elseif previous and not previous.span and previous.words == words and previous.unit == description.unit
            and description.unit then
            first, last = previous.first, previous.last
        elseif type(words) == "string" and #words > 0 then
            first, last = text:find(words, search, true)
            if first and requireUniqueWords then
                -- A live detail may omit a description for an uncertain
                -- clause. An identical phrase must not inherit later proof.
                local anywhere = text:find(words, 1, true)
                if anywhere ~= first or text:find(words, first + 1, true) then first, last = nil, nil end
            end
            if first then search = last + 1 end
        end
        if first and Time(description.at) and (not through or description.at < through) then
            previous = { words = words, first = first, last = last, unit = description.unit, span = span }
            local bindings, knowledge = {}
            for _, source in ipairs(description.sources) do
                if checkpoint then checkpoint() end
                local ref = source.ref or source.record and recordRef and recordRef(source.record)
                local binding = { ref = ref, fields = source.fields, collection = source.collection, match = source.match }
                local live = ref and support[ref] and resolve(ref)
                local digest = live and Projection(live, binding)
                local version, observed
                if digest then version, observed = ns.History.Version(owner, ref) end
                if version and ns.History.ResolveAt
                    and Projection(ns.History.ResolveAt(owner, ref, observed), binding) ~= digest then version = nil end
                if not (digest and version and observed) then break end
                binding.version, binding.digest = version, digest
                bindings[#bindings + 1], knowledge = binding, observed
            end
            if #bindings == #description.sources and knowledge then
                local arguments = Copy(description.arguments or {})
                arguments.owner = owner
                claims[#claims + 1] = { predicate = description.predicate, form = description.form, arguments = arguments,
                    first = first, last = last, at = description.at, through = through, knowledge = knowledge, sources = bindings }
            else
                missed = true
            end
        else
            missed = true
        end
    end
    if #claims > 0 then return claims, not missed and Covers(text, claims) or nil end
end

local function Contradicted(support, signature, claims, complete)
    for _, claim in ipairs(claims or {}) do
        for _, binding in ipairs(claim.sources) do
            local current = signature(binding.ref, binding)
            if current ~= nil and current ~= binding.digest then return true end
        end
    end
    if complete then return false end
    for ref, old in pairs(support or {}) do
        local current = signature(ref)
        -- A missing record may have aged out. Owning erasure operations
        -- explicitly remove text rather than guessing why a source is absent.
        if current ~= nil and current ~= old then return true end
    end
    return false
end

-- Older receipt claims used the item link in their selector. A corrected
-- link can still describe that receipt if the new selector identifies the
-- exact old item unambiguously in the original evidence.
local function EarlierReceipt(binding, prior, claim)
    local current, exact = binding.match, prior.match
    if binding.ref ~= prior.ref or binding.collection ~= "loot" or prior.collection ~= "loot"
        or not current or not exact or type(exact.item) ~= "string"
        or not binding.fields or #binding.fields ~= 1 or binding.fields[1] ~= "item"
        or not prior.fields or #prior.fields ~= 1 or prior.fields[1] ~= "itemID"
        or current.guid ~= exact.guid or current.time ~= exact.time or current.time ~= claim.at
        or type(current.itemID) ~= "number" or current.itemID ~= tonumber(exact.item:match("|Hitem:(%d+)")) then
        return false
    end
    local old = ns.History.ResolveAt(claim.arguments.owner, prior.ref, claim.knowledge)
    return Projection(old, prior) == prior.digest
        and Projection(old, binding) == Book.Signature({ item = exact.item })
end

-- An event keeps its identity when the writer needs fewer fields from it.
-- Keep the source and selected member fixed and allow only fields already
-- covered by the same prior binding. A whole-record binding still matches
-- only a whole-record binding.
local function SameClaimSource(current, prior)
    if current.ref ~= prior.ref or current.collection ~= prior.collection
        or (current.collection and Book.Signature(current.match) ~= Book.Signature(prior.match)) then return false end
    if not current.fields or not prior.fields then return current.fields == prior.fields end
    for _, field in ipairs(current.fields) do
        local found
        for _, selected in ipairs(prior.fields) do
            if selected == field then found = true; break end
        end
        if not found then return false end
    end
    return true
end

local function SupportedBy(candidate, original)
    if type(candidate.support) ~= "table" or next(candidate.support) == nil then return false end
    for ref in pairs(candidate.support) do
        if original.support[ref] == nil then return false end
    end
    if original.claimsComplete then
        if not candidate.claimsComplete then return false end
        for _, claim in ipairs(candidate.claims) do
            local matches
            for _, prior in ipairs(original.claims) do
                if claim.predicate == prior.predicate then
                    matches = true
                    for _, binding in ipairs(claim.sources) do
                        local same
                        for _, source in ipairs(prior.sources) do
                            if SameClaimSource(binding, source)
                                or claim.predicate == "instance.loot-received" and EarlierReceipt(binding, source, prior) then
                                same = true
                                break
                            end
                        end
                        if not same then matches = false; break end
                    end
                    if matches then break end
                end
            end
            if not matches then return false end
        end
    end
    return true
end

local function LiteralRepair(candidate, original)
    if not candidate.claimsComplete or not original.claimsComplete then return candidate end
    local function Units(claims)
        local groups, group = {}, nil
        for _, claim in ipairs(claims) do
            if not group or claim.first ~= group.first or claim.last ~= group.last then
                if group and claim.first <= group.last then return end
                group = { first = claim.first, last = claim.last, claims = {} }
                groups[#groups + 1] = group
            end
            group.claims[#group.claims + 1] = claim
        end
        for _, unit in ipairs(groups) do
            local meanings = {}
            for i, claim in ipairs(unit.claims) do
                local sources = {}
                for j, binding in ipairs(claim.sources) do
                    sources[j] = { binding.ref, binding.digest, binding.fields, binding.collection, binding.match }
                end
                meanings[i] = { claim.predicate, claim.form, claim.at, claim.arguments, sources }
            end
            unit.meaning = Book.Signature(meanings)
        end
        return groups
    end
    local ready, old = Units(candidate.claims), Units(original.claims)
    if not (ready and old) then return candidate end
    local byMeaning, text, claims, from, count = {}, {}, {}, 1, 0
    for _, unit in ipairs(old) do
        if byMeaning[unit.meaning] == nil then byMeaning[unit.meaning] = unit else byMeaning[unit.meaning] = false end
    end
    for _, unit in ipairs(ready) do
        local prefix = candidate.text:sub(from, unit.first - 1)
        local prior = byMeaning[unit.meaning]
        local words = prior and original.text:sub(prior.first, prior.last) or candidate.text:sub(unit.first, unit.last)
        text[#text + 1], text[#text + 2] = prefix, words
        count = count + #prefix
        for _, claim in ipairs(prior and prior.claims or unit.claims) do
            local kept = Copy(claim)
            kept.first, kept.last = count + 1, count + #words
            claims[#claims + 1] = kept
        end
        count, from = count + #words, unit.last + 1
    end
    text[#text + 1] = candidate.text:sub(from)
    local repaired = Copy(candidate)
    repaired.text, repaired.claims = table.concat(text), claims
    return repaired
end

local function FallbackHeading(edition, changed)
    if not changed then return edition end
    local repaired = Copy(edition)
    repaired.title = edition.fallbackTitle or ns.L["Your Diary"]
    repaired.titleSupport, repaired.titlePeople, repaired.titleRoute = nil, nil, nil
    repaired.titleClaims, repaired.titleClaimsComplete = nil, nil
    return repaired
end

function Book.RepairHeading(edition, signature, replacement)
    if not Contradicted(edition.titleSupport, signature, edition.titleClaims, edition.titleClaimsComplete) then return edition end
    local heading = replacement and replacement()
    local prior = { support = edition.titleSupport, claims = edition.titleClaims, claimsComplete = edition.titleClaimsComplete }
    local claims = edition.titleClaims
    -- The original dated heading certificate selected the whole source.
    -- After contradiction, allow a newer writer to narrow that same anchor.
    if claims and #claims == 1 and claims[1].predicate == "heading.anchor" and claims[1].form == "dated-source-anchor" then
        prior.claimsComplete = nil
    end
    if heading and SupportedBy({ support = heading.titleSupport, claims = heading.titleClaims,
        claimsComplete = heading.titleClaimsComplete }, prior) then
        local repaired = Copy(edition)
        repaired.title, repaired.fallbackTitle = heading.title, heading.fallbackTitle
        repaired.titleSupport, repaired.titlePeople, repaired.titleRoute =
            heading.titleSupport, heading.titlePeople, heading.titleRoute
        repaired.titleClaims, repaired.titleClaimsComplete = heading.titleClaims, heading.titleClaimsComplete
        return repaired
    end
    return FallbackHeading(edition, true)
end

local function Revise(edition, remove, rebuild, heading)
    local function PassageKey(block)
        return tostring(block.at) .. "\0" .. block.text .. "\0" .. Book.Signature(block.support)
    end
    local parts
    for k, part in ipairs(edition.parts) do
        local blocks, used, unaffected
        for i, block in ipairs(part.blocks) do
            if remove(block, part) then
                if not blocks then
                    blocks, used = {}, {}
                    for j = 1, i - 1 do blocks[j] = part.blocks[j] end
                    if rebuild then
                        unaffected = {}
                        for _, original in ipairs(part.blocks) do
                            if not remove(original, part) then unaffected[PassageKey(original)] = true end
                        end
                    end
                end
                local first = true
                for _, candidate in ipairs(rebuild and rebuild(part, block) or {}) do
                    if not used[candidate] and type(candidate.text) == "string"
                        and Time(candidate.at) and candidate.at >= part.from and candidate.at < part.to
                        and SupportedBy(candidate, block) and not unaffected[PassageKey(candidate)] then
                        used[candidate] = true
                        candidate = LiteralRepair(candidate, block)
                        if first then
                            candidate = Copy(candidate)
                            candidate.key = block.key
                            first = false
                        end
                        blocks[#blocks + 1] = candidate
                    end
                end
            elseif blocks then
                blocks[#blocks + 1] = block
            end
        end
        if blocks then
            parts = parts or Copy(edition.parts)
            parts[k] = Copy(part)
            parts[k].blocks = blocks
        end
    end
    local result = FallbackHeading(edition, heading)
    if parts then
        if result == edition then result = Copy(edition) end
        result.parts = parts
    end
    return result
end

function Book.RepairEdition(edition, signature, inRange, rebuild, headingInRange, heading)
    local revised = Revise(edition, function(block)
        return (not inRange or inRange(block)) and Contradicted(block.support, signature, block.claims, block.claimsComplete)
    end, rebuild)
    return headingInRange ~= false and Book.RepairHeading(revised, signature, heading) or revised
end

function Book.StartedAt()
    local root = Root()
    return root and root.startedAt
end

function Book.Editions(owner)
    local home = Ownership(owner)
    return home and home.editions
end

function Book.Get(owner, key)
    local editions = Book.Editions(owner)
    local edition = editions and editions[key]
    if IsEdition(edition) then return edition end
end

function Book.FindPassages(owner, query, plain)
    local hits, lower = {}, strlower or string.lower
    local needle = lower(query:gsub("%s+", " "))
    if needle == "" then return hits end
    local signature = Book.SourceSignature(owner)
    for key in pairs(Book.Editions(owner) or {}) do
        local edition = Book.Get(owner, key)
        for _, part in ipairs(edition and edition.parts or {}) do
            for i, block in ipairs(part.blocks) do
                local text = plain(block.text):gsub("%s+", " ")
                local from = lower(text):find(needle, 1, true)
                if from and not Contradicted(block.support, signature, block.claims, block.claimsComplete) then
                    hits[#hits + 1] = { scope = key, block = block, id = key .. ":" .. part.from .. ":" .. i,
                        excerpt = (from > 1 and "…" or "") .. ns.CutBytes(text:sub(from), 100) }
                end
            end
        end
    end
    table.sort(hits, function(a, b)
        if a.block.at ~= b.block.at then return a.block.at > b.block.at end
        return a.id < b.id
    end)
    return hits
end

function Book.SubjectEditions(owner)
    local home = Ownership(owner)
    local subjects = home and home.subjects
    return type(subjects) == "table" and subjects or nil
end

function Book.SubjectGet(owner, key)
    local subjects = Book.SubjectEditions(owner)
    local edition = subjects and subjects[key]
    if IsEdition(edition) then return edition end
end

function Book.InvalidateViews(owner, ref, guid)
    viewRevision = viewRevision + 1
    local diary = ns.UI and ns.UI.YourDiary
    if diary and diary.ClearOutingCopy then diary.ClearOutingCopy() end
    ns.Fire("SD_DIARY_VIEW_INVALIDATED", owner, ref, guid)
end

function Book.RepairApplied(owner)
    ns.Touch()
    Book.InvalidateViews(owner)
end

function Book.SubjectWrite(owner, key, edition, reason)
    if not Writable(owner, key) or not IsEdition(edition) then return false end
    local home = EnsureOwner(owner)
    if type(home.subjects) ~= "table" then home.subjects = {} end
    if home.subjects[key] == edition then return false end
    local undo = type(home.rewriteUndo) == "table" and home.rewriteUndo
    if undo and type(undo.subjectScopes) == "table" and undo.subjectScopes[key]
        and reason ~= "repair" and not Appended(home.subjects[key], edition, true) then home.rewriteUndo = nil end
    home.subjects[key] = edition
    ns.Touch()
    Book.InvalidateViews(owner)
    return true
end

function Book.SubjectReconcile(owner, key, rebuild, rebuildHeading)
    local edition = Book.SubjectGet(owner, key)
    if not edition then return end
    local revised = Book.RepairEdition(edition, Book.SourceSignature(owner), nil, rebuild and function(part, block)
        local replacement = rebuild(part, block, edition)
        if replacement then return { replacement } end
    end, nil, rebuildHeading and function() return rebuildHeading(edition) end)
    if revised ~= edition then Book.SubjectWrite(owner, key, revised, "repair") end
    return revised
end

function Book.Draft(owner, key)
    local home = Ownership(owner)
    local draft = home and home.draft
    if type(draft) == "table" and draft.key == key and IsEdition(draft.edition) then return draft.edition end
end

function Book.SaveDraft(owner, key, edition)
    if not Writable(owner, key) or not IsEdition(edition) then return false end
    EnsureOwner(owner).draft = { key = key, edition = edition }
    return true
end

local function ClearDraft(home, key, through)
    local draft = type(home.draft) == "table" and home.draft
    if draft and draft.key == key and IsEdition(draft.edition) and draft.edition.through <= through then home.draft = nil end
end

function Book.DiscardDraftParts(owner, key, from, to)
    if not Writable(owner, key) then return end
    local edition = Book.Draft(owner, key)
    if not edition then return end
    local parts = {}
    for _, part in ipairs(edition.parts) do
        if part.to <= from or part.from >= to then parts[#parts + 1] = part end
    end
    if #parts == #edition.parts then return end
    if #parts == 0 then
        ClearDraft(Ownership(owner), key, edition.through)
    else
        local remaining = Copy(edition)
        remaining.parts = parts
        Book.SaveDraft(owner, key, remaining)
    end
end

-- Rewrites cover the text up to their preview's horizon. The original
-- prefix is still current while recording only appends to its end.
Appended = function(base, current, allowNotesTail)
    if not base or not current or current.through <= base.through or current.title ~= base.title
        or #current.parts < #base.parts then return false end
    local firstNew = current.parts[#base.parts + 1]
    if firstNew and firstNew.from < base.through or not firstNew and not allowNotesTail then return false end
    for field, value in pairs(base) do
        if field ~= "parts" and field ~= "through" and field ~= "authoredOnly" and current[field] ~= value then return false end
    end
    for field in pairs(current) do
        if field ~= "parts" and field ~= "through" and field ~= "authoredOnly" and base[field] == nil then return false end
    end
    for i, part in ipairs(base.parts) do
        if part ~= current.parts[i] then return false end
    end
    return true
end

local function WithTail(prefix, current)
    if not current or prefix.through == current.through then return prefix end
    local merged = Copy(prefix)
    merged.parts, merged.through = Copy(prefix.parts), current.through
    for _, part in ipairs(current.parts) do
        if part.from >= prefix.through then merged.parts[#merged.parts + 1] = part end
    end
    if #merged.parts > 0 then merged.authoredOnly = nil end
    return merged
end

function Book.Write(owner, key, edition, reason)
    if not Writable(owner, key) or not IsEdition(edition) then return false end
    local active = Book.Get(owner, key)
    if reason == "append" and not Appended(active, edition) then return false end
    if active == edition then return false end
    local home = EnsureOwner(owner)
    home.editions[key] = edition
    ClearDraft(home, key, edition.through)
    if reason ~= "append" and reason ~= "repair" then
        if type(home.undo) == "table" and home.undo.key == key then home.undo = nil end
        if type(home.rewriteUndo) == "table" and type(home.rewriteUndo.scopes) == "table"
            and home.rewriteUndo.scopes[key] then home.rewriteUndo = nil end
    end
    return true
end

local function Replacement(owner, key, replacement, allowNew, subject)
    if not Writable(owner, key) or not IsEdition(replacement) then return end
    local editions = (subject and Book.SubjectEditions or Book.Editions)(owner)
    local base = (subject and Book.SubjectGet or Book.Get)(owner, key)
    if base then
        if base.through ~= replacement.through then return end
    elseif not allowNew or editions and editions[key] ~= nil then
        return
    end
    return { key = key, base = base, replacement = replacement, subject = subject }
end

local function Preview(owner, changes, batch)
    local token = {}
    previews[token] = { book = ns.db, generation = ns.wipeGeneration, owner = owner, changes = changes, batch = batch }
    return token
end

function Book.Preview(owner, key, replacement, allowNew)
    local change = Replacement(owner, key, replacement, allowNew)
    if change then return Preview(owner, { change }, false) end
end

-- Build every scope before putting any change up for approval. Each scope
-- keeps its own horizon and can independently receive later live parts.
function Book.PreviewBatch(owner, requests)
    if type(requests) ~= "table" or #requests == 0 then return end
    for index in pairs(requests) do
        if type(index) ~= "number" or index < 1 or index > #requests or index % 1 ~= 0 then return end
    end
    local changes, datedKeys, subjectKeys = {}, {}, {}
    for i = 1, #requests do
        local request = requests[i]
        if type(request) ~= "table" then return end
        if request.subject ~= nil and request.subject ~= true then return end
        local change = Replacement(owner, request.key, request.edition, request.allowNew, request.subject)
        local keys = request.subject and subjectKeys or datedKeys
        if not change or keys[change.key] then return end
        changes[i], keys[change.key] = change, true
    end
    return Preview(owner, changes, true)
end

local function Current(token)
    local preview = previews[token]
    if not preview or preview.book ~= ns.db or preview.generation ~= ns.wipeGeneration
        or not Writable(preview.owner, preview.changes[1].key) then return end
    local editions = Book.Editions(preview.owner) or {}
    local subjects = Book.SubjectEditions(preview.owner) or {}
    for _, change in ipairs(preview.changes) do
        local target = change.subject and subjects or editions
        local active = (change.subject and Book.SubjectGet or Book.Get)(preview.owner, change.key)
        if not change.base then
            if target[change.key] ~= nil then return end
        elseif active ~= change.base and not Appended(change.base, active, change.subject) then
            return
        end
    end
    return preview, editions, subjects
end

function Book.Valid(token)
    return Current(token) ~= nil
end

function Book.Accept(token)
    local preview, editions, subjects = Current(token)
    if not preview then return false end
    local signature = Book.SourceSignature(preview.owner)
    for _, change in ipairs(preview.changes) do
        local candidate = change.replacement
        if Contradicted(candidate.titleSupport, signature, candidate.titleClaims, candidate.titleClaimsComplete) then return false end
        for _, part in ipairs(candidate.parts) do
            for _, block in ipairs(part.blocks) do
                if Contradicted(block.support, signature, block.claims, block.claimsComplete) then return false end
            end
        end
    end
    local home = Copy(Ownership(preview.owner) or {})
    home.editions = Copy(editions)
    local scopes, subjectScopes = {}, {}
    for _, change in ipairs(preview.changes) do
        local key = change.key
        local prior = { edition = change.base, through = change.replacement.through }
        if change.subject then
            if type(home.subjects) ~= "table" or home.subjects == subjects then home.subjects = Copy(subjects) end
            home.subjects[key] = WithTail(change.replacement, subjects[key])
            subjectScopes[key] = prior
        else
            local accepted = WithTail(change.replacement, editions[key])
            home.editions[key] = accepted
            ClearDraft(home, key, accepted.through)
            scopes[key] = prior
        end
    end
    if preview.batch then
        home.undo, home.rewriteUndo = nil, { scopes = scopes, subjectScopes = next(subjectScopes) and subjectScopes or nil }
    else
        local first = preview.changes[1]
        if first.base then
            home.undo, home.rewriteUndo = { key = first.key, edition = first.base }, nil
        end
    end
    Root().owners[preview.owner] = home
    previews[token] = nil
    ns.Touch()
    if next(subjectScopes) then Book.InvalidateViews(preview.owner) end
    return true
end

function Book.CanUndo(owner, key)
    if not Writable(owner, key) then return false end
    local home = Ownership(owner)
    local undo = home and home.undo
    return type(undo) == "table" and undo.key == key and IsEdition(undo.edition) and Book.Get(owner, key) ~= nil
end

function Book.Undo(owner, key, reconcile)
    if not Book.CanUndo(owner, key) then return false end
    local home = Ownership(owner)
    local edition = WithTail(home.undo.edition, home.editions[key])
    if reconcile then
        edition = reconcile(edition)
        if not IsEdition(edition) then return false end
    end
    edition = Book.RepairEdition(edition, Book.SourceSignature(owner))
    home.editions[key] = edition
    home.undo = nil
    ns.Touch()
    return true
end

local function BatchUndo(owner)
    if not Writable(owner, "book") then return end
    local home = Ownership(owner)
    local undo = home and home.rewriteUndo
    if type(undo) ~= "table" or type(undo.scopes) ~= "table"
        or undo.subjectScopes ~= nil and type(undo.subjectScopes) ~= "table" then return end
    if not next(undo.scopes) and (not undo.subjectScopes or not next(undo.subjectScopes)) then return end
    local function Valid(scopes, get)
        for key, prior in pairs(scopes or {}) do
            local active = get(owner, key)
            if type(prior) ~= "table" or not Time(prior.through) or not active or active.through < prior.through
                or (prior.edition ~= nil and (not IsEdition(prior.edition) or prior.edition.through ~= prior.through)) then
                return false
            end
        end
        return true
    end
    if Valid(undo.scopes, Book.Get) and Valid(undo.subjectScopes, Book.SubjectGet) then return home, undo end
end

function Book.CanUndoBatch(owner)
    return BatchUndo(owner) ~= nil
end

function Book.UndoBatch(owner, reconcile)
    local home, undo = BatchUndo(owner)
    if not home then return false end
    local signature = Book.SourceSignature(owner)
    local changes = {}
    local function Prepare(scopes, store, subject)
        for key, prior in pairs(scopes or {}) do
            local active = store[key]
            local edition
            if prior.edition then
                edition = WithTail(prior.edition, active)
            elseif active.through > prior.through then
                local prefix = { title = active.title, parts = {}, through = prior.through, subjectPeople = active.subjectPeople }
                edition = WithTail(prefix, active)
            end
            if edition and reconcile then
                edition = reconcile(key, edition, prior.through, subject, prior.edition == nil)
                if not IsEdition(edition) then return false end
            end
            if edition then edition = Book.RepairEdition(edition, signature) end
            changes[#changes + 1] = { key = key, active = active, edition = edition, subject = subject }
        end
        return true
    end
    if not Prepare(undo.scopes, home.editions) or not Prepare(undo.subjectScopes, home.subjects, true) then return false end
    local root = Root()
    if not root or root.owners[owner] ~= home or home.rewriteUndo ~= undo then return false end
    for _, change in ipairs(changes) do
        if (change.subject and home.subjects or home.editions)[change.key] ~= change.active then return false end
    end
    local nextHome = Copy(home)
    nextHome.editions = Copy(home.editions)
    if undo.subjectScopes then nextHome.subjects = Copy(home.subjects) end
    for _, change in ipairs(changes) do
        local target = change.subject and nextHome.subjects or nextHome.editions
        target[change.key] = change.edition
    end
    nextHome.rewriteUndo = nil
    root.owners[owner] = nextHome
    ns.Touch()
    if undo.subjectScopes then Book.InvalidateViews(owner) end
    return true
end

local function InvalidatePreviews()
    for token in pairs(previews) do previews[token] = nil end
    local diary = ns.UI and ns.UI.YourDiary
    if diary and diary.ClearBookRewritePreview then diary.ClearBookRewritePreview() end
end

function Book.Delete(owner)
    local root = Root()
    if not root or not owner then return end
    local home = Ownership(owner)
    local subjects = {}
    for key, edition in pairs(home and type(home.subjects) == "table" and home.subjects or {}) do
        if IsEdition(edition) then
            local remaining = Revise(edition, function(block) return block.route == true end, nil, edition.titleRoute == true)
            if edition.authoredOnly then subjects[key] = remaining end
            for _, part in ipairs(remaining.parts) do
                if #part.blocks > 0 then
                    subjects[key] = remaining
                    break
                end
            end
        end
    end
    root.owners[owner] = next(subjects) and { editions = {}, subjects = subjects } or nil
    InvalidatePreviews()
    Book.InvalidateViews(owner)
end

local function Filter(home, remove, heading, subject, rebuild)
    if type(home) ~= "table" or type(home.editions) ~= "table" then return end
    -- The live draft can be regenerated from the retained sources.
    home.draft = nil
    local function Sanitized(edition)
        if IsEdition(edition) then return Revise(edition, remove, rebuild, heading(edition)) end
    end
    for key, edition in pairs(home.editions) do home.editions[key] = Sanitized(edition) end
    if type(home.subjects) == "table" then
        for key, edition in pairs(home.subjects) do
            home.subjects[key] = not (subject and subject(key, edition)) and Sanitized(edition) or nil
        end
    end
    -- Scrub dormant revisions as well as active publications. Safe wording
    -- remains eligible for undo without resurrecting removed evidence.
    local undo = type(home.undo) == "table" and home.undo
    local prior = undo and Sanitized(undo.edition)
    home.undo = prior and { key = undo.key, edition = prior } or nil
    local batch = type(home.rewriteUndo) == "table" and home.rewriteUndo
    local function SanitizeScopes(source, active)
        if type(source) ~= "table" then return end
        local scopes = {}
        for key, scope in pairs(source) do
            if type(scope) ~= "table" or scope.edition and not IsEdition(scope.edition) then return end
            if active and active[key] then
                scopes[key] = { through = scope.through, edition = Sanitized(scope.edition) }
            end
        end
        return scopes
    end
    if batch then
        local scopes = SanitizeScopes(batch.scopes, home.editions)
        local subjectScopes = SanitizeScopes(batch.subjectScopes, home.subjects)
        if scopes and (batch.subjectScopes == nil or subjectScopes) then
            home.rewriteUndo = { scopes = scopes, subjectScopes = subjectScopes }
        else home.rewriteUndo = nil end
    end
end

local erasureRepairs = {}

function Book.RegisterErasureRepair(form, repair)
    erasureRepairs[form] = repair
end

function Book.InvalidateSource(owner, ref, erase)
    if type(ref) ~= "string" then return end
    if erase and ns.History.EraseRevision then ns.History.EraseRevision(owner, ref) end
    local home = Ownership(owner)
    if home then
        local prefix = ref:match("^trade:%d+$") and ref .. ":"
        local function Matches(source)
            if source == ref then return true end
            if prefix and type(source) == "string" and source:sub(1, #prefix) == prefix then
                local child = source:sub(#prefix + 1)
                return child:match("^given:%d+$") or child:match("^received:%d+$")
            end
        end
        local function Uses(sources)
            for source in pairs(sources or {}) do
                if Matches(source) then return true end
            end
            return false
        end
        -- A narrower reading must still have its own surviving certificate.
        -- Failures and old editions retain the original fail-closed removal.
        local function Rebuild(part, block)
            local lead = block.claims and block.claims[1]
            local repair = lead and erasureRepairs[lead.form]
            if repair then
                local ok, replacements = pcall(repair, owner, part, block, Matches)
                if ok and type(replacements) == "table" then return replacements end
            end
            local meaning = ns.CompositionalMeaning
            if meaning and meaning.ForgetBlock then
                local ok, replacements = pcall(meaning.ForgetBlock, owner, part, block, Matches)
                if ok and type(replacements) == "table" then return replacements end
            end
        end
        Filter(home, function(block) return Matches(block.source) or Uses(block.support) end,
            function(edition) return Uses(edition.titleSupport) end, nil, erase and Rebuild or nil)
    end
    InvalidatePreviews()
    Book.InvalidateViews(owner, ref)
end

ns.RegisterStore("published book", function(guid)
    InvalidatePreviews()
    local root = Root()
    if not root then return end
    if not guid then
        root.owners = {}
        Book.InvalidateViews()
        return
    end
    root.owners[guid] = nil
    for _, home in pairs(root.owners) do
        Filter(home, function(block) return block.people[guid] == true end,
            function(edition) return edition.titlePeople and edition.titlePeople[guid] == true end,
            function(_, edition) return type(edition) == "table" and type(edition.subjectPeople) == "table"
                and edition.subjectPeople[guid] == true end)
    end
    Book.InvalidateViews(nil, nil, guid)
end)
