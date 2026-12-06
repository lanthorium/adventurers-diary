local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot(true)
local History, Journey = ns.LifeHistory, ns.Journey
local owner, other, guid = ns.ownGUID, "Player-1-ALT", F.STRANGER.guid
local map = 1412
local staff, grain = "|Hitem:90015|h[Trail Staff]|h", "|Hitem:90016|h[Spring Grain]|h"
local journey = Journey.For(owner) or Journey.Begin(owner, mock.now, 12, map)
mock.SetUnit("NPC", F.STRANGER)

local function Trade(contents, outcome)
    contents.given, contents.received = contents.given or {}, contents.received or {}
    mock.trade = contents
    mock.fire("TRADE_SHOW")
    mock.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    mock.fire("TRADE_CLOSED")
    mock.fire("UI_INFO_MESSAGE", outcome or 251)
    return ns._test.LatestInteraction(guid, "trade")
end

local function Wear(row, time, link, copy)
    return Journey.Append(journey, "upgrades", { t = time, found = row.time, link = link,
        from = "trade", guid = guid, itemGUID = copy, tradeId = row.context.tradeId }, { mapID = map })
end

local function Adventure(book, family, id)
    return History.Select(book, "adventure", book.owner .. "/" .. family .. ":" .. id)[1]
end

local function Includes(docs, target)
    for _, doc in ipairs(docs) do if doc == target then return true end end
    return false
end

Section("one confirmed transfer and its worn copy share one account")
ns.db.meta.nextTradeId = 10000
local row = Trade({ moneyGiven = 1250, given = { { name = "Spring Grain", link = grain, count = 2 } },
    received = { { name = "Trail Staff", link = staff, count = 1 } } })
Check(row, "the actual capture emitted a confirmed trade")
row.mapID = map
local wear = Wear(row, row.time, staff, "Item-1-WORN")
local book = History.Build(owner)
local account = Adventure(book, "trade", row.context.tradeId)
Check(account and #account.blocks == 2, "trade plus exact wear must stay in a single experience")
local partner = ns.Characters.FullName(guid)
Eq(account.blocks[1].text, "I gave " .. partner .. " 2 × Spring Grain and 12s 50c for Trail Staff.",
    "the confirmed transfer preserves observed consideration, the partner and the acquisition")
Eq(account.blocks[2].text, "I put on Trail Staff from the trade.", "same-second wear follows the acquisition")
Check(account.coverage["equipment:" .. wear.diaryRecordID], "the wear has its own coverage obligation")
Check(Includes(History.Select(book, "date", ns.DayStart(row.time)), account), "date uses the published account")
Check(Includes(History.Select(book, "person", guid), account), "person uses the published account")
Check(Includes(History.Select(book, "place", map), account), "place uses the published account")
Check(Includes(History.Select(book, "keepsake", 90015), account), "keepsake uses the published account")
Eq(#History.Build(other).documents, 0, "another character cannot inherit this acquisition")
Eq(Adventure(History.Build(owner), "trade", row.context.tradeId).blocks[2].id, account.blocks[2].id,
    "rebuilding does not give the wear a new identity")
Eq(row.context.given[1].count, 2, "building changes neither side of the saved trade")

row.context.received[1].itemGUID = "Item-1-OTHER"
local contradicted = History.Build(owner)
Eq(#Adventure(contradicted, "trade", row.context.tradeId).blocks, 1, "another physical copy stays with its own trade")
Eq(Adventure(contradicted, "equipment", wear.diaryRecordID).blocks[1].text, "I put on Trail Staff.", "independent wear survives")
row.context.received[1].itemGUID = nil

Section("unknown consideration stays unknown and one design can have two histories")
mock.now = mock.now + 20
local uncertain = Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } })
local detached = Wear(uncertain, mock.now + 1, staff, nil)
local uncertainBook = History.Build(owner)
local trade = Adventure(uncertainBook, "trade", uncertain.context.tradeId)
local equipment = Adventure(uncertainBook, "equipment", detached.diaryRecordID)
Eq(#trade.blocks, 1, "wear without evidence of the physical copy stays separate")
Eq(trade.blocks[1].text, "I received Trail Staff from " .. partner .. ".", "missing consideration remains a neutral transfer")
Eq(equipment.blocks[1].text, "I put on Trail Staff.", "the second copy does not inherit the first copy's source")
Check(Includes(History.Select(uncertainBook, "keepsake", 90015), trade)
    and Includes(History.Select(uncertainBook, "keepsake", 90015), equipment),
    "same-design items remain discoverable without combining occurrences")

local before = ns.Interactions.Count(guid)
Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } }, 250)
Eq(ns.Interactions.Count(guid), before, "acceptance and cancellation do not create a transfer")

