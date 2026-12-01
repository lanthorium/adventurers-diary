local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Diary = ns.UI.YourDiary
local journey = ns.Journey.Begin(ns.ownGUID, mock.now, 8, 1429)
local chains = {
    { name = "Milly’s harvest", map = 1429, steps = {
        { 3903, "Milly Osworth", 9296, "Milly Osworth", "Willem sent me to Milly Osworth" },
        { 3904, "Milly's Harvest", 9296, "Milly Osworth", "I brought Milly her crates of grapes" },
        { 3905, "Grape Manifest", 952, "Brother Neals", "I delivered Milly’s grape manifest to Brother Neals" },
    } },
    { name = "Maybell and Tommy Joe", map = 1429, steps = {
        { 106, "Young Lovers", 252, "Tommy Joe Stonefield", "I carried Maybell’s letter to Tommy Joe" },
        { 111, "Speak with Gramma", 248, "Gramma Stonefield", "I asked Gramma Stonefield for help" },
        { 107, "Note to William", 253, "William Pestle", "I took Gramma’s note to William Pestle" },
        { 112, "Collecting Kelp", 253, "William Pestle", "I brought William the crystal kelp" },
        { 114, "The Escape", 251, "Maybell Maclure", "I delivered William’s invisibility potion to Maybell" },
    } },
    { name = "The sleeping druids", map = 1438, steps = {
        { 475, "A Troubling Breeze", 2107, "Gaerolas Talvethren", "I found Gaerolas Talvethren in Starbreeze Village" },
        { 476, "Gnarlpine Corruption", 2078, "Athridas Bearmantle", "I brought Athridas the warning Gaerolas was too wounded to carry" },
        { 483, "The Relics of Wakening", 2078, "Athridas Bearmantle", "I gave Athridas the Relics of Wakening from the barrow" },
        { 486, "Ursal the Mauler", 2078, "Athridas Bearmantle", "I brought Athridas word that Ursal the Mauler was dead" },
    } },
    { name = "Tarindrella’s investigation", map = 1438, steps = {
        { 458, "The Woodland Protector", 1992, "Tarindrella", "I found Tarindrella in Shadowglen" },
        { 459, "The Woodland Protector", 1992, "Tarindrella", "I brought Tarindrella the Fel Moss" },
        { 97977, "Nature's Call", 1992, "Tarindrella", "I brought Tarindrella the Gnarlpine totems" },
    } },
    { name = "Windsor’s escape", map = 1428, steps = {
        { 4241, "Marshal Windsor", 9023, "Marshal Windsor", "I found Marshal Windsor in a cell beneath Blackrock Mountain" },
        { 4242, "Abandoned Hope", 9560, "Marshal Maxwell", "I carried Windsor’s bad news back to Marshal Maxwell" },
        { 4264, "A Crumpled Up Note", 9023, "Marshal Windsor", "I gave Windsor the crumpled note" },
        { 4282, "A Shred of Hope", 9023, "Marshal Windsor", "I brought Windsor the lost information" },
        { 4322, "Jail Break!", 9560, "Marshal Maxwell", "I reported Windsor’s escape from Blackrock Depths to Marshal Maxwell" },
    } },
    { name = "The Twilight texts", map = 1451, steps = {
        { 8318, "Secret Communication", 15306, "Bor Wildmane", "I delivered the Twilight’s coded pages to Bor Wildmane" },
        { 8323, "True Believers", 15194, "Hermit Ortell", "I brought Hermit Ortell the encrypted texts" },
        { 8324, "Still Believing", 15194, "Hermit Ortell", "I left the Twilight’s coded pages with Ortell" },
    } },
    { name = "Blackmaw’s roots, Alliance", map = 1448, steps = {
        { 92345, "Beneath Nordrassil", 4217, "Mathrengyl Bearwalker", "I brought the question of what was growing beneath Nordrassil to Mathrengyl Bearwalker" },
        { 92344, "Get to the Roots of It", 4217, "Mathrengyl Bearwalker", "I brought Mathrengyl the Nordrassil root caps from Blackmaw Hold" },
    } },
    { name = "Blackmaw’s roots, Horde", map = 1448, steps = {
        { 92346, "Beneath Nordrassil", 5770, "Nara Wildmane", "I sought Nara Wildmane’s counsel" },
        { 92343, "Get to the Roots of It", 5770, "Nara Wildmane", "I put the root caps from Blackmaw Hold in Nara Wildmane’s hands" },
    } },
    { name = "The Timbermaw counter-offensive", map = 1448, steps = {
        { 86814, "Blackmaw Counter-Offensive", 236573, "Gatekeeper Rageroar", "I reported to Gatekeeper Rageroar that the Timbermaw banner stood" },
        { 92065, "Blackmaw Reclamation", 236573, "Gatekeeper Rageroar", "I brought Rageroar Varrox Bleakhoof’s head" },
    } },
    { name = "Pix’s commissions", map = 1434, steps = {
        { 83934, "Show Me the Money!", 227853, "Pix Xizzix", "I brought Pix Xizzix a Tarnished Undermine Real" },
        { 96075, "In Demand - Blackrock Legal Records", 227853, "Pix Xizzix", "including the Bronzebeard marriage contract" },
        { 96076, "In Demand - Ancient Elven Curiosities", 227853, "Pix Xizzix", "the felvine seed, the ancient memento and the earthstone ring" },
        { 96088, "In Demand - Titan Relics", 227853, "Pix Xizzix", "I brought Pix Ysera’s Tear" },
    } },
    { name = "Shaper’s Terrace", map = 1449, steps = {
        { 95790, "Digestible Research", 8256, "Curator Thorius", "I returned the half-digested journal pages" },
        { 95924, "Panic at the Digsite", 8256, "Curator Thorius", "I reported to Thorius that the ravasaurs and Venomridge had been dealt with" },
        { 95925, "Mapping the Way Forward", 8256, "Curator Thorius", "I brought Thorius the map with the landmarks marked" },
    } },
    { name = "The ways of the Claw", map = 1450, steps = {
        { 5921, "Moonglade", 11802, "Dendrite Starblaze", "I met Dendrite Starblaze in Nighthaven" },
        { 5929, "Great Bear Spirit", 11802, "Dendrite Starblaze", "I returned to Dendrite after hearing the Great Bear Spirit’s lesson" },
        { 5931, "Back to Darnassus", 4217, "Mathrengyl Bearwalker", "I returned to Mathrengyl Bearwalker in Darnassus" },
        { 6001, "Body and Heart", 4217, "Mathrengyl Bearwalker", "Lunaclaw had been the last test for Bear Form" },
    } },
    { name = "Gakin’s binding trial", map = 1453, steps = {
        { 1688, "Surena Caledon", 6122, "Gakin the Darkbinder", "I brought Surena’s Choker to Gakin the Darkbinder" },
        { 1689, "The Binding", 6122, "Gakin the Darkbinder", "I returned the Bloodstone Choker to Gakin after the binding trial" },
    } },
    { name = "The dormant flame", map = 1432, steps = {
        { 94449, "Call of Fire", 257597, "Bruegs Kindleborn", "I found Bruegs Kindleborn in Dun Morogh" },
        { 94465, "Call of Fire", 257808, "Braldir Ashmantle", "I brought the Torch of the Dormant Flame to Braldir Ashmantle" },
        { 94466, "Call of Fire", 257808, "Braldir Ashmantle", "I gave Braldir the fire tar and reagent pouch" },
        { 94467, "Call of Fire", nil, nil, "At the Brazier of the Dormant Flame, I offered the glowing ember" },
        { 94468, "Call of Fire", 257597, "Bruegs Kindleborn", "I brought Bruegs the Torch of the Eternal Flame" },
    } },
}

