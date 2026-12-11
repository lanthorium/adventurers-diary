-- "Link others" for a note (DIA-11): a small card laid over the note's sheet
-- (UI/Paper/NoteSheet.lua), on the same parchment.
--
-- It lists everyone in the diary but the person the note is on, the likely
-- ones first:
--
--   WITH THEM THEN    in a together session with them at the note's time:
--                     the group the note is likely about (Notes.Companions)
--   WITH THEM BEFORE  in any other session with them, the latest first
--                     (Notes.Together)
--   EVERYONE ELSE     the rest of the diary, by name
--
-- The search at the top, the People list's own (Style.PageSearch), narrows
-- all three to what matches, through the same haystack (People.Stats):
-- names, old names, tags, relationship, note. It does not take the cursor
-- on opening, so its hint shows and the likely people are what you see
-- first. A click on a row links or unlinks them at once; nothing waits on
-- Done, so a click beside the card puts it away too.

local addonName, ns = ...

local Style = ns.Style
local FONT = Style.FONT
local L, Fmt = ns.L, ns.Fmt

local SHEET = { w = 352, h = 356, margin = 22, header = 52, search = 65,
    list = 105, rule = 51, footer = 27 }
local ROW_H, HEADER_H, PORTRAIT = 32, 24, 26

-- The sections, in order, from what the note is on.
local function Sections(ctx)
    local seen = {}
    if ctx.guid then seen[ctx.guid] = true end
    local function Fresh(list)
        local out = {}
        for _, guid in ipairs(list) do
            if not seen[guid] then
                seen[guid] = true
                out[#out + 1] = guid
            end
        end
        return out
    end

    local sections = {
        { title = L["WITH THEM THEN"], list = Fresh(ns.Notes.Companions(ctx.guid, ctx.time)) },
        { title = L["WITH THEM BEFORE"], list = Fresh(ns.Notes.Together(ctx.guid)) },
    }
    local rest = {}
    for guid in ns.Diary.Each() do rest[#rest + 1] = guid end
    local function Name(guid) return (ns.Characters.FullName(guid) or guid):lower() end
    table.sort(rest, function(a, b) return Name(a) < Name(b) end)
    sections[3] = { title = L["EVERYONE ELSE"], list = Fresh(rest) }
    return sections
end

local function Matches(guid, search)
    if search == "" then return true end
    local s = ns.People.Stats(guid)
    local haystack = s and s.haystack or (ns.Characters.FullName(guid) or ""):lower()
    return haystack:find(search, 1, true) ~= nil
end

ns.UI.LinkSheet = {}

-- `parent` is the note's full overlay. :Open(ctx) lays the card over the note,
-- where ctx = { guid, time, linked(guid), toggle(guid) }: whom the note is
-- on and when it is about, and how to ask and change who is linked.
-- `onClose` runs when it is put away.
function ns.UI.LinkSheet.New(parent)
    local W, H, M = SHEET.w, SHEET.h, SHEET.margin
    local view, K = ns.UI.LooseSheet(parent, W, H, {
        formHeader = SHEET.header, level = 20, scrim = parent.sheet,
    })
    local S = view.sheet
    K.Lay()

    function view:Close()
        self.search:ClearFocus()
        self:Hide()
        if self.onClose then self.onClose() end
    end
    view.onPutAway = function() view:Close() end

    view.title = Style.Text(S, FONT.page)
    view.title:SetPoint("TOPLEFT", M, -16)
    view.title:SetPoint("TOPRIGHT", -M, -16)
    view.title:SetWordWrap(false)
    view.title:SetText(L["Link others"])

    local Fill

    view.search = Style.PageSearch(S, M, -SHEET.search, W - 2 * M, L["Search names, tags, notes"],
        function() Fill() end, Style.STATIONERY.field)

    ----------------------------------------------------------------------
    -- The list: section headings and people, a tick box on each person

    local function BuildRow(list)
        local row = CreateFrame("Button", nil, list)

        row.selected = row:CreateTexture(nil, "BACKGROUND")
        row.selected:SetAllPoints()
        row.selected:SetColorTexture(unpack(Style.SELECTED))

        row.hover = row:CreateTexture(nil, "HIGHLIGHT")
        row.hover:SetAllPoints()
        local accent = Style.STATIONERY.accent
        row.hover:SetColorTexture(accent[1], accent[2], accent[3], 0.12)

        row.heading = Style.Text(row, FONT.small)
        row.heading:SetPoint("BOTTOMLEFT", 4, 4)
        row.heading:SetPoint("BOTTOMRIGHT", -4, 4)
        row.heading:SetWordWrap(false)

        row.portrait = Style.Portrait(row, PORTRAIT)
        row.portrait:SetPoint("LEFT", 4, 0)
        row.name = Style.Text(row, FONT.body)
        row.name:SetPoint("LEFT", row.portrait, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row, "RIGHT", -32, 0)
        row.name:SetWordWrap(false)
        row.tick = Style.Tick(row)
        row.tick:SetPoint("RIGHT", -8, 0)

        row:SetScript("OnClick", function(self)
            if not self.guid then return end
            view.ctx.toggle(self.guid)
            Fill(true)
        end)
        Style.Tooltip(row, function(self)
            if not self.guid then return nil end
            local who = ns.UI.Format.WhoLine(ns.Characters.Get(self.guid))
            return { { ns.Characters.FullName(self.guid) or self.guid, 1, 1, 1 }, { who, 0.8, 0.8, 0.8 } }
        end, "ANCHOR_RIGHT", function(self, hot) if self.guid then self.tick:SetHot(hot) end end)
        return row
    end

    local function UpdateRow(row, item)
        local person = item.guid ~= nil
        local linked = person and view.ctx.linked(item.guid)
        row.guid = item.guid
        row.heading:SetShown(not person)
        row.portrait:SetShown(person)
        row.name:SetShown(person)
        row.tick:SetShown(person)
        row.hover:SetShown(person)
        row.selected:SetShown(linked and true or false)
        row:EnableMouse(person)
        if person then
            row.portrait:SetCharacter(ns.Characters.Get(item.guid))
            row.name:SetText(ns.Characters.FullName(item.guid) or item.guid)
            row.tick:SetChecked(linked)
            row.tick:SetHot(false)
        else
            row.heading:SetText(item.heading)
        end
    end

    -- As many rows as fit in full: the list never runs past its rule.
    -- Headings are shorter than rows, so a list with them simply ends a
    -- little higher.
    local listH = H - SHEET.rule - 8 - SHEET.list
    view.list = ns.UI.Journal.List(S, ROW_H, math.floor(listH / ROW_H), BuildRow, UpdateRow,
        W - 2 * M, "TOPLEFT", M, -SHEET.list)

    view.empty = Style.Text(S, FONT.faded)
    view.empty:SetText(L["Nobody in the diary matches."])
    view.empty:SetPoint("TOPLEFT", M, -SHEET.list - 20)
    view.empty:SetPoint("TOPRIGHT", -M, -SHEET.list - 20)
    view.empty:SetJustifyH("CENTER")

    local rule = S:CreateTexture(nil, "BACKGROUND")
    rule:SetPoint("BOTTOMLEFT", M, SHEET.rule)
    rule:SetPoint("BOTTOMRIGHT", -M, SHEET.rule)
    rule:SetHeight(1)
    rule:SetColorTexture(unpack(Style.STATIONERY.dividing))

    view.count = Style.Text(S, FONT.small)
    view.count:SetPoint("LEFT", S, "BOTTOMLEFT", M, SHEET.footer)
    view.done = Style.Link(S, FONT.strong, function() view:Close() end)
    Style.JournalAction(view.done, true)
    view.done:SetText(L["Done"])
    view.done:SetPoint("RIGHT", S, "BOTTOMRIGHT", -M, SHEET.footer)
    view.done:Show()

    -- The list for the search as it stands. `keep` holds the scroll, for a
    -- tick changing under the mouse.
    function Fill(keep)
        local ctx = view.ctx
        if not ctx then return end
        local search = (view.search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        local data, linked = {}, 0
        for _, section in ipairs(Sections(ctx)) do
            local first = true
            for _, guid in ipairs(section.list) do
                if Matches(guid, search) then
                    if first then
                        data[#data + 1] = { heading = section.title, height = HEADER_H }
                        first = false
                    end
                    data[#data + 1] = { guid = guid }
                end
                if ctx.linked(guid) then linked = linked + 1 end
            end
        end
        view.list:SetData(data, keep)
        view.empty:SetShown(#data == 0)
        view.count:SetText(linked > 0 and Fmt(L["%d linked"], linked) or "")
        -- The pad's rows were handed round (UI/Journal/NotePad.lua); with
        -- the pad down this does nothing.
        ns.UI.Pad.Refresh()
    end

    function view:Open(ctx)
        self.ctx = ctx
        self.search:SetText("")
        self.search:UpdateHint()
        self:Show()
        Fill()
    end

    view:Hide()
    return view
end
