local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local offerer
_G.Enum = setmetatable({ SelfResurrectOptionType = { Spell = 0, Item = 1 } }, { __index = Enum })
_G.C_DeathInfo = { UseSelfResurrectOption = function() end }
_G.AcceptResurrect = function() end
_G.RetrieveCorpse = function() end
_G.ResurrectGetOfferer = function() return offerer end
_G.hooksecurefunc = function(object, key, hook)
    if type(object) == "string" then object, key, hook = _G, object, key end
    local original = object[key]
    object[key] = function(...)
        original(...)
        hook(...)
    end
end

local ns = T.Boot()
_G.GetTime = function() return mock.now end
mock.SetUnit("player", F.Like(F.SELF, { class = F.FRIEND.class, level = 30 }))
local me, first = ns.ownGUID, mock.now
local j = ns.Journey.Begin(me, first, 30, 1412)
local second = ns.DayStart(first) + T.DAY + 9 * 3600
local third = second + T.DAY
local words = "I returned to life with Reincarnation."
local sittings = {}
for _, at in ipairs({ first, second, third }) do
    sittings[#sittings + 1] = { from = at, to = at + 180, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
end
j.sittings = ns.Sittings.Lines(sittings)

local function Die(at)
    mock.now, mock.dead, mock.ghost = at, true, false
    mock.fire("PLAYER_DEAD")
end

local function Rise(event, delay)
    mock.now, mock.dead, mock.ghost = mock.now + (delay or 2), false, false
    mock.fire(event)
end

local function Records() return ns.Journey.List(j, ns.Resurrections.list) end

local diary = ns.UI.YourDiary
local popup = StaticPopup_Show
local editBox = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
    SetText = function(self, text) self.text = text end }
StaticPopup_Show = function(which, ...)
    if which == "ADVENTURERS_DIARY_COPY_OUTING" then return { EditBox = editBox } end
    return popup(which, ...)
end
local function Copy(at, label, details)
    ns.UI.ShowJournal(nil, "journey")
    Check(diary.OpenOutingAt(at), "open the dated outing")
    local page = ns.UI.JourneyPage()
    if page.outingDetails then diary.ToggleOutingDetails(page.outingDetails) end
    if details then
        for _, item in ipairs(page.items) do
            if item.chapterKey == "outing-details" then item.action(); break end
        end
    end
    editBox.text = ""
    diary.OutingCopyItem(page, page.recap.entries[page.open]).action()
    local text = editBox.text
    if os.getenv("AD_REINCARNATION_SAMPLE") then io.write(label, "\n", text, "\n\n") end
    return text
end

