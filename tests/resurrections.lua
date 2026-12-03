local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local hooks, offerer = {}
_G.AcceptResurrect = function() end
_G.DeclineResurrect = function() end
_G.RetrieveCorpse = function() end
_G.ResurrectGetOfferer = function() return offerer end
_G.hooksecurefunc = function(name, fn)
    if type(name) == "string" then hooks[name] = fn end
end
local ns = T.Boot()
_G.GetTime = function() return mock.now end
_G.UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return mock.dead or mock.ghost end
    return mock.units[unit] and mock.units[unit].dead == true or false
end
local Text, Journey, R = ns.UI.JourneyText, ns.Journey, ns.Resurrections
local me, start = ns.ownGUID, mock.now
local j = Journey.Begin(me, start, 12, 1412)
local target = F.Like(F.STRANGER, { name = { "Alda", "Reed" }, dead = true })
local other = F.Like(F.FRIEND, { name = { "Mira", "Walker" } })

local function Records() return Journey.List(j, R.list) end
local function Words(a)
    local e = ns.JourneyRecap.Gather(j, a or start, mock.now + 1, ns.JourneyRecap.Context(me), nil, true)
    return table.concat(Text.OutingStory(e, mock.now, {}, Text.PlanOuting(e, j)).lines, " ")
end
local function Sent(id, spell, name)
    mock.fire("UNIT_SPELLCAST_SENT", "player", name or "Alda Reed", id, spell)
end
local function Done(id, spell)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", id, spell)
end

