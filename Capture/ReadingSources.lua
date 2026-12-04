-- Read-only observations of the native readers. No page turns or gossip
-- choices are made here. The Diary stores a source only after it is visible.
local _, ns = ...
local L = ns.L
local Capture = {}
ns.ReadingSourceCapture = Capture

local book, pendingPage, gossip
local dialogueButton, buttonAnchor
local pageWaits = { 0, 0.06, 0.18 }

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Text(value)
    if type(value) == "string" and value:find("%S") then return value end
end

local function Visible(frame)
    return frame and Read(frame.IsVisible, frame) == true
end

local function Enabled()
    return ns.db and not ns.dbReadOnly and ns.ownGUID and ns.Setting("keepRoute") == true
end

local function PageNumber(value)
    if type(value) == "number" and value > 0 and value % 1 == 0 then return value end
end

local function ClearBook()
    book, pendingPage = nil, nil
end

ns.On("ITEM_TEXT_BEGIN", function()
    ClearBook()
    if not Enabled() then return end
    book = { owner = ns.ownGUID, title = Text(Read(ItemTextGetItem)), locale = Text(Read(GetLocale)),
        where = Read(ns.Where), seen = {} }
end)

-- Translation shows the frame, but its text is not ready yet.
ns.On("ITEM_TEXT_TRANSLATION", function() pendingPage = nil end)
ns.On("ITEM_TEXT_CLOSED", ClearBook)

local function VisiblePage(expected)
    if not Visible(ItemTextFrame) or not Visible(ItemTextScrollFrame) or Visible(ItemTextStatusBar) then return end
    local page = PageNumber(Read(ItemTextGetPage))
    if not page or (expected and page ~= expected) then return end

    -- The page label is set even for a single page, before the stock frame
    -- decides whether to hide the label. An old display cannot prove a turn.
    local label = ItemTextCurrentPage and Read(ItemTextCurrentPage.GetText, ItemTextCurrentPage)
    if (type(label) == "string" and tonumber(label) or label) ~= page then return end
    return page
end

local function CapturePage(session, ready)
    local page = VisiblePage(ready.page)
    if not page then return end
    ready.page = page
    local words, title = Text(Read(ItemTextGetText)), Text(Read(ItemTextGetItem))
    if not words then return end
    if session.title and title and title ~= session.title then return true end
    session.title = title or session.title

    local hasNext = Read(ItemTextHasNextPage)
    local terminal
    if type(hasNext) == "boolean" then terminal = not hasNext end
    local creator, material = Text(Read(ItemTextGetCreator)), Text(Read(ItemTextGetMaterial))
    local previous = session.seen[page]
    if previous and previous.text == words and previous.terminal == terminal
        and previous.creator == creator and previous.material == material then return true end

    local snapshot = { title = session.title, page = page, text = words, terminal = terminal,
        creator = creator, material = material, locale = session.locale, where = session.where, at = ns.Now() }
    if ns.ReadingSources.CapturePage(session, snapshot) then session.seen[page] = snapshot end
    return true
end

ns.On("ITEM_TEXT_READY", function()
    local session = book
    if not session or not Enabled() or session.owner ~= ns.ownGUID then return end

    -- Run after the stock event handler, then give deferred reads a short
    -- window. A newer event, closing the reader, or reopening invalidates
    -- the old callback even if the native frame is already visible again.
    local ready = { page = PageNumber(Read(ItemTextGetPage)) }
    pendingPage = ready
    local function Try(attempt)
        ns.After(pageWaits[attempt], function()
            if book ~= session or pendingPage ~= ready or session.owner ~= ns.ownGUID or not Enabled() then return end
            if CapturePage(session, ready) or attempt == #pageWaits then
                pendingPage = nil
            else
                Try(attempt + 1)
            end
        end)
    end
    Try(1)
end)

local function CurrentSpeaker()
    if Read(UnitExists, "npc") ~= true or Read(UnitIsPlayer, "npc") ~= false then return end
    local guid = Read(UnitGUID, "npc")
    local name = Text(Read(UnitName, "npc"))
    if name == UNKNOWNOBJECT or name == UNKNOWN then name = nil end
    return ns.NpcID(guid) and guid or nil, name
end