Section("the shaman returns to life using the selected Reincarnation spell")
ns.Campfire.Add(j, first + 5, ns.Where())
Die(first + 20)
C_DeathInfo.UseSelfResurrectOption(0, 21169)
Eq(#Records(), 0, "selecting the spell alone does not establish a recovery")
Rise("PLAYER_ALIVE")
mock.fire("PLAYER_UNGHOST")
local recoveryAt = mock.now
mock.now = first + 181
local main = Copy(first + 20, "FIRST OUTING")
Check(main:find(words, 1, true), "dated Copy identifies the confirmed Reincarnation: " .. main)
Eq(#Records(), 1, "both living events count as one recovery")
Eq(Records()[1].t, recoveryAt, "the moment uses the time the shaman came back")
Eq(Records()[1].guid, nil, "self-resurrection has no other person to credit")
Check(not ns.Recent.Get("resurrect"), "it does not add a recent resurrector")

Section("the same ability is recognised when the client supplies its learned spell ID")
mock.mapID, mock.zone = 1413, "The Barrens"
Die(second + 50)
C_DeathInfo.UseSelfResurrectOption(0, 20608)
Rise("PLAYER_UNGHOST")
mock.now = second + 181
Check(Copy(second + 50, "SECOND OUTING"):find(words, 1, true), "the second outing has its own recovery")
Eq(#Records(), 2, "distinct deaths keep distinct returns")

Section("other ways back to life do not become Reincarnation")
Die(third + 10)
C_DeathInfo.UseSelfResurrectOption(0, 20707)
Rise("PLAYER_ALIVE")
Die(third + 30)
C_DeathInfo.UseSelfResurrectOption(1, 21169)
Rise("PLAYER_ALIVE")
Die(third + 50)
C_DeathInfo.UseSelfResurrectOption(0, mock.secret(21169))
Rise("PLAYER_ALIVE")
Die(third + 70)
C_DeathInfo.UseSelfResurrectOption(0, 21169)
mock.ghost = true
mock.fire("PLAYER_ALIVE")
RetrieveCorpse()
Rise("PLAYER_UNGHOST")
Die(third + 90)
C_DeathInfo.UseSelfResurrectOption(0, 21169)
Rise("PLAYER_ALIVE", 20)
Eq(#Records(), 2, "other options, restricted IDs, release and expired attempts add no recovery")

Die(third + 130)
local friend = F.Like(F.FRIEND, { name = { "Mira", "Walker" } })
mock.SetUnit("target", friend)
offerer = "Mira Walker"
mock.fire("RESURRECT_REQUEST", offerer)
C_DeathInfo.UseSelfResurrectOption(0, 21169)
AcceptResurrect()
Rise("PLAYER_ALIVE")
Eq(#Records(), 3, "competing resurrection choices only leave the observed offer")
Check(not Records()[3].recovered, "a living sample alone cannot resolve competing choices")

Die(third + 155)
mock.fire("RESURRECT_REQUEST", offerer)
AcceptResurrect()
Rise("PLAYER_ALIVE")
mock.now = third + 181
local contrast = Copy(third + 130, "CONTRASTING OUTING")
Check(not contrast:find(words, 1, true) and contrast:find("Mira Walker brought me back to life.", 1, true),
    "a verified accepted offer keeps credit with its caster: " .. contrast)

Section("the diary uses the spell name returned by the client")
local spellAPI = C_Spell
_G.C_Spell = setmetatable({ GetSpellName = function(id) if id == 21169 then return "Reinkarnation" end end },
    { __index = spellAPI })
ns.Journey.Touch()
Check(Copy(first + 20, "OUTING WITH LOCALISED SPELL NAME"):find("I returned to life with Reinkarnation.", 1, true),
    "Copy builds the sentence with the client name of the recorded spell")
_G.C_Spell = spellAPI
ns.Journey.Touch()

Section("a settled outing preserves the confirmed action in Copy")
mock.now = third + 180 + ns.Sittings.GAP + 120
diary.BookText.Settle(mock.now)
Eq(#ns.PublishedBook.FindPassages(me, words, diary.PlainOutingText), 2, "both returns have a settled passage")
Check(Copy(first + 20, "FIRST OUTING AFTER SETTLING"):find(words, 1, true), "settled Copy keeps the confirmed method")
Copy(first + 20, "FIRST OUTING WITH DETAILS", true)
Copy(second + 50, "SECOND OUTING WITH DETAILS", true)
Copy(third + 130, "CONTRASTING OUTING WITH DETAILS", true)

local erased = table.remove(Records(), 1)
local source = ns.History.Ref(erased)
ns.History.EraseRevision(me, source)
ns.PublishedBook.InvalidateSource(me, source)
ns.Journey.Touch()
local repaired = Copy(first + 20, "FIRST OUTING AFTER REPAIR", true)
Check(not repaired:find(words, 1, true) and repaired:find("I died in Mulgore. I was alive again", 1, true),
    "repair removes the unsupported method and keeps the observed death and return: " .. repaired)
Check(Copy(second + 50, "SECOND OUTING AFTER REPAIR"):find(words, 1, true), "repair leaves the other recovery alone")
