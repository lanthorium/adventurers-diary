local T = ...
local mock, F, Eq, Check = T.mock, T.F, T.Eq, T.Check
local Trace, Replay = dofile("Dev/Replay/Trace.lua"), dofile("Dev/Replay/Replay.lua")
local epoch, started = 1800000000, 1000
mock.now, mock.monotonic = epoch, started
mock.SetUnit("player", F.SELF)
mock.SetUnit("NPC", F.GARRICK)
mock.mapID, mock.zone, mock.subZone = 1436, "Westfall", "Moonbrook"
mock.position = { x = 0.4, y = 0.6 }
mock.world = { x = -10750, y = 1520, inst = 0 }
local item = "|cffffffff|Hitem:4242::::::::::::|h[Traveler's Compass]|h|r"
local copy = "Item-PRIVATE-COMPass"
local recipe = 731
LOOT_ITEM_SELF = "You get: %s."
LOOT_ITEM = "%1$s gets: %2$s."
local relic = "|cffa335ee|Hitem:9011::::::::::::|h[Clockwork Relic]|h|r"
local otherRelic = "|cffa335ee|Hitem:9012::::::::::::|h[Other Relic]|h|r"
local rawWolf = "Creature-0-4615-1-72-2955-000046CD8A"
local recap
C_DeathRecap = { GetRecapEvents = function() return recap end }
C_Item.GetItemMaxStackSizeByID = function(id) if id == 4242 then return 1 end end
C_TradeSkillUI = {
    GetRecipeInfo = function(id) if id == recipe then return { name = "Travel Compass", learned = true } end end,
    GetRecipeOutputItemData = function(id) if id == recipe then return { itemID = 4242 } end end,
    GetProfessionInfoByRecipeID = function() return { professionName = "Engineering", professionID = 202 } end,
}
local offered
local button = CreateFrame("Button")
TradePlayerItem1ItemButton = button
local cursor
C_Cursor = { GetCursorItem = function() return cursor end }
C_Item.DoesItemExist = function(location) return location ~= nil end
C_Item.GetItemGUID = function(location) return location.id end
C_Item.GetItemLink = function(location) return location.link end
GetTradePlayerItemInfo = function(slot) if offered and slot == 1 then return "Traveler's Compass", nil, 1 end end
GetTradePlayerItemLink = function(slot) if offered and slot == 1 then return item end end
GetTradeTargetItemInfo = function() end
GetTradeTargetItemLink = function() end
GetPlayerTradeMoney = function() return 0 end
GetTargetTradeMoney = function() return 0 end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
dofile("Dev/Replay/Collector/AdventurersDiaryRecorder/Recorder.lua")
local command = SlashCmdList.ADVENTURERSDIARYRECORDER
command("start")
local function Fire(at, event, ...)
    mock.monotonic = started + at / 1000
    mock.fire(event, ...)
end

T.Section("mixed capture retains only the confirmed typed observations")
Fire(20000, "TRADE_SKILL_CRAFT_BEGIN", recipe)
Fire(21000, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 4242, hyperlink = item, itemGUID = copy, operationID = 771 })
Fire(21100, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 4242, hyperlink = item, itemGUID = copy, operationID = 771 })
Fire(22000, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 4242, hyperlink = item, itemGUID = copy, quantity = mock.secret(1) })
Fire(23000, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 4242, hyperlink = item, quantity = 1, isEnchant = mock.secret(false) })
offered = true
Fire(26000, "TRADE_SHOW")
Fire(26100, "TRADE_ACCEPT_UPDATE", 1, 1)
offered = nil
Fire(26200, "TRADE_CLOSED")
Fire(26300, "UI_INFO_MESSAGE", 251, "private text incidentally delivered with the signal")
offered = true
Fire(30000, "TRADE_SHOW")
Fire(30100, "TRADE_ACCEPT_UPDATE", 1, 1)
Fire(30200, "UI_INFO_MESSAGE", 250, "private cancellation message")
offered = nil
Fire(34000, "TRADE_SHOW")
cursor = { id = copy, link = item }
local preClick = button:GetScript("PreClick")
if preClick then preClick(button, "LeftButton", false) end
offered = true
Fire(34100, "TRADE_PLAYER_ITEM_CHANGED", 1)
cursor = nil
Fire(34200, "TRADE_ACCEPT_UPDATE", 1, 1)
offered = nil
Fire(34300, "TRADE_CLOSED")
Fire(34400, "UI_INFO_MESSAGE", 251)
Fire(40000, "PLAYER_LEAVING_WORLD")
mock.inInstance, mock.instanceID, mock.instanceType, mock.instanceName = true, 36, "party", "The Deadmines"
mock.mapID, mock.zone, mock.subZone = 291, "The Deadmines", ""
mock.SetUnit("party1", F.GARRICK)
mock.groupSize = 2
Fire(44000, "PLAYER_ENTERING_WORLD")
local function Loot(at, message, actor)
    Fire(at, "CHAT_MSG_LOOT", message, "Original owner name", "", "", "", "", 0, 0, "", 0, at, actor)
