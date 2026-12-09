local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Memory = ns.SubjectMemory

T.Section("subject preparation makes progress through other diary activity")
local long = { kind = "person", id = T.F.FRIEND.guid }
local short = { kind = "person", id = T.F.STRANGER.guid }
local author = "Player-1-0000ADE1"
ns.Characters.Observe(long.id, { first = "Mira" })
ns.Characters.Observe(short.id, { first = "Iris" })
ns.Characters.Observe(author, { first = "Sage" })
ns.Diary.Add(long.id, { quiet = true })
ns.Diary.Add(author, { quiet = true })
local now = mock.now
for i = 1, 120 do
    ns.Interactions.Add(long.id, "trade", { time = now - 121 + i, context = { tradeId = 2000 + i },
        where = { zone = "Mulgore" } })
end
ns.Interactions.Add(short.id, "trade", { time = now, where = { zone = "Mulgore" } })

Check(Memory.Request(long, true), "start the long reading")
Check(Memory.Request(short), "queue a short reading behind it")
mock.clockStep = 3
local finished, shortFinished
for i = 1, 120 do
    ns.Diary.SetNote(author, "Today's note " .. i)
    ns.Interactions.Add(author, "trade", { time = now + i, session = false, context = { tradeId = 3000 + i },
        where = { zone = "Mulgore" } })
    Memory.Request(long, true) -- The visible tooltip asks again each frame.
    Memory.Pump()
    local shortReading = Memory.Read(short)
    if shortReading and not shortFinished then
        Eq(Memory.Read(long), nil, "the short reading can finish while the long one is still pending")
        Eq(shortReading.lines[1], "We traded in Mulgore.", "the queued subject gets its own reading")
        shortFinished = true
    end
    finished = Memory.Read(long)
    if finished then break end
end
Check(shortFinished, "repeated hover requests cannot starve the queued subject")
Check(finished and #finished.lines > 0, "unrelated notes and trades cannot keep restarting the long reading")

T.Section("a changed or forgotten source invalidates an in-progress reading")
local old = ns.Interactions.For(short.id)[1]
ns.Interactions.Remove(short.id, old)
Eq(Memory.Read(short), nil, "the old prepared reading is immediately ineligible")
Memory.Request(short, true)
Memory.Pump()
ns.Characters.Forget(short.id)
Eq(Memory.Read(short), nil, "pending work cannot restore a forgotten subject")
Memory.Request(short, true)
for _ = 1, 30 do if not Memory.Pump() then break end end
local fresh = Memory.Read(short)
Check(fresh and #fresh.lines == 0, "the refreshed reading contains none of the erased evidence")
