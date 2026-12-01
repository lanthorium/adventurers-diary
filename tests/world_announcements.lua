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
