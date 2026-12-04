local _, ns = ...
local Sources = { MAX_NOTE_BYTES = 8000 }
ns.ReadingSources = Sources

local sessions = setmetatable({}, { __mode = "k" })
local Lower = strlower or string.lower

local function Text(value, limit)
    value = ns.Plain(value)
    if type(value) ~= "string" or not value:find("%S") then return end
    if limit then return ns.CutBytes(value, limit) end
    return value
end

local entities = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }

-- Item-text may be SimpleHTML. Preserve the wording and layout breaks in
-- plain text, so the reader, finder and local Copy use the same material.
local function SourceText(value, kind)
    local words = Text(value)
    if not words then return end
    words = words:gsub("\r\n?", "\n")
    if kind == "page" and words:find("^%s*<[Hh][Tt][Mm][Ll][%s>]") then
        words = words:gsub("<(/?)([%a%d]+)[^>]*>", function(close, tag)
            tag = tag:lower()
            if tag == "br" then return "\n" end
            if close == "/" and (tag == "p" or tag:match("^h[1-3]$")) then return "\n\n" end
            return ""
        end):gsub("&(%a+);", function(name) return entities[name] end)
        words = words:gsub("[ \t]*\n[ \t]*", "\n"):gsub("\n\n\n+", "\n\n")
            :gsub("^%s+", ""):gsub("%s+$", "")
    end
    words = words:gsub("||", "\001"):gsub("|H.-|h(.-)|h", "%1")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
        :gsub("|[TA].-|[ta]", ""):gsub("|n", "\n"):gsub("\001", "|")
    return Text(words)
end

local function Positive(value)
    value = ns.Plain(value)
    if type(value) == "number" and value > 0 and value % 1 == 0 then return value end
end

local function Where(value)
    value = ns.Plain(value)
    if type(value) ~= "table" then return {} end
    return {
        mapID = Positive(value.mapID), instanceID = Positive(value.instanceID),
        zone = Text(value.zone, 250), subZone = Text(value.subZone, 250),
    }
end

local function Home(viewer, create)
    viewer = ns.SafeGUID(viewer)
    if not viewer or viewer ~= ns.ownGUID then return end
    local profiles = ns.ReadingSourcesSaved(create)
    if not profiles then return end
    -- Check the owner even if the character file has been restored or copied.
    if profiles.owner == nil and create then
        profiles.owner, profiles.lastID = viewer, 0
        profiles.fragments, profiles.groups, profiles.editions, profiles.notes = {}, {}, {}, {}
    end
    if profiles.owner == viewer and type(profiles.fragments) == "table"
        and type(profiles.groups) == "table" and type(profiles.editions) == "table"
        and type(profiles.notes) == "table" and type(profiles.lastID) == "number" then return profiles end
end

local function Changed()
    ns.Touch()
    ns.Fire("SD_READING_SOURCES_CHANGED")
end

local function NextID(home)
    home.lastID = home.lastID + 1
    return home.lastID
end

local function Snapshot(fragment)
    local copy = {}
    for key, value in pairs(fragment) do
        if key ~= "anchors" then copy[key] = value end
    end
    copy.where = Where(fragment.where)
    return copy
end

local function Visible(fragment, through, throughID)
    return fragment and through and fragment.at <= through and (not throughID or fragment.id < throughID)
end

local function Cutoff(through)
    local now = ns.Now()
    if through == nil then return now end
    through = Positive(through)
    if through then return math.min(through, now) end
end

local function InBook(note)
    return note and note.shared == (ns.diaryShared == true)
end

local function EditionKey(data, fragment)
    local identity = Text(data.identity, 250)
    if not identity then return end
    local key = {}
    for i, value in ipairs({ identity, fragment.locale or "", fragment.title or "", fragment.creator or "",
        Text(data.edition, 80) or "", fragment.material or "" }) do
        key[i] = #value .. ":" .. value
    end
    return table.concat(key)
end

local function Same(a, b)
    return a and a.page == b.page and a.terminal == b.terminal and a.text == b.text
        and a.title == b.title and a.creator == b.creator and a.material == b.material
        and a.speaker == b.speaker and a.encounter == b.encounter and a.choice == b.choice and a.step == b.step
end

