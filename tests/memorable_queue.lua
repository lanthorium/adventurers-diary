local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section
local ns = T.Boot()
local Memory, UI = ns.Memorable, ns.UI
local Slip, Slot = UI.MemorableSlip, UI.NotificationSlot
local records, shown = {}, {}
local active, canPlay, finish, journal, falling, encounter, failing
local now, wall, scheduled = 0, mock.now, {}
mock.monotonic = now
_G.IsFalling = function() return falling == true end
_G.C_InstanceEncounter = { IsEncounterInProgress = function() return encounter == true end }
local oldAfter = C_Timer.After
C_Timer.After = function(delay, fn) scheduled[#scheduled + 1] = { t = now + delay, fn = fn } end

local function Advance(to)
    while true do
        local nextIndex, time
        for i, job in ipairs(scheduled) do
            if job.t <= to and (not time or job.t < time) then nextIndex, time = i, job.t end
        end
        if not nextIndex then break end
        now, mock.monotonic, mock.now = time, time, wall + math.floor(time)
        table.remove(scheduled, nextIndex).fn()
    end
    now, mock.monotonic, mock.now = to, to, wall + math.floor(to)
end

local function Present(notice, inline, play, done)
    if failing then error("fixture paper error") end
    active, canPlay, finish = notice, play, done
    shown[#shown + 1] = { ref = notice.ref, inline = inline, time = now }
    return true
end
Slip.Show = function(notice, _, _, _, play, done) return Present(notice, false, play, done) end
Slip.ShowInline = function(notice, _, _, done) return Present(notice, true, nil, done) end
Slip.Hide = function() active = nil end
Slip.HideInline = Slip.Hide
Slip.JournalOpen = function() return journal == true end

Memory.Register("queue-test", {
    resolve = function(owner, ref)
        if owner == ns.ownGUID and records[ref] then
            return { title = ref, context = "Recorded", record = records[ref] }
        end
    end,
    qualify = function(_, ref)
        return { key = ref, family = records[ref].family, ttl = records[ref].ttl, interval = records[ref].interval }
    end,
})
local function Commit(ref, family, ttl, cause, interval)
    records[ref] = { family = family, ttl = ttl or 300, interval = interval }
    return Memory.Commit("queue-test", { ownerGUID = ns.ownGUID, ref = ref,
        occurredAt = mock.now, causeKey = cause, live = true, record = records[ref] })
end
local function Reset()
    ns.WipeData()
    shown = {}
    active, canPlay, finish = nil, nil, nil
end

Section("a bounded priority queue and one slot")
mock.fire("PLAYER_ENTERING_WORLD")
ns.Fire("SD_WORLD_SETTLED")
Slot.Take("reunion")
Commit("discarded", "discovery")
Commit("relationship", "relationship")
Commit("chapter", "chapter")
Commit("permanent", "permanent")
Advance(4)
Eq(#shown, 0, "does not overlap a reunion already in the slot")
Slot.Release("reunion")
Eq(shown[1].ref, "permanent", "highest priority opens first")
Check(canPlay(), "one safe callback is allowed")
local stale = canPlay
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Eq(active, nil, "combat cancels an active slip")
Check(not stale(), "stale audio callback is rejected")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Advance(93.9)
Eq(#shown, 1, "ninety-second minimum interval")
Advance(94.25)
Eq(shown[2].ref, "chapter", "next candidate displayed, interrupted entry was not replayed")
finish()
Advance(299)
Eq(#shown, 2, "rolling burst limit")
Advance(605)
Eq(#shown, 2, "expired candidates do not resurface")

Section("same-cause competition, deletion, and inline delivery")
Reset()
Commit("same-cause discovery", "discovery", 90, "encounter")
Commit("same-cause victory", "chapter", 180, "encounter")
journal = true
Advance(609)
Eq(#shown, 1, "one presentation for the shared cause")
Eq(shown[1].ref, "same-cause victory", "strongest evidence wins the shared cause")
Check(shown[1].inline and not canPlay, "journal path never attempts sound")
records["same-cause victory"] = nil
Memory.Invalidate()
Eq(active, nil, "deleting the source closes the inline link immediately")
Advance(705)
Eq(#shown, 1, "losing candidate does not replay")
journal = false

Section("unsafe and unknown states, dungeon dwell and raid expiry")
Reset()
falling = true
Commit("fall", "discovery", 20)
Advance(709)
Eq(#shown, 0, "falling is unsafe")
falling = false
mock.inInstance, mock.instanceType = true, "party"
encounter = true
Advance(713)
Eq(#shown, 0, "an active encounter blocks")
encounter = false
Advance(717.9)
Eq(#shown, 0, "dungeon requires five safe seconds")
Advance(718.5)
Eq(shown[1].ref, "fall", "ready within expiry")
mock.fire("PLAYER_LEAVING_WORLD")
Eq(active, nil, "zoning ends the active slip")
Reset()
mock.instanceType = "raid"
mock.fire("PLAYER_ENTERING_WORLD")
ns.Fire("SD_WORLD_SETTLED")
Commit("raid stale", "chapter", 10)
Advance(732)
mock.inInstance = false
mock.fire("PLAYER_ENTERING_WORLD")
ns.Fire("SD_WORLD_SETTLED")
Advance(737)
Eq(#shown, 0, "raid exit does not revive expired candidate")
local fallingReader = IsFalling
_G.IsFalling = nil
Commit("unknown falling", "chapter")
Advance(741)
Eq(#shown, 0, "unknown mandatory state defers")
_G.IsFalling = fallingReader
ns.SetSetting("memorableEntries", false)
Advance(746)
ns.SetSetting("memorableEntries", true)
Eq(#shown, 0, "re-enabling does not replay queued or missed entries")

Section("monotonic time rejects a burst after the server clock jumps")
Reset()
Commit("pacing", "chapter")
Advance(750)
Eq(#shown, 1, "first presentation")
finish()
wall = wall + 1000
Advance(753)
Commit("clock jump", "chapter")
Advance(759)
Eq(#shown, 1, "server correction did not bypass pacing")
records["clock jump"] = nil
Memory.Invalidate()

Section("source validation, queue error recovery and manual preview")
Reset()
Commit("delete before draw", "chapter")
records["delete before draw"] = nil
Memory.Invalidate()
Advance(765)
Eq(#shown, 0, "deleted pending source was discarded")
failing = true
Commit("broken presentation", "chapter")
Advance(769)
Check(Slot.HeldBy(), "paper errors release the slot")
Check(records["broken presentation"], "paper error leaves saved source intact")
failing = false
Check(UI.MemorableQueue.Preview(), "manual preview uses the shared slot")
Check(active.preview, "preview is synthetic")
finish()
Eq(#ns.db.memorable[ns.ownGUID].starts, 0, "preview and failures leave no pacing receipts")
Section("rare family budget starts with a successful presentation")
Reset()
Slot.Take("reunion")
Commit("expired rare", "discovery", 4, nil, 3600)
Advance(774)
Slot.Release("reunion")
Commit("fresh rare", "discovery", 90, nil, 3600)
Advance(778)
Eq(shown[1].ref, "fresh rare", "an expired claim does not start the family cooldown")
finish()
Commit("second rare", "discovery", 90, nil, 3600)
Advance(870)
Eq(#shown, 1, "a displayed rare suppresses later rare slips within the hour")

Section("reload retains receipts only")
Reset()
Commit("shows before reload", "chapter")
Advance(874)
Eq(#shown, 1, "one display before reload")
Commit("was pending at reload", "chapter")
local savedAccount, savedCharacter, savedNow = AdventurersDiaryDB, AdventurersDiaryCharDB, mock.now
C_Timer.After = oldAfter
mock.Reset()
AdventurersDiaryDB, AdventurersDiaryCharDB = savedAccount, savedCharacter
mock.now, mock.monotonic = savedNow, 100
local reloaded = T.Boot()
_G.IsFalling = function() return false end
Eq(#reloaded.db.memorable[reloaded.ownGUID].starts, 1, "successful starts persisted")
Check(reloaded.Memorable.PacingDelay(reloaded.ownGUID) > 0, "reload observes saved pacing")
local replay
reloaded.UI.MemorableSlip.Show = function() replay = true end
mock.fire("PLAYER_ENTERING_WORLD")
mock.RunTimers()
mock.now, mock.monotonic = savedNow + 120, 220
mock.RunTimers()
Eq(replay, nil, "pending and active UI were not persisted")
