-- Settings: Feedback, About's first subpage, the one turning to About opens
-- (UI/Settings/Page.lua lists the sections; About is
-- UI/Settings/Sections/About.lua; the controls are UI/Settings/Kit.lua's):
-- where to report a bug or suggest an idea, and what a bug
-- report wants. The client cannot open
-- a web address, so it is written on a slip to copy (Style.CopyField).

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local FONT = Style.FONT
local SettingsUI = ns.UI.Settings

local ISSUES_URL = "https://github.com/lanthorium/adventurers-diary/issues"

-- The version the bug form asks for, and the extra chat messages that help.
local function VersionText()
    return Fmt(L["You are on version |cff%1$s%2$s|r."], Style.HEX.strong, ns.version)
end
local DEBUG_TEXT = L["If something breaks, try to write down what happened as precisely as possible!"]

-- A line of the page, wrapped to the column.
local function Line(pane, c, text, font, gap)
    local line = Style.Text(pane, font or FONT.body)
    line:SetWidth(c.width)
    line:SetWordWrap(true)
    line:SetText(text)
    return c:Place(line, line:GetStringHeight(), 0, gap or 6)
end

local function BuildFeedback(pane, c)
    local page = SettingsUI.page

    c:Heading(L["Bugs and ideas"])
    Line(pane, c, L["Report a bug or suggest an idea on GitHub."], FONT.body, 8)
    local field = Style.CopyField(pane, c.width, ISSUES_URL)
    page.feedbackLinks = { issues = field }
    c:Place(field, field.height, 0, 8)
    page.feedbackCopyHint = c:Hint(L["Copy and Paste this link"])

    c:Heading(L["Reporting a bug"])
    page.feedbackVersion = Line(pane, c, VersionText(), FONT.body, 8)
    page.feedbackDebug = Line(pane, c, DEBUG_TEXT, FONT.body, 8)
end

SettingsUI.RegisterSection("feedback", { order = 56, label = L["Feedback"], parent = "about",
    build = BuildFeedback })