local function Capture(session, data, kind)
    if type(session) ~= "table" or type(data) ~= "table" then return end
    local words, page = SourceText(data.text, kind), Positive(data.page)
    if not words or (kind == "page" and not page) then return end
    local home = Home(ns.ownGUID, true)
    if not home then return end
    local fragment = {
        kind = kind, text = words, at = Cutoff(ns.Plain(data.at)) or ns.Now(),
        locale = Text(data.locale, 12), where = Where(data.where),
    }
    if kind == "page" then
        fragment.title, fragment.page, fragment.terminal = Text(data.title, 500), page, ns.Plain(data.terminal) == true
        fragment.creator, fragment.material = Text(data.creator, 250), Text(data.material, 100)
    else
        fragment.speaker, fragment.encounter = Text(data.speaker, 250), Text(data.encounter, 250)
        fragment.choice, fragment.step = Text(data.choice, 500), Positive(data.step)
    end

    local edition = kind == "page" and EditionKey(data, fragment) or nil
    local opened = sessions[session]
    if not opened or opened.home ~= home or opened.kind ~= kind or opened.locale ~= fragment.locale
        or opened.edition ~= edition or (opened.group and not home.groups[opened.group]) then
        opened = { home = home, kind = kind, locale = fragment.locale, edition = edition, pages = {} }
        sessions[session] = opened
    end
    local previous = kind == "page" and opened.pages[page] or opened.last
    if Same(home.fragments[previous], fragment) then return previous end

    local id = NextID(home)
    local groupID = opened.group or (edition and home.editions[edition]) or id
    local group = home.groups[groupID]
    if not group then
        group = { ids = {}, edition = edition }
        home.groups[groupID] = group
        if edition then home.editions[edition] = groupID end
    end
    fragment.id, fragment.group, fragment.order = id, groupID, #group.ids + 1
    group.ids[#group.ids + 1] = id
    home.fragments[id], opened.group, opened.last = fragment, groupID, id
    if kind == "page" then opened.pages[page] = id end

    Changed()
    return id
end

function Sources.CapturePage(session, data) return Capture(session, data, "page") end
function Sources.CaptureDialogue(session, data) return Capture(session, data, "dialogue") end

function Sources.Ref(id) return "reading-source:" .. id end

function Sources.Has(viewer, id)
    local home = Home(viewer)
    return Visible(home and home.fragments[Positive(id)], ns.Now()) and true or false
end

function Sources.HasEntries(viewer)
    local home, now = Home(viewer), ns.Now()
    for _, fragment in pairs(home and home.fragments or {}) do
        if fragment.at <= now then return true end
    end
    for _, note in pairs(home and home.notes or {}) do
        if InBook(note) and note.at <= now then return true end
    end
    return false
end

function Sources.VisitAnchors(viewer, now, visit)
    local home = Home(viewer)
    local book = ns.diaryShared and "shared" or "private"
    for _, fragment in pairs(home and home.fragments or {}) do
        if fragment.at <= now then
            -- An acquired source is its own observation. Its reference can
            -- survive deleting the road or opening the other diary.
            fragment.anchors = fragment.anchors or {}
            fragment.anchors[book] = fragment.anchors[book] or ns.NewJourneyID()
            visit(fragment.at, fragment.where.mapID, fragment.where.subZone, fragment.anchors[book])
        end
    end
    -- If a document was the only observation in an outing, removing it
    -- must not strand the player's own note or reintroduce the old source.
    for _, note in pairs(home and home.notes or {}) do
        if InBook(note) and note.at <= now then visit(note.outingAt, nil, nil, note.anchorID) end
    end
end

function Sources.Read(viewer, id, through, throughID)
    local home = Home(viewer)
    local selected = home and home.fragments[Positive(id)]
    if throughID ~= nil and not Positive(throughID) then return end
    through, throughID = Cutoff(through), Positive(throughID)
    if not Visible(selected, through, throughID) then return end
    local group = home.groups[selected.group]
    if not group then return end

    local fragments, pages, ending, count, highest, conflict = {}, {}, nil, 0, 0, false
    for _, member in ipairs(group.ids) do
        local fragment = home.fragments[member]
        if Visible(fragment, through, throughID) then
            if not fragment.page then
                fragments[#fragments + 1] = fragment
            else
                local previous = pages[fragment.page]
                if not previous then count = count + 1 end
                if not previous or fragment.at >= previous.at then pages[fragment.page] = fragment end
                highest = math.max(highest, fragment.page)
                if fragment.terminal then
                    if ending and ending ~= fragment.page then conflict = true end
                    ending = fragment.page
                end
            end
        end
    end
    if selected.page then
        pages[selected.page] = selected
        for _, fragment in pairs(pages) do fragments[#fragments + 1] = fragment end
        table.sort(fragments, function(a, b) return a.page < b.page end)
    end
    if conflict or (ending and highest > ending) then ending = nil end
    for i, fragment in ipairs(fragments) do fragments[i] = Snapshot(fragment) end
    return {
        selected = Snapshot(selected), fragments = fragments, ending = ending,
        complete = ending ~= nil and count == ending,
    }
end

local function Latest(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return a.id > b.id
end

local function Contains(value, query)
    return value and Lower(value:gsub("%s+", " ")):find(query, 1, true)
end

function Sources.Search(viewer, query, through)
    local home, result = Home(viewer), {}
    query = Lower((Text(query, 250) or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
    through = Cutoff(through)
    for _, group in pairs(home and home.groups or {}) do
        local match
        for _, id in ipairs(group.ids) do
            local f = home.fragments[id]
            if Visible(f, through) and (not match or Latest(f, match))
                and (query == "" or Contains(f.text, query) or Contains(f.title, query) or Contains(f.speaker, query)
                or Contains(f.where.zone, query) or Contains(f.where.subZone, query)) then match = f end
        end
        if match then result[#result + 1] = Snapshot(match) end
    end
    table.sort(result, Latest)
    return result
end

local function ValidOuting(viewer, outing)
    return outing and outing.owner == viewer and outing.book == ns.db and outing.wipeGeneration == ns.wipeGeneration
        and type(outing.from) == "number" and type(outing.to) == "number"
end

local function During(outing, at)
    if at < outing.from or at >= outing.to then return false end
    for _, range in ipairs(outing.ranges or {}) do
        if at >= range.from and at < range.to then return true end
    end
    return false
end

function Sources.ForOuting(viewer, outing)
    local home, result = Home(viewer), {}
    if not home or not ValidOuting(viewer, outing) then return result end
    local now = ns.Now()
    for _, fragment in pairs(home.fragments) do
        if fragment.at <= now and During(outing, fragment.at) then result[#result + 1] = Snapshot(fragment) end
    end
    table.sort(result, Latest)
    return result
end

local function NoteText(text)
    text = Text(text)
    if text and #text <= Sources.MAX_NOTE_BYTES then return text end
end

local function NoteSnapshot(viewer, home, note)
    local sourceID = note.sourceID
    if not Visible(home.fragments[sourceID], note.at, note.id) or viewer ~= home.owner then sourceID = nil end
    return { id = note.id, at = note.at, sourceID = sourceID, text = note.text,
        editedAt = note.editedAt, originalText = note.originalText }
end

function Sources.NotesForOuting(viewer, outing)
    local home, result = Home(viewer), {}
    if not home or not ValidOuting(viewer, outing) or not outing.ref then return result end
    local now = ns.Now()
    for _, note in pairs(home.notes) do
        if InBook(note) and note.at <= now and (note.outingRef == outing.ref or (outing.aliases and note.anchorID
            and outing.aliases[note.anchorID])) and During(outing, note.outingAt) then
            result[#result + 1] = NoteSnapshot(viewer, home, note)
        end
    end
    table.sort(result, Latest)
    return result
end

function Sources.AddNote(viewer, outing, sourceID, text)
    local home = Home(viewer)
    local source = home and home.fragments[Positive(sourceID)]
    local at = ns.Now()
    text = NoteText(text)
    if not text or not Visible(source, at) or not ValidOuting(viewer, outing) or not outing.ref then return end
    local id = NextID(home)
    local note = { id = id, at = at, outingAt = outing.from, outingRef = outing.ref,
        anchorID = tonumber(outing.ref:match("^e:(%d+)$")), sourceID = source.id, text = text, shared = ns.diaryShared == true }
    home.notes[id] = note
    Changed()
    return NoteSnapshot(viewer, home, note)
end

function Sources.EditNote(viewer, id, text)
    local home = Home(viewer)
    local note = home and home.notes[Positive(id)]
    text = NoteText(text)
    if not InBook(note) or not text then return false end
    if note.text ~= text then
        note.originalText, note.editedAt, note.text = note.originalText or note.text, ns.Now(), text
        Changed()
    end
    return true
end

function Sources.DeleteNote(viewer, id)
    local home = Home(viewer)
    local note = home and home.notes[Positive(id)]
    if not InBook(note) then return false end
    home.notes[id] = nil
    Changed()
    return true
end

function Sources.DeleteSource(viewer, id)
    local home = Home(viewer)
    local fragment = home and home.fragments[Positive(id)]
    if not fragment then return false end
    local group = home.groups[fragment.group]
    if not group then return false end
    local removed = {}
    for _, member in ipairs(group.ids) do
        home.fragments[member] = nil
        removed[Sources.Ref(member)] = true
    end
    home.groups[fragment.group] = nil
    if group.edition then home.editions[group.edition] = nil end
    for _, note in pairs(home.notes) do
        if note.sourceID and not home.fragments[note.sourceID] then note.sourceID = nil end
    end
    ns.Fire("SD_DIARY_FACTS_CHANGED", viewer, removed)
    Changed()
    return true
end

ns.RegisterStore("acquired reading sources", function(guid)
    if guid and guid ~= ns.ownGUID then return end
    local home = Home(ns.ownGUID)
    if not home then return end
    wipe(home.fragments)
    wipe(home.groups)
    wipe(home.editions)
    wipe(home.notes)
    Changed()
end)