end
Loot(50000, (LOOT_ITEM_SELF):format(relic), F.SELF.guid)
Loot(51000, "Original owner name gets: " .. otherRelic .. ".", F.GARRICK.guid)
Loot(52000, "Original owner name gets: " .. relic .. ".", mock.secret(F.GARRICK.guid))
recap = { { sourceGUID = rawWolf, sourceName = "Dread Wolf", destGUID = F.SELF.guid,
    timestamp = epoch + 65, event = "SPELL_DAMAGE", spellName = "Sharp Bite", causedDeath = true, overkill = 1 } }
mock.dead = true
Fire(65000, "PLAYER_DEAD")
Fire(66000, "PLAYER_REGEN_ENABLED")
mock.dead = false
Fire(69000, "PLAYER_UNGHOST")
recap = { { sourceGUID = rawWolf, sourceName = "Wrong Witness", destGUID = F.GARRICK.guid,
    timestamp = epoch + 110, event = "SPELL_DAMAGE", spellName = "Sharp Bite", causedDeath = true } }
mock.dead = true
Fire(110000, "PLAYER_DEAD")
Fire(111000, "PLAYER_REGEN_ENABLED")
mock.dead = false
Fire(115000, "PLAYER_UNGHOST")
recap = { { sourceGUID = F.GARRICK.guid, sourceName = "Private attacker name", destGUID = F.SELF.guid,
    timestamp = epoch + 140, event = "SWING_DAMAGE", causedDeath = true, overkill = 1 } }
mock.dead = true
Fire(140000, "PLAYER_DEAD")
Fire(141000, "PLAYER_REGEN_ENABLED")
mock.dead = false
Fire(145000, "PLAYER_UNGHOST")
recap = { { sourceGUID = F.GARRICK.guid, sourceName = mock.secret("Hidden attacker name"), destGUID = F.SELF.guid,
    timestamp = epoch + 160, event = "SWING_DAMAGE", causedDeath = true } }
mock.dead = true
Fire(160000, "PLAYER_DEAD")
Fire(161000, "PLAYER_REGEN_ENABLED")
mock.dead = false
Fire(165000, "PLAYER_UNGHOST")
mock.monotonic = started + 180
mock.tickers[1].fn()
command("stop")

local input = table.concat(AdventurersDiaryRecorderTrace, "\n")
local trace = Trace.Parse(input)
local changedPartner = input:gsub("(T|26100|TRADE_ACCEPT_UPDATE|)1|", function(prefix) return prefix .. "9|" end, 1)
Check(changedPartner ~= input and not pcall(Trace.Parse, changedPartner), "a malformed snapshot cannot change the accepted partner")
local loadAddon, ns = mock.LoadAddon
mock.LoadAddon = function(...)
    ns = loadAddon(...)
    return ns
