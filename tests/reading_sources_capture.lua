local T = ...
local mock, Eq = T.mock, T.Eq

local title, page, words, nextPage = "A Rain Almanac", 1, nil, true
_G.ItemTextGetItem = function() return title end
_G.ItemTextGetPage = function() return page end
_G.ItemTextGetText = function() return words end
_G.ItemTextHasNextPage = function() return nextPage end
_G.ItemTextGetCreator = function() return "The Gardeners' Circle" end
_G.ItemTextGetMaterial = function() return "Parchment" end

local dialogue, dialogueOptions = "I mended the sluice at dusk.", 0
local visibleDialogue = dialogue
_G.C_GossipInfo = {
    GetText = function() return dialogue end,
    GetOptions = function() dialogueOptions = dialogueOptions + 1; return {} end,
}

local ns = T.Boot()
local book, scroll, displayPage, translation = CreateFrame("Frame"), CreateFrame("Frame"),
    CreateFrame("Frame"), CreateFrame("Frame")
displayPage.GetText = function(self) return self.page end
_G.ItemTextFrame, _G.ItemTextScrollFrame = book, scroll
_G.ItemTextCurrentPage, _G.ItemTextStatusBar = displayPage, translation
_G.GossipFrame = CreateFrame("Frame")
_G.GossipFrame.GreetingPanel = { ScrollBox = { FindElementData = function(_, index)
    if index == 1 then return { text = visibleDialogue } end
end } }

