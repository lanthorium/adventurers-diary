-- Replay one revision through normal addon settlement, reader rows, and Copy.
-- The input is a fictional outing and its authored note.
local Proof = {}
local NOTE = "I marked the bend in the road. | Remember this."
local ORIGINAL = "Dark Iron Lookout"
local CORRECTED = "Dark Iron Sentry"

local function Snapshot(value)
    local kind = type(value)
    if kind ~= "table" then
        assert(kind == "string" or kind == "number" or kind == "boolean", "expected saved data")
        local text = kind == "number" and ("%.17g"):format(value) or tostring(value)
        return kind .. #text .. ":" .. text
    end
    local fields = {}
    for key, field in pairs(value) do fields[#fields + 1] = Snapshot(key) .. Snapshot(field) end
    table.sort(fields)
    return "{" .. table.concat(fields) .. "}"
end

local function Contains(text, phrase)
    return text:find(phrase, 1, true) ~= nil
end

local function CopyReading(fixture, capture, key, expanded)
    local ns = capture.ns
    local diary = ns.UI.YourDiary
    local copied, page = fixture.Copy(ns, capture.start, expanded)
    local entry = page.recap.entries[page.open]
    assert(ns.JourneyDays.OutingRef(entry.outings[page.piece]) == key, "Copy lost the outing anchor")
    local rows, detailHeading = {}, false
    for _, row in ipairs(page.items) do
        if row.note or row.readBlock and not row.action or row.publishedHeading then
            if row.expandedDetail and not detailHeading then
                rows[#rows + 1] = ns.L["Details"]
                detailHeading = true
            end
            rows[#rows + 1] = diary.PlainOutingText(row.text)
        end
    end
    assert(copied:match("^.-\n\n(.*)$") == table.concat(rows, "\n\n"), "Copy differs from its reading rows")
    assert(Contains(copied, NOTE), "the authored note did not survive verbatim")
    return copied
end

local function EditionBlocks(edition, source, selected)
    local blocks = {}
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            local dependsOnSource = block.support[source] ~= nil
            if dependsOnSource == selected then
                blocks[#blocks + 1] = Snapshot({ from = part.from, block = block })
            end
        end
    end
    return blocks
end

local function Seal(ns, mock, key)
    local reading, book = ns.UI.YourDiary.BookText, ns.PublishedBook
    local sitting = assert(ns.Sittings.List(ns.Journey.Mine())[1])
    mock.now = sitting.to + ns.Sittings.GAP + 119
    reading.Settle(mock.now)
    assert(not book.Get(ns.ownGUID, key), "the draft settled before the allowance")
    mock.now = mock.now + 1
    reading.Settle(mock.now)
    return assert(book.Get(ns.ownGUID, key), "the closed outing did not settle")
end

local function Read(root, fixture, mock, addonRoot)
    local capture = fixture.Capture(mock, addonRoot or root, root, "publication")
    local ns, start = capture.ns, capture.start
    local owner, days, book = ns.ownGUID, ns.JourneyDays, ns.PublishedBook
    local index = days.Build(capture.journey, ns.JourneyRecap.Context(owner, mock.now))
    local entry, position = days.OutingAt(index, start + 1)
    local key = assert(days.OutingRef(entry.outings[position]), "the outing has no stable key")
    assert(ns.JournalMemories.SetOutingNote(owner, entry.day, start, NOTE, key), "write the authored note")
    local aid, source
    for _, fight in ipairs(capture.observations.fights) do
        for _, deed in ipairs(fight.aids or {}) do
            if deed.name == ORIGINAL then
                aid = deed
                source = assert(ns.UI.YourDiary.BookText.Source(fight.diaryRecordID))
            end
        end
    end
    assert(aid, "the source deed was not captured")

    local sealed = Seal(ns, mock, key)
    local first = CopyReading(fixture, capture, key, false)
    local expanded = CopyReading(fixture, capture, key, true)
    assert(Contains(first, ORIGINAL) and (Contains(first, "turned") or Contains(first, "handed")),
        "a required result is missing from the first seal: " .. first)
    local affected = EditionBlocks(sealed, source, true)
    local unaffected = EditionBlocks(sealed, source, false)
    assert(#affected > 0 and #unaffected > 0, "the corrected deed must have dependent and independent blocks")
    assert(CopyReading(fixture, capture, key, false) == first, "ordinary Copy changed the sealed wording")
    assert(book.Get(owner, key) == sealed, "ordinary Copy replaced the edition")

    -- Correct just the enemy label on the same recorded deed. The observed
    -- actor, recipient, action, time, and encounter identity remain intact.
    aid.name = CORRECTED
    ns.Journey.Touch()
    local repaired = CopyReading(fixture, capture, key, false)
    local repairedExpanded = CopyReading(fixture, capture, key, true)
    local edition = assert(book.Get(owner, key))
    assert(edition ~= sealed and edition.title == sealed.title and edition.through == sealed.through,
        "factual repair changed the scope or did not replace the edition")
    assert(Contains(repaired, CORRECTED) and not Contains(repaired, ORIGINAL), "the replacement lost or retained the wrong claim")
    assert(Snapshot(EditionBlocks(edition, source, false)) == Snapshot(unaffected),
        "the correction rewrote unrelated published blocks or moved their anchors")
    assert(repaired == first:gsub(ORIGINAL, CORRECTED), "repair changed something other than the corrected label")
    assert(repairedExpanded == expanded:gsub(ORIGINAL, CORRECTED), "repair changed unrelated expanded detail")
    assert(#capture.errors == 0, capture.errors[1])
    return { facts = capture.facts, main = first, expanded = expanded,
        repaired = repaired, repairedExpanded = repairedExpanded, changed = #affected, preserved = #unaffected }
end

function Proof.Run(root, mock, addonRoot)
    mock = mock or dofile(root .. "/tests/wowmock.lua")
    local fixture = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
    local result = Read(root, fixture, mock, addonRoot)
    mock.Reset()
    return result
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])Published%.lua$")
if here then
    local result = Proof.Run(here .. "../..", nil, arg[1])
    io.write("# Published diary reading\n\n",
        "Fictional inputs through addon capture, settlement, the dated reader, and Copy.\n\n",
        "The repair changes a retained enemy label on one directed deed, from ", ORIGINAL, " to ", CORRECTED, ".\n\n",
        "## First Copy\n\n", result.main, "\n\n",
        "## First expanded Copy\n\n", result.expanded, "\n\n",
        "## Copy after factual repair\n\n", result.repaired, "\n\n",
        "## Expanded Copy after factual repair\n\n", result.repairedExpanded, "\n\n",
        ("The repair affected %d published blocks and preserved %d independent blocks.\n")
            :format(result.changed, result.preserved))
end

return Proof