local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local current
local build = "71139"
_G.GetBuildInfo = function() return "1.60.1", build, "", 16001 end
_G.GetQuestID = function() return current and current[1] end
C_QuestLog = setmetatable({
    GetTitleForQuestID = function(id)
        if current and current[1] == id then return current[2] end
    end,
}, { __index = C_QuestLog })

local function HandIn(step, npcID, at)
    current, mock.now = step, at
    mock.SetUnit("questnpc", npcID and { name = { step[4] },
        guid = ("Creature-0-0-0-0-%d-00000001"):format(npcID), isPlayer = false })
    mock.fire("QUEST_COMPLETE")
    mock.fire("QUEST_TURNED_IN", step[1], 50, 0)
    local record = journey.questEpisodes[#journey.questEpisodes]
    Eq(record.questID, step[1], "the quest event records the exact hand-in")
    Eq(record.handInNpcID, npcID, "the completion dialog records the recipient")
end

local function Start(map)
    local at = ns.DayStart(mock.now) + T.DAY + 36000
    mock.now, mock.mapID, mock.position = at, map, { x = 0.48, y = 0.43 }
    local ranges = ns.Sittings.List(journey)
    ranges[#ranges + 1] = { from = at, to = at + 900, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.sittings = ns.Sittings.Lines(ranges)
    journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 900, seconds = 900,
        mapID = map, x = 0.48, y = 0.43, r = 20, levelFrom = 8, levelTo = 8 }
    return at
end

local function Copy(at)
    mock.now = at + 900 + ns.Sittings.GAP + 121
    Diary.BookText.Settle(mock.now)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at), "the outing opens in the dated diary")
    local page = ns.UI.JourneyPage()
    local action = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    action.action()
    return assert(mock.popups[#mock.popups].EditBox.text)
end

for _, chain in ipairs(chains) do
    T.Section(chain.name)
    local at = Start(chain.map)
    for index, step in ipairs(chain.steps) do HandIn(step, step[3], at + index * 75) end
    local output = Copy(at)
    local previous = 0
    for _, step in ipairs(chain.steps) do
        local first, last = output:find(step[5], 1, true)
        Check(first and first > previous and not output:find(step[5], last + 1, true),
            step[2] .. " appears once in story order: " .. output)
        previous = last
    end
end

T.Section("a hand-in must match the verified evidence")
local milly = chains[1].steps[2]
for _, observed in ipairs({ { "71140", milly[3] }, { "71139", 197 } }) do
    local at = Start(1429)
    build = observed[1]
    HandIn(milly, observed[2], at + 40)
    local output = Copy(at)
    Check(not output:find(milly[5], 1, true) and output:find(milly[2], 1, true),
        "a build or recipient mismatch uses the recorded quest without the tailored passage")
end


T.Section("a joint hand-in keeps the tailored passage and credits the other adventurer")
local at = Start(1429)
build = "71139"
HandIn(milly, milly[3], at + 40)
local record = journey.questEpisodes[#journey.questEpisodes]
local companion = T.F.FRIEND.guid
ns.Characters.Observe(companion, { first = "Bram", surname = "Redfen" })
ns.Diary.Add(companion)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", me = ns.ownGUID, guid = companion,
    questID = record.questID, cycle = record.cycle, title = record.title, t = record.t,
    joint = true, nearby = true, peerAt = record.t, mapID = record.mapID }, ns.Journey.Spot())
local joint = Copy(at)
Check(joint:find(milly[5], 1, true) and joint:find("Bram Redfen and I handed in", 1, true),
    "the joint entry contains both the quest story and the other adventurer’s hand-in: " .. joint)