local pages, lines = {}, {}
local removed = {}
ns.ReadingSources = {
    CapturePage = function(session, data)
        pages[#pages + 1] = { session = session, data = data }
        return #pages
    end,
    CaptureDialogue = function(session, data)
        lines[#lines + 1] = { session = session, data = data }
        return #lines
    end,
    Has = function(_, id) return lines[id] ~= nil and not removed[id] end,
}

local function Display(number, text, more)
    page, words, nextPage, displayPage.page = number, text, more, tostring(number)
    translation:Hide()
    book:Show()
    scroll:Show()
    mock.fire("ITEM_TEXT_READY")
    mock.RunTimers()
end

T.Section("only displayed item-text pages")
mock.fire("ITEM_TEXT_READY")
mock.RunTimers()
Eq(#pages, 0, "a ready event without an open session is ignored")
mock.fire("ITEM_TEXT_BEGIN")
translation:Show()
mock.fire("ITEM_TEXT_TRANSLATION", 1.0)
mock.RunTimers()
Eq(#pages, 0, "a translating page is not saved")
Display(1, "The heron returns with the long rain.", true)
Eq(#pages, 1, "first readable page was saved")
Eq(pages[1].data.title, title, "title is captured from the native reader")
Eq(pages[1].data.page, 1, "its page number is captured")
Eq(pages[1].data.text, words, "its wording is preserved")
Eq(pages[1].data.creator, "The Gardeners' Circle", "creator is available")
Eq(pages[1].data.locale, "enUS", "locale is available")
Eq(pages[1].data.terminal, false, "more pages remain")
Display(1, words, true)
Eq(#pages, 1, "repeated READY does not save duplicate copies")
Display(3, "The end.", false)
Eq(#pages, 2, "a skipped page is never fetched by the diary")
Eq(pages[2].data.page, 3, "the current displayed page is saved")
Eq(pages[2].data.terminal, true, "last page is observed")
Eq(pages[1].session, pages[2].session, "both pages belong to one open reading")

T.Section("late callbacks and closing an item-text session")
Display(2, nil, true)
mock.fire("ITEM_TEXT_CLOSED")
mock.fire("ITEM_TEXT_BEGIN")
words = "A distinct copy opened to the same title."
mock.RunTimers()
Eq(#pages, 2, "the pending page from the previous opening is cancelled")
Display(1, words, nil)
Eq(#pages, 3, "the same title can be seen as a distinct copy")
T.Check(pages[3].session ~= pages[1].session, "same title cannot identify the reading")
Eq(pages[3].data.terminal, nil, "unavailable end status stays unknown")
Display(2, mock.secret("Restricted."), true)
mock.RunTimers()
mock.RunTimers()
Eq(#pages, 3, "restricted text is never persisted")
Display(2, nil, true)
words = "Water is high today."
mock.now = mock.now + 1
mock.RunTimers()
Eq(#pages, 4, "a bounded retry collects a page once it becomes readable")
Eq(pages[4].data.at, mock.now, "the evidence is dated from the observed text, even after a retry")
mock.fire("ITEM_TEXT_CLOSED")
book:Hide()
title = nil
mock.fire("ITEM_TEXT_BEGIN")
Display(1, "An unsigned inscription.", false)
Eq(pages[5].data.text, "An unsigned inscription.", "an untitled native page can still be recorded")
Eq(pages[5].data.title, nil, "the native reader need not supply a title")
mock.fire("ITEM_TEXT_CLOSED")
book:Hide()

T.Section("dialogue is saved only by the reader")
local npc = "Creature-0-0-0-0-90127-00000001"
mock.SetUnit("npc", { guid = npc, name = { "Sluice Keeper" }, isPlayer = false })
mock.SetUnit("target", { guid = "Creature-0-0-0-0-90129-00000002", name = { "Wrong Speaker" }, isPlayer = false })
_G.GossipFrame:Show()
mock.fire("GOSSIP_SHOW")
mock.RunTimers()
Eq(#lines, 0, "ordinary gossip and vendor greetings never save themselves")
local button = _G.AdventurersDiarySaveDialogueButton
T.Check(button and button:IsShown(), "the open dialogue has a visible action for mouse readers")
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 1, "the action-bar shortcut saves the current gossip line")
Eq(lines[1].data.speaker, "Sluice Keeper", "speaker comes from the current interaction")
Eq(lines[1].data.encounter, npc, "the interaction identity is verified")
Eq(lines[1].data.text, dialogue, "preserve the exact spoken wording")
Eq(button:GetText(), "Dialogue saved", "the deliberate action gives local feedback")
button:Click("LeftButton")
Eq(#lines, 1, "pressing save twice on the same line does not duplicate it")
dialogue = "The gate is ready now."
mock.fire("GOSSIP_SHOW")
mock.RunTimers()
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 1, "a newer API value cannot be saved before it is on the native panel")
visibleDialogue = dialogue
mock.fire("GOSSIP_OPTIONS_REFRESHED")
mock.RunTimers()
button:Click("LeftButton")
Eq(#lines, 2, "a deliberately saved reply follows the first line")
Eq(lines[2].session, lines[1].session, "a reply from the same open encounter belongs to the exchange")
Eq(dialogueOptions, 0, "the recorder never reads unselected branches")
mock.fire("GOSSIP_CLOSED", false)
T.Check(not button:IsShown(), "the action leaves when native gossip closes")
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 2, "the shortcut cannot save a stale line after close")
mock.now = mock.now + 180
mock.fire("GOSSIP_SHOW")
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 3, "a revisit is saved as another snapshot")
T.Check(lines[3].session ~= lines[2].session, "a revisit's encounter is distinct")
Eq(lines[3].data.at, mock.now, "a revisit has its own date")
mock.fire("GOSSIP_CLOSED", false)
mock.SetUnit("npc", nil)
mock.fire("GOSSIP_SHOW")
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 4, "readable unidentified dialogue can still be saved")
Eq(lines[4].data.speaker, nil, "the target never supplies a fallback speaker")
Eq(lines[4].data.encounter, nil, "an ambiguous encounter is left unnamed")
removed[4] = true
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 5, "a deleted line can be deliberately saved again while still open")
ns.SetSetting("keepRoute", false)
SlashCmdList.ADVENTURERSDIARY("dialogue")
Eq(#lines, 5, "pausing route recording disables the dialogue shortcut")
T.Check(not button:IsShown(), "pausing the route removes the active action")