local function CurrentDialogue()
    local session = gossip
    if not session or not session.open or not Enabled() or session.owner ~= ns.ownGUID
        or not Visible(GossipFrame) then return end
    local encounter, speaker = CurrentSpeaker()
    if session.encounter ~= encounter then return end
    local words = C_GossipInfo and Text(Read(C_GossipInfo.GetText))
    -- In the stock frame, the first scroll element is the greeting sent
    -- to the renderer. Match it so an API update cannot save a new line
    -- before the gossip frame has switched to it.
    local panel = GossipFrame.GreetingPanel
    local scroll = panel and panel.ScrollBox
    local greeting = scroll and Read(scroll.FindElementData, scroll, 1)
    if words and type(greeting) == "table" and Text(ns.Plain(greeting.text)) == words then
        return session, words, speaker
    end
end

function Capture.CanSaveDialogue()
    return CurrentDialogue() ~= nil
end

local function SavedLine(session, words, speaker)
    return session.lastRef and session.lastText == words and session.lastSpeaker == speaker
        and ns.ReadingSources.Has(session.owner, session.lastRef)
end

local function RefreshButton()
    local session, words, speaker = CurrentDialogue()
    if not session then
        if dialogueButton then dialogueButton:Hide() end
        return
    end
    if not dialogueButton then
        dialogueButton = CreateFrame("Button", "AdventurersDiarySaveDialogueButton", UIParent, "UIPanelButtonTemplate")
        dialogueButton:SetSize(174, 24)
        dialogueButton:SetClampedToScreen(true)
        dialogueButton:SetScript("OnClick", function()
            local _, reason = Capture.SaveCurrentDialogue()
            if reason == "failed" then ns.Print(L["this dialogue could not be saved."]) end
        end)
    end
    if buttonAnchor ~= GossipFrame then
        buttonAnchor = GossipFrame
        dialogueButton:ClearAllPoints()
        dialogueButton:SetPoint("TOPLEFT", GossipFrame, "TOPRIGHT", 6, -6)
        GossipFrame:HookScript("OnHide", function(self)
            if buttonAnchor == self then dialogueButton:Hide() end
        end)
    end
    local saved = SavedLine(session, words, speaker)
    dialogueButton:SetText(saved and L["Dialogue saved"] or L["Save dialogue"])
    dialogueButton:Show()
end

function Capture.SaveCurrentDialogue()
    local session, words, speaker = CurrentDialogue()
    if not session then return nil, "closed" end
    if SavedLine(session, words, speaker) then return session.lastRef end

    local ref = ns.ReadingSources.CaptureDialogue(session, { text = words, speaker = speaker,
        encounter = session.encounter, locale = session.locale, where = Read(ns.Where), at = ns.Now() })
    if not ref then return nil, "failed" end
    session.lastText, session.lastSpeaker, session.lastRef = words, speaker, ref
    RefreshButton()
    return ref
end

local function UpdateDialogue()
    local session = gossip
    ns.After(0, function() if gossip == session then RefreshButton() end end)
end

ns.On("GOSSIP_SHOW", function()
    if not Enabled() then return end
    local encounter = CurrentSpeaker()
    if not gossip or gossip.owner ~= ns.ownGUID or gossip.encounter ~= encounter
        or (not gossip.open and not (gossip.continuing and encounter)) then
        gossip = { owner = ns.ownGUID, encounter = encounter, locale = Text(Read(GetLocale)) }
    end
    gossip.open, gossip.continuing = true, nil
    UpdateDialogue()
end)

ns.On("GOSSIP_OPTIONS_REFRESHED", UpdateDialogue)
ns.On("GOSSIP_CLOSED", function(_, continuing)
    if dialogueButton then dialogueButton:Hide() end
    if gossip and ns.Plain(continuing) == true then
        gossip.open, gossip.continuing = false, true
    else
        gossip = nil
    end
end)

local function ClearGossip()
    gossip = nil
    if dialogueButton then dialogueButton:Hide() end
end

for _, event in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING", "MERCHANT_SHOW" }) do
    ns.On(event, ClearGossip)
end

local function Clear()
    ClearBook()
    ClearGossip()
end

ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Clear() end
end)
ns.On("SD_READING_SOURCES_CHANGED", function()
    if gossip and dialogueButton then RefreshButton() end
end)
ns.RegisterStore("native reading sessions", function(guid)
    if not guid or guid == ns.ownGUID then Clear() end
end)

ns.Slash.Register("dialogue", function()
    if ns.DiaryUnavailable() then return end
    local ref, error = Capture.SaveCurrentDialogue()
    if ref then
        ns.Print(L["dialogue saved."])
    elseif ns.db and ns.Setting("keepRoute") ~= true then
        ns.Print(L["turn on “Keep my own route” to save dialogue."])
    elseif error == "failed" then
        ns.Print(L["this dialogue could not be saved."])
    else
        ns.Print(L["open a conversation before saving dialogue."])
    end
end, L["save the dialogue open in the game"])