end
local result = Replay.Run(trace, ".", ".", mock, nil, true)
mock.LoadAddon = loadAddon
Eq(#(result.workmanship or {}), 1, "the recorder round trip emits one exact crafted output")
local made = result.workmanship[1]
Eq(made.itemID, 4242, "typed craft result binds the exact item")
Eq(made.recipeID, recipe, "a separately recorded matching recipe begin supplies the recipe")
Eq(made.quantity, 1, "readable nonstackable output supports one copy")
Check(made.itemGUID and made.itemGUID ~= copy, "craft identity uses a trace-local alias")
Eq(#(result.trades or {}), 2, "only confirmed trades are replayed")
Eq(result.trades[1].context.given[1].count, 1, "the accepted offer survives cleared window slots")
Eq(result.trades[1].context.given[1].itemGUID, nil, "matching item type does not prove a trade's exact copy")
Eq(result.trades[2].context.given[1].itemGUID, made.itemGUID, "a proved cursor item retains its craft alias across trade")
Eq(made.tradeId, result.trades[2].context.tradeId, "the normal capture attaches only the proved exact outgoing trade")
Check(not input:find(copy, 1, true) and not input:find(F.GARRICK.guid, 1, true)
    and not input:find("private", 1, true), "no raw player or item identifiers or trade messages enter the trace")
local loot = assert(result.loot, "the mixed replay returned no owned dungeon loot observations")
Eq(#loot, 2, "only usable own and guildmate ownership survive")
Eq(loot[1].itemID, 9011, "the owner's readable receipt remains the owner's")
Eq(loot[1].member, 0, "the receipt names the trace owner")
Eq(loot[2].itemID, 9012, "the second receipt remains the other companion's")
Check(loot[2].member and loot[2].member > 0, "an unavailable GUID never identifies the companion's receipt")
Check(not input:find("Original%%20owner%%20name"), "the collector records ownership without real loot-chat names")
local deaths = assert(result.deaths, "the replay returned no owner death observations")
Eq(#deaths, 4, "all observed deaths survive the mixed replay")
Eq(deaths[1].npcID, 2955, "the attributable recap confirms the exact creature type")
Eq(deaths[1].spell, "Sharp Bite", "the matching victim's damage record supplies the fatal spell")
Eq(deaths[2].npcID, nil, "a coincident recap for somebody else never names the owner's killer")
Eq(deaths[3].killerGUID, "Player-9999-00000001", "a readable player source name preserves the confirmed actor alias")
Eq(deaths[4].killerGUID, nil, "a player GUID with an unavailable recap name remains unconfirmed")
Check(not input:find("Private%%20attacker%%20name"), "the name's availability does not retain the name itself")
Check(not input:find(rawWolf, 1, true) and not input:find("Wrong%%20Witness"), "no raw creature token or other victim's hits are retained")

T.Section("reader evidence only certifies the attributable mixed-outing facts")
local fatality, unproven, certified
for _, outing in ipairs(result.outings) do
    for _, evidence in ipairs(outing.evidence or {}) do
        if evidence.text:find("Dread Wolf", 1, true) then
            fatality = fatality or evidence
            for _, claim in ipairs(evidence.claims) do
                if claim.predicate == "death.killed" and claim.bound and claim.words:find("Sharp Bite", 1, true) then
                    certified = claim
                end
            end
        elseif evidence.text:find("Wrong Witness", 1, true) then
            unproven = evidence
        end
    end
end
Check(fatality and not unproven, "the production reader only names the corroborated killer")
Check(certified, "the displayed fatal spell binds to the exact retained revision")

T.Section("the replay explains the path from a recorded moment to the dated reading")
local gift, detail, omitted
for _, outing in ipairs(result.outings) do
    local trace = assert(outing.decisionTrace, "the Copy action did not return a decision trace")
    for _, moment in ipairs(trace.moments) do
        for _, index in ipairs(moment.lines) do
            local line = trace.lines[index]
            if line.section == "main" and moment.title == "Traveler's Compass" then gift = moment end
        end
        for _, index in ipairs(moment.sourceLines or {}) do
            local line = trace.lines[index]
            if line.section == "details" and line.text:find("Sharp Bite", 1, true) then detail = moment end
        end
        if moment.destination == "omitted" then omitted = moment end
    end
    for _, line in ipairs(trace.lines) do Check(line.text ~= "Add note", "the trace excludes note actions") end
end
Check(gift and gift.destination == "main" and gift.reason == "ranked-selection", "the exact gift is traced to the main reading")
Check(detail and detail.destination == "details" and detail.reason == "recorded-detail", "the fatal spell has an attributed Details row")
Check(omitted and #omitted.lines == 0 and omitted.reason, "a retained moment without a line explains its omission")

local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local death = deaths[1]
local note = "I dropped my torch."
local encounter = { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, encounter, note), "annotate the observed death")
local main, _, box = Copy(ns, death.t, false)
Check(main:find("Dread Wolf.", 1, true) and main:find("\n\nYour note\n" .. note, 1, true),
    "identify the annotated death: " .. main)
ns.Deaths.Confirm(death, { source = "recap", name = death.name, npcID = death.npcID, spell = "Sharp Bite",
    prior = { name = "Cave Bat", spell = "Raking Claw" } })
Eq(box.text, "", "changing the death source clears the short reading")
local expanded = Copy(ns, death.t, true)
local _, count = expanded:gsub("Sharp Bite", "")
Eq(count, 1, "expanded Copy gives the supported fatal spell once: " .. expanded)
Check(expanded:match("Details.*Sharp Bite"), "the fatal spell belongs under Details")
local letter = Copy(ns, death.t, true, true)
Check(letter:find("Dear …,\n\n" .. expanded:match("^.-\n\n(.*)$") .. "\n\nUntil next time,", 1, true),
    "the letter keeps the same death, note and details")
local other = deaths[2]
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID,
    { ref = "death:" .. other.id, at = other.t, death = true }, "My second torch went out."), "annotate an unnamed death")
local plainDeath = Copy(ns, other.t, true)
local _, repeated = plainDeath:gsub(ns.UI.Format.Clock(other.t) .. ", I died in The Deadmines", "")
Eq(repeated, 1, "an identical death anchor stays only with its note")
local _, _, openLetter = Copy(ns, other.t, true, true)
ns.PublishedBook.InvalidateSource(ns.ownGUID, ns.History.Ref(other, "deathHistory"), true)
Eq(openLetter.text, "", "erasing the bound death source clears the open letter")