Section("legacy acquisition is readable without retroactive trade attribution")
ns.Firsts.Held(journey, {})
local first = ns.Firsts.Found(journey, "rare", { t = mock.now, link = staff, from = "trade", guid = guid })
local milestone = Adventure(History.Build(owner), "first-item", first.diaryRecordID)
Eq(milestone.blocks[1].text, "My first recorded blue item was Trail Staff.",
    "the legacy milestone supplies neither a payment claim nor a gift claim")

Section("ambiguous copies cannot inherit one single-copy receipt")
mock.now = mock.now + 30
local claimed = Trade({ received = { { name = "Trail Staff", link = staff, count = 1 } } })
local firstCopy = Wear(claimed, mock.now + 1, staff, "Item-1-ONE")
local secondCopy = Wear(claimed, mock.now + 2, staff, "Item-1-TWO")
local competed = History.Build(owner)
Eq(#Adventure(competed, "trade", claimed.context.tradeId).blocks, 1, "conflicting copy claims do not attach to the receipt")
Check(Adventure(competed, "equipment", firstCopy.diaryRecordID)
    and Adventure(competed, "equipment", secondCopy.diaryRecordID), "both independent wear records remain readable")

Section("a shared item history is read from the recipient's side")
local mantleID = 90019
local mantle = "|cff1eff00|Hitem:90019|h[Ember Mantle]|h|r"
mock.now = mock.now + 30
mock.mapNames[map] = "Mulgore"
ns.Diary.Add(guid, { quiet = true })
local received = Trade({ received = {
    { name = "Ember Mantle", link = mantle, count = 1 },
    { name = "Spring Grain", link = grain, count = 1 },
} })
local storyLeg = received.context.received[1]
storyLeg.itemStory = {
    { kind = "craft", time = mock.now - 7200, mapID = map },
    { kind = "victory", time = mock.now - 600 },
}
ns.History.RecordRevision(owner, received, "interactions", { counterpart = guid })
ns.Touch()
local sought = "I received Ember Mantle from " .. partner .. ", along with its history."
local previous = "They made it in Mulgore."
local victory = "They were wearing it when a fight ended in victory."
local Text = ns.UI.JourneyText
local recap = ns.JourneyRecap
local entry = recap.Gather(journey, mock.now, mock.now + 1, recap.Context(owner, mock.now + 1))
local details = table.concat(Text.Lines(entry, mock.now, nil, true, nil, nil, nil, true), " ")
Check(details:find(sought, 1, true) and details:find(previous, 1, true) and details:find(victory, 1, true),
    "trade Details keeps the recipient's transfer and the previous owner's reported deeds")
Check(not details:find("I made Ember Mantle", 1, true), "a previous owner’s deed is never attributed to the recipient")
Check(not table.concat(Text.Lines(entry, mock.now), " "):find(previous, 1, true),
    "the old owner's chapters stay beside the trade in Details")

local Subject = ns.UI.YourDiary.SubjectHistory
local subject = { kind = "item", id = mantleID, label = "Ember Mantle" }
local reading = Subject.Reading(owner, subject)
local itemWords = reading and reading.rows[1] and reading.rows[1].words
Check(itemWords and itemWords:find(sought, 1, true) and itemWords:find(previous, 1, true),
    "the item history shows the exact received leg even if the player never wears it")
ns.UI.ShowJournal(nil, "journey")
local view = ns.UI.YourDiary.MemoryHistory
Check(view.OpenSubject(subject), "the existing item history reader opens the shared story")
local shown = false
for _, item in ipairs(view.View().rows.data) do
    if item.words and item.words:find(sought, 1, true) then shown = true; break end
end
Check(shown, "the reader lays out the recipient's paragraph")
Check(Subject.Write(owner, subject), "the recipient can write this item history")
local written = Subject.Reading(owner, subject)
local block = written.edition.parts[1].blocks[1]
local claim = block.claims and block.claims[1]
Check(claim and claim.sources[1].ref == ns.History.TradeLineRef(received, "received", storyLeg.slot),
    "the kept writing links the previous history to the received slot")
local copy = Subject.Copy(written)
Check(copy and copy:find(sought, 1, true) and copy:find(victory, 1, true),
    "native item history Copy keeps the recipient's perspective and the prior chapters")
local ordinary = { kind = "item", id = 90016, label = "Spring Grain" }
local ordinaryReading = Subject.Reading(owner, ordinary)
Check(ordinaryReading and #ordinaryReading.rows > 0, "the other item can be read in its own history")
for _, item in ipairs(ordinaryReading.rows) do
    Check(not item.words:find(previous, 1, true), "a different leg inherits none of the provenance")
end

ns.SetSetting("keepRoute", false)
local _, _, _, _, receiptTip = ns.UI.DescribeItem({ kind = "row", row = received, time = received.time }, guid)
Check(receiptTip and receiptTip:find(sought, 1, true) and receiptTip:find(previous, 1, true),
    "the People trade receipt can show the history with route recording off")

Section("an inherited history credits each contributor in the same item account")
ns.SetSetting("keepRoute", true)
mock.now = mock.now + 30
local spoolID = 90020
local spool = "|Hitem:90020|h[Silver Spool]|h"
local relay = Trade({ received = { { name = "Silver Spool", link = spool, count = 1 } } })
local relayLeg = relay.context.received[1]
relayLeg.itemHistory = {
    { author = "Alda Reed", time = mock.now - 200, onward = true,
        facts = { { kind = "craft", time = mock.now - 400, mapID = map } } },
    { author = "Cass Vale", time = mock.now - 100, onward = true, facts = {} },
    { author = partner, time = mock.now, onward = false,
        facts = { { kind = "wear", time = mock.now - 50, mapID = map } } },
}
ns.History.RecordRevision(owner, relay, "interactions", { counterpart = guid })
ns.Touch()
local relaySubject = { kind = "item", id = spoolID, label = "Silver Spool" }
local relayOpening = "I received Silver Spool from " .. partner .. ", along with its history."
local chain = "Alda Reed made it in Mulgore. Cass Vale passed it on. " .. partner .. " wore it in Mulgore."
local relayView = Subject.Reading(owner, relaySubject)
local relayWords = relayView and relayView.rows[1] and relayView.rows[1].words
Eq(relayWords, relayOpening .. " " .. chain, "each part is credited in order, even a handoff without milestones")
local relayEntry = recap.Gather(journey, mock.now, mock.now + 1, recap.Context(owner, mock.now + 1))
local relayDetails = table.concat(Text.Lines(relayEntry, mock.now, nil, true, nil, nil, nil, true), " ")
Check(relayDetails:find(chain, 1, true), "an ordinary item with inherited history appears in trade Details")
Check(Subject.Write(owner, relaySubject), "the recipient can write this inherited history")
local relayWritten = Subject.Reading(owner, relaySubject)
local relayCopy = Subject.Copy(relayWritten)
Check(relayCopy and relayCopy:find(chain, 1, true), "native Copy retains the named contributors")
local relayClaim = relayWritten.edition.parts[1].blocks[1].claims[1]
Check(relayClaim and relayClaim.sources[1].ref == ns.History.TradeLineRef(relay, "received", relayLeg.slot)
    and table.concat(relayClaim.sources[1].fields, " "):find("itemHistory", 1, true),
    "the written version cites the inherited history from the exact received slot")