Section("a completed resurrection cast for a stranger belongs to the outing")
local originalSpellAPI = C_Spell
_G.C_Spell = { GetSpellName = function(id) if id == 2006 then return "Resurrection" end end }
mock.SetUnit("target", target)
Sent("cast-1", 2006)
Done("different-cast", 2006)
Eq(#Records(), 0, "a different cast cannot complete a pending action")
mock.SetUnit("target", other)
Done("cast-1", 2006)
Done("cast-1", 2006)
Eq(#Records(), 1, "the matching completion is recorded once")
Eq(Records()[1].guid, target.guid, "completion keeps the recipient observed when the cast was sent")
Check(Words():find("I cast Resurrection on Alda Reed.", 1, true), "the completed cast names the spell and its recipient: " .. Words())
Check(not Words():find("back to life", 1, true), "a recipient's recovery was not observed")
Check(not ns.Diary.IsDiary(target.guid), "the deed does not add a stranger to the diary")
Check(ns.Diary.Add(target.guid, { quiet = true }), "the stranger can be added later")
local episode = ns.Timeline.For(target.guid)[1]
local account = ns.UI.StoryText.For(episode, target.guid)
Eq(account and account.passage, "I cast Resurrection on Alda Reed.", "Together Diary names the same spell and recipient")
_G.C_Spell = originalSpellAPI
Check(Words():find("I cast a resurrection spell for Alda Reed.", 1, true), "an unreadable spell name keeps the recorded cast")
local days = ns.JourneyDays.Build(j, ns.JourneyRecap.Context(me), {})
Check(ns.JourneyDays.OutingAt(days, start), "the cast supplies a dated outing even without a recorded route")

mock.SetUnit("target", target)
Sent("cancelled", 2006)
mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cancelled", 2006)
Done("cancelled", 2006)
Sent(mock.secret("secret-cast"), 2006)
Done("secret-cast", 2006)
Eq(#Records(), 1, "interrupted or restricted casts are absent")

Section("ambiguous recipients receive no unverified name")
mock.now = mock.now + 20
mock.SetUnit("focus", F.Like(F.PUG, { name = { "Alda", "Reed" }, dead = true }))
Sent("ambiguous", 2006)
Done("ambiguous", 2006)
Eq(Records()[2].guid, nil, "a namesake cannot receive credit")
Check(Words(mock.now):find("I cast a resurrection spell.", 1, true), "the unnamed cast remains readable")
mock.SetUnit("focus", nil)

Section("an accepted offer requires evidence of a return to life")
mock.now = mock.now + 20
local death = mock.now
mock.dead = true
mock.fire("PLAYER_DEAD")
mock.SetUnit("target", other)
offerer = "Mira Walker"
mock.fire("RESURRECT_REQUEST", offerer)
mock.fire("RESURRECT_REQUEST", offerer)
Eq(#Records(), 3, "repeated notices for the same offer keep a single event")
Check(Words(death):find("Mira Walker offered to bring me back to life.", 1, true), "the offer begins with the observed actor")
Check(not ns.Recent.Get("resurrect"), "an unaccepted offer does not name a recent resurrector")
assert(hooks.AcceptResurrect)()
mock.now = mock.now + 2
mock.dead = false
mock.fire("PLAYER_ALIVE")
mock.fire("PLAYER_UNGHOST")
Eq(#Records(), 3, "recovery updates the offer instead of writing a duplicate")
Eq(Records()[3].recovered, true, "acceptance and the living sample confirm the return")
Check(Words(death):find("Mira Walker brought me back to life.", 1, true), "the reader tells the confirmed recovery")
Eq(ns.Recent.Get("resurrect"), other.guid, "the recent entry names the verified resurrector")

mock.now = mock.now + 60
mock.dead = true
mock.fire("PLAYER_DEAD")
mock.fire("RESURRECT_REQUEST", offerer)
hooks.AcceptResurrect()
hooks.RetrieveCorpse()
mock.dead = false
mock.fire("PLAYER_UNGHOST")
Eq(Records()[4].recovered, nil, "an independent corpse recovery cannot upgrade the offer")

mock.SetUnit("target", target)
Sent("first-only", 2006, "Alda")
Done("first-only", 2006)
local latest = Records()[#Records()]
Eq(latest.guid, nil, "a partial event name cannot identify a person with a recorded surname")
Eq(latest.given, true, "an unnamed completed cast still counts")

ns.ForgetEverywhere(other.guid)
for _, record in ipairs(Records()) do Check(record.guid ~= other.guid, "forgetting removes the person's resurrection records") end

Section("the confirmed outcome stays readable when recovery crosses midnight")
local nextDay = ns.DayStart(mock.now) + T.DAY
mock.now = nextDay - 1
local deferred = R.Save(j, target.guid, false)
mock.now = nextDay + 1
R.Recovered(deferred)
local before = ns.JourneyRecap.Gather(j, nextDay - 10, nextDay, ns.JourneyRecap.Context(me))
local after = ns.JourneyRecap.Gather(j, nextDay, nextDay + 10, ns.JourneyRecap.Context(me))
Eq(#before.resurrections, 0, "the confirmed recovery is not placed before it happened")
Eq(after.resurrections[1], deferred, "the original evidence reaches the new day's account")
Check(Words(nextDay):find("Alda Reed brought me back to life.", 1, true), "the new date tells the confirmed outcome")
days = ns.JourneyDays.Build(j, ns.JourneyRecap.Context(me), {})
Check(ns.JourneyDays.OutingAt(days, nextDay + 1), "the confirmed result gives the later day an outing")

Section("a later completed cast recalls the same person's confirmed help")
local friend = F.Like(F.PUG, { name = { "Tansy", "Reed" }, dead = true })
mock.SetUnit("target", friend)
Check(ns.Characters.ObserveUnit("target") and ns.Diary.Add(friend.guid, { quiet = true }), "the companion has a Together Diary page")
mock.now = mock.now + 60
local offered = R.Save(j, friend.guid, false)
mock.now = mock.now + 3
local helped, helpedRow = R.Save(j, friend.guid, false)
mock.now = mock.now + 3
R.Recovered(helped, helpedRow)
mock.now = mock.now + T.DAY * 7
R.Save(j, friend.guid, false)
mock.now = mock.now + 3
Sent("returned-kindness", 2006, "Tansy Reed")
Done("returned-kindness", 2006)
local returned = Records()[#Records()]

local function Account(id)
    for _, item in ipairs(ns.Timeline.For(friend.guid)) do
        local anchor = ns.Timeline.Anchor(item)
        if anchor and anchor.rowType == R.row and anchor.id == id then
            return ns.UI.StoryText.For(item, friend.guid)
        end
    end
end

local reciprocal = Account(returned.diaryRecordID)
local recoveryDate = ns.UI.Format.DayMonth(helped.recoveredAt, returned.t)
Eq(reciprocal and reciprocal.passage, "Tansy Reed had brought me back to life on " .. recoveryDate .. ". "
    .. "I cast a resurrection spell for Tansy Reed.", "date the actual recovery and describe the later completed cast")
Eq(reciprocal and reciprocal.earlier and reciprocal.earlier.anchor.id, helped.diaryRecordID,
    "the earlier entry opens the actual recovery")
Check(Account(offered.diaryRecordID), "the initial offer still has its original reading")

mock.now = mock.now + 3
Sent("another-resurrection", 2006, "Tansy Reed")
Done("another-resurrection", 2006)
local repeated = Account(Records()[#Records()].diaryRecordID)
Eq(repeated and repeated.passage, "I cast a resurrection spell for Tansy Reed.",
    "one confirmed recovery does not recur beside every later cast")

mock.now = mock.now + 30
local sameDayHelp, sameDayRow = R.Save(j, friend.guid, false)
mock.now = mock.now + 3
R.Recovered(sameDayHelp, sameDayRow)
mock.now = mock.now + 30
Sent("same-day-return", 2006, "Tansy Reed")
Done("same-day-return", 2006)
-- The same calendar date can have a different UTC offset by the time of the cast.
local gameDate = date
_G.date = function(format, at)
    local value = gameDate(format, at)
    if format == "*t" and at == sameDayHelp.recoveredAt then value.hour = value.hour - 1 end
    return value
end
local thatDay = Account(Records()[#Records()].diaryRecordID)
_G.date = gameDate
Eq(thatDay and thatDay.passage, "Earlier that day, Tansy Reed brought me back to life. "
    .. "I cast a resurrection spell for Tansy Reed.", "a same-day recovery gets a relative cue instead of repeating the date")
Eq(thatDay and thatDay.earlier and thatDay.earlier.anchor.id, sameDayHelp.diaryRecordID,
    "the earlier link follows the newest confirmed recovery")

Section("a corpse cast can identify a previously observed recipient")
local corpseOwner = F.Like(F.FRIEND, { name = { "Mallow", "Vale" }, dead = true })
mock.SetUnit("target", corpseOwner)
Check(ns.Characters.ObserveUnit("target"), "the player was observed before releasing")
mock.SetUnit("target", { guid = "Corpse-0-1-0-1-0-00000001", name = { "Unknown" }, isPlayer = false, dead = true })
mock.now = mock.now + 30
local count = #Records()
Sent("corpse-cast", 2008, "Mallow Vale")
Done("corpse-cast", 2008)
Eq(#Records(), count + 1, "the corpse cast makes one record")
Eq(Records()[count + 1].guid, corpseOwner.guid, "the exact cast target matches the earlier player observation")
Check(Words(mock.now):find("I cast a resurrection spell for Mallow Vale.", 1, true),
    "the diary names the recipient when the cast points at their corpse")

mock.now = mock.now + 30
local castTarget
_G.UnitSpellTargetName = function(unit) if unit == "player" then return castTarget end end
Sent("late-target", 2008, "Unknown")
castTarget = "Tansy Reed"
mock.fire("UNIT_SPELLCAST_START", "player", "different-cast", 2008)
castTarget = "Mallow Vale"
mock.fire("UNIT_SPELLCAST_START", "player", "late-target", 2008)
Done("late-target", 2008)
Eq(Records()[#Records()].guid, corpseOwner.guid, "the matching start can supply an otherwise missing target name")

Sent("unknown-corpse", 2008, "Unknown")
castTarget = mock.secret("restricted-target")
mock.fire("UNIT_SPELLCAST_START", "player", "unknown-corpse", 2008)
Done("unknown-corpse", 2008)
Eq(Records()[#Records()].guid, nil, "an unreadable target stays unnamed")

local namesake = F.Like(F.GARRICK, { name = { "Mallow", "Vale" }, dead = true })
mock.SetUnit("focus", namesake)
Check(ns.Characters.ObserveUnit("focus"), "a second player with the same name was observed")
mock.SetUnit("focus", nil)
Sent("ambiguous-corpse", 2008, "Mallow Vale")
Done("ambiguous-corpse", 2008)
Eq(Records()[#Records()].guid, nil, "the exact name alone cannot choose between known namesakes")

_G.C_FriendList = { IsIgnoredByGuid = function(guid) return guid == friend.guid end }
count = #Records()
Sent("ignored-corpse", 2008, "Tansy Reed")
Done("ignored-corpse", 2008)
Eq(#Records(), count, "the stored identity still honors the ignore filter")

Section("a released stranger can be named from the cast without a player target")
mock.SetUnit("target", nil)
mock.SetUnit("mouseover", { guid = "Corpse-0-1-0-1-0-00000002", name = { "Unknown" },
    isPlayer = false, dead = true })
mock.now = mock.now + 30
local castAt = mock.now
count = #Records()
local characters = ns.Characters.Count()
Sent("released-stranger", 2008, "Sorrel Linden")
Done("released-stranger", 2008)
Eq(#Records(), count + 1, "a cast on the corpse makes one record")
Eq(Records()[count + 1].guid, nil, "a name without a player token has no person link")
Eq(ns.Characters.Count(), characters, "the spell does not create a character identity")
Check(Words(mock.now):find("I cast a resurrection spell for Sorrel Linden.", 1, true),
    "the full recipient name supplied by the spell is written in the diary")

local sitting = { from = castAt - 1, to = castAt + 1, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
j.sittings = ns.Sittings.Lines({ sitting })
mock.now = sitting.to + ns.Sittings.GAP + 120
ns.UI.YourDiary.BookText.Settle(mock.now)
local function Published()
    return ns.PublishedBook.FindPassages(me, "Sorrel Linden", ns.UI.YourDiary.PlainOutingText)
end
Eq(#Published(), 1, "the released recipient is named in the published diary")

ns.Characters.Observe(F.STRANGER2.guid, { first = "Sorrel", surname = "Birch" })
local popups = #mock.popups
SlashCmdList.ADVENTURERSDIARY("forget sorrel")
Eq(#mock.popups, popups, "a shared first name does not choose the linked person over the corpse recipient")
SlashCmdList.ADVENTURERSDIARY("forget sorrel linden")
local prompt = mock.popups[#mock.popups]
Check(#mock.popups == popups + 1 and prompt.which == "ADVENTURERS_DIARY_CONFIRM",
    "the full name can be forgotten without a person page")
ns.Characters.Observe(F.HOSTILE.guid, { first = "Sorrel", surname = "Linden" })
Sent("recipient-now-observed", 2008, "Sorrel Linden")
Done("recipient-now-observed", 2008)
StaticPopupDialogs[prompt.which].OnAccept(prompt, prompt.data)
Eq(#Records(), count, "forgetting removes both the match found later and the name-only evidence")
Check(ns.Characters.Get(F.STRANGER2.guid), "forgetting the corpse recipient preserves the namesake")
Check(not Words(castAt):find("Sorrel Linden", 1, true), "the forgotten name is gone from the reading")
Eq(#Published(), 0, "forgetting also removes the published paragraph")

_G.C_FriendList.IsIgnored = function(name) return name == "Sorrel Linden" end
Sent("ignored-name", 2008, "Sorrel Linden")
Done("ignored-name", 2008)
Eq(#Records(), count, "the ignore filter also covers a name without a GUID")

Sent("unlinked-now-known", 2008, "Clover Rowan")
Done("unlinked-now-known", 2008)
local matched = F.HOSTILE.guid
ns.Characters.Observe(matched, { first = "Clover", surname = "Rowan" })
ns.Characters.Observe(matched, { first = "Clover", surname = "Oak" })
ns.Characters.Forget(matched)
Eq(#Records(), count, "forgetting a person also removes casts that named them before their GUID was known")

Section("an unnamed offer reads as an offer in the dated diary and Copy")
mock.now = ns.DayStart(mock.now) + T.DAY + 9 * 3600
local offerAt = mock.now
mock.dead = true
mock.fire("PLAYER_DEAD")
offerer = "Perry Dell"
mock.fire("RESURRECT_REQUEST", offerer)
local anonymous = Records()[#Records()]
Check(anonymous and anonymous.t == offerAt and not (anonymous.guid or anonymous.given or anonymous.recovered),
    "the capture keeps the offer without a verified person or outcome")
local diary = ns.UI.YourDiary
ns.UI.ShowJournal(nil, "journey")
Check(diary.OpenOutingAt(offerAt), "open the outing with the offer")
local page = ns.UI.JourneyPage()
local show = StaticPopup_Show
local box = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
    SetText = function(self, words) self.words = words end }
StaticPopup_Show = function() return { EditBox = box } end
assert(diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
StaticPopup_Show = show
Check(box.words and box.words:find("Someone offered to bring me back to life.", 1, true)
    and not box.words:find("Perry Dell", 1, true), "Copy uses plain words without crediting a name: " .. tostring(box.words))
