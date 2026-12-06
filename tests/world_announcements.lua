local T = ...
local mock, Eq = T.mock, T.Eq
local ns = T.Boot()
mock.position = { x = 0.44, y = 0.52 }
mock.fire("PLAYER_ENTERING_WORLD")
local journey = ns.Journey.Kept()

local herald = { guid = "Creature-0-1-1-1-97051-0000000001", isPlayer = false, name = { "Harbour Herald" } }
local function Announce(event, text, guid, sender)
    mock.fire(event, text, sender, "", "", "", "", 0, 0, "", 0, 41, guid)
end
local function Moments() return ns.Journey.List(journey, "worldMoments") end

T.Section("nearby means the game's NPC sender was observable")
mock.SetUnit("nameplate1", herald)
Announce("CHAT_MSG_MONSTER_YELL", "Let the Fishing Tournament... BEGIN!", herald.guid, herald.name[1])
Eq(#Moments(), 1, "a public opening declared by the visible herald is saved")
local opening = Moments()[1]
Eq(opening.title, "Fishing Tournament", "keep the title, without the rest of the line")
Eq(opening.state, "began", "the opening is identified")
Eq(opening.source, "nearby", "a visible GUID match substantiates local presence")
Eq(opening.name, "Harbour Herald", "the record uses the matched creature's name")
Eq(opening.x, 0.44, "a nearby announcement may be pinned at the character's position")

T.Section("duplicates and unrelated player, combat and system chatter")
Announce("CHAT_MSG_SYSTEM", "The fishing tournament has begun!")
Announce("CHAT_MSG_MONSTER_SAY", "Hear ye, hear ye! The Fishing Tournament begins!", herald.guid, herald.name[1])
Announce("CHAT_MSG_MONSTER_EMOTE", "%s attempts to run away in fear!", herald.guid)
Announce("CHAT_MSG_MONSTER_SAY", "Bring more fireworks to the festival!", herald.guid)
Announce("CHAT_MSG_MONSTER_SAY", "Wait until the Bonfire Festival has begun!", herald.guid)
Announce("CHAT_MSG_YELL", "The River Ceremony has begun!", T.F.STRANGER.guid)
Announce("CHAT_MSG_SYSTEM", "The River Ceremony has begun!", T.F.STRANGER.guid, "A Player")
Announce("CHAT_MSG_SYSTEM", "You have joined a channel.")
Announce("CHAT_MSG_MONSTER_YELL", mock.secret("The River Ceremony has begun!"), herald.guid)
Eq(#Moments(), 1, "one event is kept once and only public game cues qualify")

T.Section("news never places an event at the listener's coordinates")
mock.now = mock.now + 5
Announce("CHAT_MSG_SYSTEM", "Realm-wide announcement: The River Procession has begun.")
local realm = Moments()[2]
Eq(realm and realm.source, "realm", "an explicit realm-wide notice is kept as news")
Eq(realm.mapID, nil, "the receiving character's zone is not the event's zone")
Eq(realm.x, nil, "realm news gets no pin")
Announce("CHAT_MSG_MONSTER_YELL", "The Lantern Festival is now open!", "Creature-0-1-1-1-97052-0000000001", herald.name[1])
local news = Moments()[3]
Eq(news and news.source, "news", "a matching name cannot locate a different NPC's line")
Eq(news.name, nil, "a news item has no inferred local speaker")
Eq(news.mapID, nil, "an unplaced NPC announcement is also news")

T.Section("later local evidence upgrades a matching announcement with its actual location and time")
local firstHeard = realm.t
mock.now = mock.now + 5
mock.position = { x = 0.50, y = 0.55 }
Announce("CHAT_MSG_MONSTER_EMOTE", "%s announces: The River Procession begins!", herald.guid, herald.name[1])
Eq(#Moments(), 3, "local corroboration merges into the heard announcement")
Eq(realm.source, "nearby", "keep the stronger local observation")
Eq(realm.heardAt, firstHeard, "keep the time of the first report")
Eq(realm.t, mock.now, "keep the exact time of the local announcement")
Eq(realm.x, 0.5, "the pin uses where the character actually heard the herald")

T.Section("a closing and a subsequent occurrence are independent moments")
Announce("CHAT_MSG_MONSTER_SAY", "The River Procession is over!", herald.guid, herald.name[1])
Eq(#Moments(), 4, "opening and closing are different moments")
Eq(Moments()[4].state, "ended", "record the closing phase")
mock.now = mock.now + 10 * 60
Announce("CHAT_MSG_MONSTER_SAY", "The River Procession begins!", herald.guid, herald.name[1])
Eq(#Moments(), 5, "a later repeat can be a new occasion")

Announce("CHAT_MSG_SYSTEM", "Server announcement: The Harvest Feast has begun!")
Eq(Moments()[6] and Moments()[6].source, "news", "a system notice alone does not prove realm-wide delivery")
Announce("CHAT_MSG_SYSTEM", "Realm announcement: The Harvest Feast has begun!")
Eq(#Moments(), 6, "the two reports of the same event merge")
Eq(Moments()[6].source, "realm", "explicit realm evidence improves the earlier unscoped news")

T.Section("distinct generic announcements keep their own local evidence")
Announce("CHAT_MSG_SYSTEM", "Realm announcement: The feast has begun!")
Announce("CHAT_MSG_MONSTER_SAY", "The feast has begun!", herald.guid)
local other = { guid = "Creature-0-1-1-1-97052-0000000001", isPlayer = false, name = { "Field Herald" } }
mock.SetUnit("nameplate2", other)
Announce("CHAT_MSG_MONSTER_SAY", "The feast has begun!", other.guid)
Announce("CHAT_MSG_MONSTER_YELL", "Let the feast begin!", other.guid)
Eq(#Moments(), 9, "unnamed events retain distinct scopes and heralds, with repeats merged")
Eq(Moments()[7].source, "realm", "a generic realm item cannot locate a separate nearby feast")
Eq(Moments()[9].name, "Field Herald", "the second herald keeps their own announcement")

T.Section("world news can arrive in an instance and merge into the correct diary date")
local midnight = ns.DayStart(mock.now) + T.DAY
mock.now, mock.inInstance = midnight - 2, true
Announce("CHAT_MSG_SYSTEM", "Realm announcement: The Moonlit Fireworks have begun!")
Eq(Moments()[10] and Moments()[10].source, "realm", "a supported broadcast is heard in an instance")
local firstDay = ns.Journey.Range(journey, "worldMoments", midnight - 2, midnight)
Eq(#firstDay, 1, "the news is initially read on the day it arrived")
mock.now, mock.inInstance = midnight + 2, false
Announce("CHAT_MSG_MONSTER_SAY", "The Moonlit Fireworks have begun!", herald.guid)
Eq(#Moments(), 10, "the later local cue corroborates the same named event")
Eq(#ns.Journey.Range(journey, "worldMoments", midnight - 2, midnight), 0, "retiming clears the old date from the index")
local nextDay = ns.Journey.Range(journey, "worldMoments", midnight, midnight + 3)
Eq(nextDay[1] and nextDay[1].heardAt, midnight - 2, "the original receipt is still known")
Eq(nextDay[1] and nextDay[1].t, midnight + 2, "the story and pin use the date of the local evidence")

ns.SetSetting("keepRoute", false)
Announce("CHAT_MSG_SYSTEM", "The Lantern Parade has begun!")
Announce("CHAT_MSG_MONSTER_SAY", "The Lantern Parade has begun!", herald.guid, herald.name[1])
Eq(#Moments(), 10, "paused route recording also pauses announcements")

T.Section("native calendar context belongs to a mark and survives a note edit")
ns.SetSetting("keepRoute", true)
mock.now = os.time({ year = 2027, month = 1, day = 1, hour = 12 })
local function Date(month, day, hour)
    return { year = month == 12 and 2026 or 2027, month = month, monthDay = day, hour = hour, minute = 0 }
end
local function Holiday(title, startTime, endTime)
    return { calendarType = "HOLIDAY", isCustomTitle = true, title = title, startTime = startTime, endTime = endTime }
end
C_DateAndTime = { GetCurrentCalendarTime = function() return Date(1, 1, 12) end }
local veil = Holiday("CALENDAR_FEAST_OF_WINTER_VEIL", Date(12, 15, 6), Date(1, 2, 6))
veil.isCustomTitle = false
local guild = Holiday("Guild Fireworks", Date(1, 1, 1), Date(1, 1, 22))
guild.calendarType, guild.isCustomTitle = "GUILD_EVENT", true
local rows = {
    veil, veil, guild, mock.secret(veil),
    Holiday("Lunar Festival", Date(1, 1, 12), Date(1, 1, 23)),
    Holiday("Fireworks Celebration", Date(12, 31, 22), Date(1, 1, 12)),
    Holiday(mock.secret("Hidden Holiday"), Date(1, 1, 1), Date(1, 1, 22)),
}
C_Calendar = {
    GetMonthInfo = function() return { year = 2026, month = 12 } end,
    GetNumDayEvents = function(offset, day)
        Eq(offset, 1, "read the current day relative to the displayed calendar month")
        Eq(day, 1, "read the native calendar day")
        return #rows
    end,
    GetDayEvent = function(_, _, i) return rows[i] end,
    GetHolidayInfo = function(_, _, i)
        if i <= 2 then return { name = "Feast of Winter Veil", startTime = veil.startTime, endTime = veil.endTime } end
    end,
}
local memories = ns.JournalMemories
T.Check(memories.MarkMoment(), "mark an outdoor moment")
local marks = memories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)
local mark = marks[#marks]
Eq(table.concat(mark.calendarHolidays or {}, ", "), "Feast of Winter Veil, Lunar Festival",
    "keep overlapping active listings across New Year, excluding expired and private rows")
memories.SetEncounterNote(ns.ownGUID, mark, "The lights were still up.")
local edited = memories.GetEncounterNote(ns.ownGUID, mark.ref)
Eq(edited.calendarHolidays and edited.calendarHolidays[1], "Feast of Winter Veil", "editing preserves observed calendar context")
Eq(edited.note, "The lights were still up.", "editing preserves the author's words")
Eq(#Moments(), 10, "calendar listings create no character event")
C_Calendar, C_DateAndTime = nil, nil

T.Section("mapped own event quests and casts work without companion addons")
mock.mapID, mock.zone, mock.subZone = 1429, "Elwynn Forest", "Goldshire"
mock.mapNames[1429] = mock.zone
mock.now = mock.now + T.DAY
mock.fire("PLAYER_ENTERING_WORLD", false, false)
ns.Fire("SD_WORLD_SETTLED")
local questTitle = "The Darkmoon Faire"
local previousTitle = C_QuestLog.GetTitleForQuestID
C_QuestLog.GetTitleForQuestID = function(id) if id == 7905 then return questTitle end end
mock.fire("QUEST_ACCEPTED", 7905)
mock.fire("QUEST_REMOVED", 7905)
local function TurnIn(id)
    mock.now = mock.now + 2
    mock.fire("QUEST_TURNED_IN", id, 100, 0)
    local records = ns.Journey.Range(journey, "questEpisodes", mock.now, mock.now + 1)
    return records[#records]
end
Eq(TurnIn(7905).worldEvent, "darkmoon", "a native fair hand-in identifies the event")
Eq(TurnIn(95063).worldEvent, "bloodmaster", "a native Bloodmaster's Ring hand-in identifies the event")
Eq(TurnIn(94668).worldEvent, "bloodmaster", "earlier ring stages also share the event")
Eq(TurnIn(5721).worldEvent, "darrowshire", "a native Darrowshire hand-in identifies the event")
Eq(TurnIn(6403).worldEvent, "masquerade", "Windsor's route identifies the beginning-at-the-gate quest")
Eq(TurnIn(99435).worldEvent, "masquerade", "the underway quest identifies the same procession hand-in")
Eq(TurnIn(8860).worldEvent, "newYearFireworks", "New Year quest evidence stays distinct from the Lunar Festival")
Eq(TurnIn(97521).worldEvent, nil, "an unrelated quest stays unrelated")
C_QuestLog.GetTitleForQuestID = previousTitle

local before = #Moments()
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-0-00000001", 1328348)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0-00000002", mock.secret(1328348))
Eq(#Moments(), before, "someone else's cast and a secret spell identify no personal use")
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0-00000002", 1328348)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0-00000002", 1328348)
Eq(#Moments(), before + 1, "keep one completed use of Violet Dust")
Eq(Moments()[before + 1] and Moments()[before + 1].kind, "violetDust", "record a cast, independent of any camp benefits")

T.Section("actual interactions and deliberate encounters establish distinct memories")
local sayge = { guid = "Creature-0-1-1-1-14822-0000000001", isPlayer = false, name = { "Sayge" } }
mock.SetUnit("target", sayge)
mock.fire("GOSSIP_SHOW")
Eq(#Moments(), before + 1, "the current target does not identify a conversation")
mock.SetUnit("target", T.F.STRANGER)
mock.SetUnit("npc", sayge)
mock.fire("GOSSIP_SHOW")
mock.fire("GOSSIP_SHOW")
Eq(Moments()[before + 2] and Moments()[before + 2].kind, "faireTalk", "a fair conversation uses the actual NPC")
Eq(#Moments(), before + 2, "repeat dialogue refreshes do not write another visit")

local egg = "GameObject-0-1-1-1-113769-0000000001"
mock.loot = { { sources = { egg, 1, "GameObject-0-1-1-1-11713-0000000002", 1 } } }
mock.fire("LOOT_OPENED", false, false)
mock.loot = { { sources = { egg, 1 } } }
mock.fire("LOOT_OPENED", false, true)
Eq(#Moments(), before + 2, "ambiguous or container loot does not establish an egg opening")
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_OPENED", false, false)
Eq(Moments()[before + 3] and Moments()[before + 3].kind, "noblegardenEgg", "one identified egg opening is recorded")
Eq(#Moments(), before + 3, "the same loot window adds only one memory")
mock.loot = {}

local stitches = { guid = "Creature-0-1-1-1-412-0000000001", isPlayer = false,
    name = { "Stitches" }, classification = "elite" }
mock.SetUnit("target", stitches)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#Moments(), before + 3, "the event sighting is scoped to Duskwood")
mock.mapID, mock.zone, mock.subZone = 1431, "Duskwood", "Darkshire"
mock.mapNames[1431] = mock.zone
mock.fire("PLAYER_TARGET_CHANGED")
Eq(Moments()[before + 4] and Moments()[before + 4].name, "Stitches", "a deliberate sighting is remembered in Duskwood")
Eq(Moments()[before + 4].worldEvent, "stitches", "the sighting keeps its named encounter")

local pirate = "Creature-0-1-1-1-14508-0000000001"
local crier = "Creature-0-1-1-1-269863-0000000001"
Announce("CHAT_MSG_MONSTER_YELL", "I have extra treasure for you at the Gurubashi Arena!", herald.guid)
Announce("CHAT_MSG_MONSTER_YELL", "Rend Blackhand has not been slain!", crier)
Eq(#Moments(), before + 4, "unrelated speakers and denials supply no event result")
Announce("CHAT_MSG_MONSTER_YELL", "I have extra treasure for you at the Gurubashi Arena!", pirate)
Announce("CHAT_MSG_MONSTER_YELL", "Heroes of the Alliance have slain Rend Blackhand, cruel warchief of Blackrock's Dark Horde!", crier)
Eq(Moments()[before + 5] and Moments()[before + 5].state, "reported", "the herald's words identify contest news")
Eq(Moments()[before + 5] and Moments()[before + 5].mapID, nil, "distant news is not placed at the listener")
Eq(Moments()[before + 6] and Moments()[before + 6].title, "the fall of Rend Blackhand", "the crier's report identifies the news")
local windsor = { guid = "Creature-0-1-1-1-12580-0000000001", isPlayer = false, name = { "Reginald Windsor" } }
mock.SetUnit("nameplate3", windsor)
mock.mapID, mock.zone, mock.subZone = 1453, "Stormwind City", "Valley of Heroes"
mock.mapNames[1453] = mock.zone
Announce("CHAT_MSG_MONSTER_YELL", "Follow me, friends. To Stormwind Keep!", windsor.guid)
Eq(Moments()[before + 7] and Moments()[before + 7].title, "the Great Masquerade",
    "a witnessed procession cue can be kept without the quest")
Eq(Moments()[before + 7] and Moments()[before + 7].source, "nearby", "the visible Windsor supports local news")

T.Section("native Copy preserves an event action, hand-in and authored note in their reading")
local Diary = ns.UI.YourDiary
local function Copy(at, expanded, requireDetails)
    ns.UI.ShowJournal(nil, "journey")
    T.Check(Diary.OpenOutingAt(at), "open the recorded outing")
    local page = ns.UI.JourneyPage()
    if expanded then
        local opened
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then
                if page.outingDetails ~= row.detailScope then row.action() end
                opened = true
                break
            end
        end
        if requireDetails then T.Check(opened, "a calendar mark alone makes Details accessible") end
    end
    local show = StaticPopup_Show
    local box = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, words) self.words = words end }
    StaticPopup_Show = function() return { EditBox = box } end
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    StaticPopup_Show = show
    ns.UI.CloseJournal()
    return box.words
end
local function Read(at, requireDetails)
    local main, details = Copy(at), Copy(at, true, requireDetails)
    if os.getenv("AD_EVENT_READINGS") then io.write(main, "\n\n", details, "\n\n") end
    return main, details
end

local main, details = Read(edited.at, true)
T.Check(main:find(edited.note, 1, true) and not main:find("Lunar Festival", 1, true),
    "the ordinary diary keeps the author's note without calendar claims")
T.Check(details:find("The calendar listed Feast of Winter Veil, Lunar Festival.", 1, true),
    "expanded Copy gives the overlapping calendar listings")

mock.now = ns.DayStart(mock.now) + T.DAY + 10 * 3600
mock.mapID, mock.zone, mock.subZone = 1429, "Elwynn Forest", "Goldshire"
mock.SetUnit("npc", sayge)
mock.fire("ZONE_CHANGED_NEW_AREA")
ns._test.JourneyTick()
mock.fire("GOSSIP_SHOW")
local visited = mock.now
main, details = Read(visited)
T.Check(main:find("I spoke to Sayge at the Darkmoon Faire.", 1, true),
    "a quiet visit reaches the ordinary diary")
T.Check(not details:find("I received a fortune", 1, true), "opening dialogue says nothing about a fortune")

mock.now = mock.now + T.DAY
mock.fire("ZONE_CHANGED_NEW_AREA")
ns._test.JourneyTick()
local ring = TurnIn(95063)
main, details = Read(ring.t)
T.Check(main:find("I turned in “Bloodmaster", 1, true) and not details:find("I won", 1, true),
    "a ring quest receipt does not imply a witnessed fight or result")
mock.now = mock.now + T.DAY
Diary.BookText.Settle(mock.now)
local settled = Copy(ring.t)
T.Check(settled:find("I turned in “Bloodmaster", 1, true), "settled Copy keeps the native event hand-in")
