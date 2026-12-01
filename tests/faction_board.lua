-- The journal keeps the cover below the same pages while a character's
-- level and faction choose the artwork on the open book.
local T = ...
local Eq, Check, Section = T.Eq, T.Check, T.Section
local mock = T.mock
local ns = T.Boot()
local player = mock.units.player
local root = "Interface\\AddOns\\" .. ns.addonName .. "\\Art\\Journal\\Boards\\"
local leather = ns.Style.JOURNAL_ART.leather

local function BoardPieces(panel, layer)
    local pieces = {}
    for _, widget in ipairs(mock.frames) do
        local art = widget.recorded
        if widget:GetParent() == panel and art.layer == "BACKGROUND" and art.sublevel == (layer or -7) then
            pieces[#pieces + 1] = widget
        end
    end
    Eq(#pieces, 9, "the board still fills the nine backing regions")
    return pieces
end

local function ExpectBoard(pieces, path, note)
    for _, piece in ipairs(pieces) do Eq(piece:GetTexture(), path, note) end
end

local function Path(faction, decade)
    return root .. faction .. "-" .. decade .. ".blp"
end

Section("faction and achieved decade choose the board under the open pages")
player.faction, player.level = "Alliance", 1
ns.UI.ShowJournal()
local panel = ns.UI.JournalFrame()
local pieces = BoardPieces(panel)
local book, page = panel.book, panel.views.journey
ExpectBoard(pieces, Path("alliance", 0), "level one uses the first Alliance board")
local finish = BoardPieces(panel, -6)
ExpectBoard(finish, Path("alliance", 0), "the early finish follows the same Alliance art")
local startAlpha = finish[1]:GetAlpha()
Check(finish[1]:IsShown() and startAlpha > 0, "the fresh finish is visible")
local texture = pieces[1].recorded.calls.SetTexture
mock.fire("PLAYER_LEVEL_UP", 5)
local middleAlpha = finish[1]:GetAlpha()
Check(middleAlpha > 0 and middleAlpha < startAlpha, "the finish softens as the character levels")
player.level = 9
mock.fire("PLAYER_LEVEL_UP", 9)
Check(finish[1]:GetAlpha() > 0 and finish[1]:GetAlpha() < middleAlpha, "level nine has a trace of the fresh finish")
Eq(pieces[1].recorded.calls.SetTexture, texture, "early levels keep the same base artwork")
local outline = pieces[1]:GetMaskTexture(1)
Check(outline, "the open board uses a transparent outline")
Check(outline:GetTexture():find("board-outline.tga", 1, true), "the mask uses the authored board silhouette")
for _, anchor in ipairs(outline.recorded.points) do
    Eq(anchor.args[1], panel, "the outline is registered to the entire board")
end
for _, piece in ipairs(pieces) do Eq(piece:GetMaskTexture(1), outline, "all slices share the outline") end
for _, piece in ipairs(finish) do
    Eq(piece:GetMaskTexture(1), outline, "the finish follows the original cover silhouette")
    Eq(piece:GetAlpha(), finish[1]:GetAlpha(), "the finish stays even across the slices")
end
player.faction = "Neutral"
mock.fire("UNIT_FACTION", "player")
ExpectBoard(pieces, leather, "the neutral fallback uses its own leather")
Check(not finish[1]:IsShown(), "the neutral fallback does not retain the faction finish")
player.faction = "Horde"
mock.fire("UNIT_FACTION", "player")
ExpectBoard(finish, Path("horde", 0), "the same early finish follows the Horde art")
Check(finish[1]:IsShown(), "the recognized early board restores its finish")
player.faction = "Alliance"
mock.fire("UNIT_FACTION", "player")

Eq(book:GetParent(), panel, "the pages stay above the backing board")
Check(page:IsShown(), "the diary page stays visible")

for _, transition in ipairs({
    { 10, 1 }, { 19, 1 }, { 20, 2 }, { 30, 3 }, { 40, 4 }, { 50, 5 }, { 59, 5 }, { 60, 6 },
}) do
    player.level = transition[1]
    local lastSet = pieces[1].recorded.calls.SetTexture
    mock.fire("PLAYER_LEVEL_UP", player.level)
    ExpectBoard(pieces, Path("alliance", transition[2]), "all slices turn at the level boundary")
    Check(not finish[1]:IsShown(), "the early finish releases the decade artwork at level ten")
    if player.level == 19 or player.level == 59 then
        Eq(pieces[1].recorded.calls.SetTexture, lastSet, "leveling within a decade keeps the same texture")
    end
end

Eq(ns.UI.JournalFrame(), panel, "leveling keeps the open window")
Eq(panel.book, book, "leveling keeps the pages")
Eq(panel.views.journey, page, "leveling keeps the active page")
Check(page:IsShown(), "leveling keeps the reader's position")

Section("a level event leads a stale player reading, including after reopening")
mock.Reset()
ns = T.Boot()
player = mock.units.player
player.faction, player.level = "Horde", 39
ns.UI.ShowJournal()
panel = ns.UI.JournalFrame()
pieces = BoardPieces(panel)
ExpectBoard(pieces, Path("horde", 3), "the same level uses Horde artwork for a Horde character")
mock.fire("PLAYER_LEVEL_UP", 40)
ExpectBoard(pieces, Path("horde", 4), "the level event applies before UnitLevel catches up")
ns.UI.CloseJournal()
ns.UI.ShowJournal()
ExpectBoard(pieces, Path("horde", 4), "redisplaying the diary keeps the achieved decade")
player.level = 40
mock.fire("PLAYER_ENTERING_WORLD")
ExpectBoard(pieces, Path("horde", 4), "the synchronized player reading agrees")

Section("unavailable faction or texture uses the neutral board")
player.faction = "Neutral"
mock.fire("UNIT_FACTION", "player")
ExpectBoard(pieces, leather, "an unrecognized faction uses the neutral board")
player.faction = "Alliance"
local setTexture = pieces[5].SetTexture
pieces[5].SetTexture = function(self, path, ...)
    if path == Path("alliance", 4) then return false end
    return setTexture(self, path, ...)
end
mock.fire("UNIT_FACTION", "player")
ExpectBoard(pieces, leather, "a rejected load restores the neutral artwork to every slice")
pieces[5].SetTexture = setTexture
ns.UI.CloseJournal()
ns.UI.ShowJournal()
ExpectBoard(pieces, Path("alliance", 4), "reopening rereads the faction and can retry the previously rejected art")
