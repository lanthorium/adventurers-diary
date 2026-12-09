-- Prepared readings live only in memory. Different surfaces can supply
-- builders over the same typed, owner-scoped subjects.
local _, ns = ...
local Memory = {}
ns.SubjectMemory = Memory

local LIMIT, SLICE_MS, SLICE_RECORDS, ARCHIVE_RETRY = 32, 2, 256, 10
local builders, cache, jobs = {}, {}, {}
local book, owner, used = nil, nil, 0
local priorityTurn = true

function Memory.Register(kind, build)
    assert(not builders[kind], "duplicate subject memory builder: " .. kind)
    builders[kind] = build
end

local function Reset()
    cache, jobs = {}, {}
    priorityTurn = true
    book, owner = ns.history, ns.ownGUID
end

ns.RegisterStore("prepared subject memories", Reset)

local function Selected()
    if book ~= ns.history or owner ~= ns.ownGUID then Reset() end
    return book and owner and not ns.dbReadOnly
end

local function SubjectInput(subject)
    if subject.kind ~= "person" then return end
    local rows = ns.Interactions.For(subject.id)
    local record = ns.Characters.Get(subject.id)
    local name = record and record.names and record.names[#record.names]
    local entry = ns.Diary.Get(subject.id)
    return rows, rows and #rows, rows and rows[#rows], name and name.first, name and name.surname,
        entry, entry and entry.relationship
end

local function LiveVersion(subject)
    return subject.kind == "person" and ns.relationshipVersion or ns.dataVersion
end

local function ReadStamp(subject)
    local rows, count, tail, first, surname, entry, relationship = SubjectInput(subject)
    local route = ns.Journey.For(owner)
    local chapters = route and route.chapterEvidence
    local sittings = route and route.sittings
    return { book = book, owner = owner, live = LiveVersion(subject), route = route, edit = ns.Journey.readingRevision,
        evidence = ns.HistoryRevisions.MemoryRevision(owner, subject.kind, subject.id), locale = ns.Locale.id,
        retention = ns.BufferDays(),
        chapters = chapters, chapterCount = chapters and #chapters, chapterTail = chapters and chapters[#chapters],
        sittings = sittings, sittingCount = sittings and #sittings,
        tooltips = ns.Setting("tooltips"), seen = ns.Setting("tooltipSeen"),
        rows = rows, count = count, tail = tail, interaction = ns.Interactions.RowRevision(rows),
        first = first, surname = surname, entry = entry, relationship = relationship }
end

local function Valid(stamp, subject)
    if stamp.book ~= book or stamp.owner ~= owner or stamp.live ~= LiveVersion(subject)
        or stamp.edit ~= ns.Journey.readingRevision
        or stamp.evidence ~= ns.HistoryRevisions.MemoryRevision(owner, subject.kind, subject.id)
        or stamp.locale ~= ns.Locale.id
        or stamp.retention ~= ns.BufferDays() or stamp.tooltips ~= ns.Setting("tooltips")
        or stamp.seen ~= ns.Setting("tooltipSeen") then return false end
    local route = ns.Journey.For(owner)
    local chapters = route and route.chapterEvidence
    local sittings = route and route.sittings
    if stamp.route ~= route or stamp.chapters ~= chapters or stamp.chapterCount ~= (chapters and #chapters)
        or stamp.chapterTail ~= (chapters and chapters[#chapters]) or stamp.sittings ~= sittings
        or stamp.sittingCount ~= (sittings and #sittings) then return false end
    local rows, count, tail, first, surname, entry, relationship = SubjectInput(subject)
    return stamp.rows == rows and stamp.count == count and stamp.tail == tail
        and stamp.first == first and stamp.surname == surname
        and stamp.interaction == ns.Interactions.RowRevision(rows)
        and stamp.entry == entry and stamp.relationship == relationship
end

local function Ready(key, subject)
    local entry = cache[key]
    return entry and Valid(entry.stamp, subject) and entry or nil
end

function Memory.Read(subject)
    if not Selected() then return end
    local entry = Ready(ns.History.SubjectKey(subject), subject)
    if entry then
        used = used + 1
        entry.used = used
        return entry.reading
    end
end

function Memory.Request(subject, priority)
    if not Selected() or not builders[subject.kind] then return false end
    local key = ns.History.SubjectKey(subject)
    if not key then return false end
    local entry = Ready(key, subject)
    if entry then
        if entry.retryAt and ns.Now() < entry.retryAt then return false end
        if not entry.retryAt and (not entry.reading.seenVersion or entry.reading.seenVersion == ns.seenVersion) then
            return false
        end
    end
    for _, job in ipairs(jobs) do
        if job.key == key then
            if priority and not job.work then job.priority = true end
            return true
        end
    end
    if #jobs >= LIMIT then return false end
    jobs[#jobs + 1] = { key = key, subject = subject, priority = priority }
    return true
end

local function Publish(job, reading)
    used = used + 1
    cache[job.key] = { stamp = job.stamp, reading = reading, used = used,
        retryAt = reading.complete == false and ns.Now() + ARCHIVE_RETRY or nil }
    local count, oldest, age = 0, nil, math.huge
    for key, entry in pairs(cache) do
        count = count + 1
        if entry.used < age then oldest, age = key, entry.used end
    end
    if count > LIMIT then cache[oldest] = nil end
end

-- The builder checks in during evidence enumeration. No job can publish
-- after its book, subject inputs, or revision changed across a slice.
function Memory.Pump()
    if not Selected() or #jobs == 0 then return false end
    -- Visible tooltips can start promptly, while at least alternate slices
    -- follow queue order. A resumed job joins the back of that queue.
    local index = 1
    if priorityTurn then
        for i, queued in ipairs(jobs) do
            if queued.priority then index = i; break end
        end
    end
    priorityTurn = not priorityTurn
    local queue, job = jobs, jobs[index]
    job.priority = nil
    if not job.work or not Valid(job.stamp, job.subject) then
        job.stamp = ReadStamp(job.subject)
        local build, buildOwner = builders[job.subject.kind], owner
        job.work = coroutine.create(function()
            return build(buildOwner, job.subject, function()
                job.records = job.records + 1
                if job.records >= SLICE_RECORDS or (debugprofilestop and job.records % 16 == 0
                    and debugprofilestop() >= job.deadline) then coroutine.yield() end
            end)
        end)
    end
    job.deadline = debugprofilestop and debugprofilestop() + SLICE_MS
    job.records = 0
    local ok, lines, complete, reading = coroutine.resume(job.work)
    if queue ~= jobs then return #jobs > 0 end
    table.remove(jobs, index)
    if not ok or coroutine.status(job.work) == "dead" then
        if ok and lines and Selected() and Valid(job.stamp, job.subject) then
            reading = reading or {}
            reading.lines, reading.complete = lines, complete
            Publish(job, reading)
        elseif not ok and Selected() and Valid(job.stamp, job.subject) then
            local safe = Ready(job.key, job.subject)
            if safe then
                safe.retryAt = ns.Now() + ARCHIVE_RETRY
            else
                Publish(job, { lines = {}, complete = false })
            end
            if geterrorhandler then geterrorhandler()(lines) end
        end
    else jobs[#jobs + 1] = job end
    return #jobs > 0
end

ns.On("SD_DIARY_VIEW_INVALIDATED", Reset)
