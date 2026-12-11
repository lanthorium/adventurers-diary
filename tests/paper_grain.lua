-- "Paper Texture Intensity" (Settings > Interface): the setting's default,
-- the slider on the page (UI/Style/Widgets.lua, Style.Slider), and the
-- grain following it: from the saved value at load and on every paper that
-- carries the grain art.

local T = ...
local mock = T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()

local Style = ns.Style

-- The alpha last given to `texture`, which the mock only records.
local function Alpha(texture) return texture.recorded.calls.SetAlpha[1] end

local function Near(a, b, what)
    Check(math.abs(a - b) < 0.0001, ("%s: expected %s, got %s"):format(what, tostring(b), tostring(a)))
end

-- What the addon printed while fn ran.
local function Said(fn)
    local lines, was = {}, DEFAULT_CHAT_FRAME.AddMessage
    DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) lines[#lines + 1] = tostring(msg) end
    fn()
    DEFAULT_CHAT_FRAME.AddMessage = was
    return lines
end

--------------------------------------------------------------------------
Section("the setting")

Eq(ns.SettingDefault("paperGrain"), 100, "the default is not the designed strength")
Eq(ns.db.settings.paperGrain, 100, "a new character has no grain setting")
Eq(_G.AdventurersDiaryCharDB.settings.paperGrain, 100, "the setting is not the character's")
Check(not ns.IsAccountSetting("paperGrain"), "the setting is the account's")
Eq(Style.GrainStrength(), 1, "the default does not leave the grain as designed")

--------------------------------------------------------------------------
Section("on a scale")

Eq(Style.OnScale(100, 0, 200, 25), 100, "a step moved")
Eq(Style.OnScale(37, 0, 200, 25), 25, "37 is not nearest 25")
Eq(Style.OnScale(38, 0, 200, 25), 50, "38 is not nearest 50")
Eq(Style.OnScale(999, 0, 200, 25), 200, "not clamped from above")
Eq(Style.OnScale(-5, 0, 200, 25), 0, "not clamped from below")
Eq(Style.OnScale("oops", 0, 200, 25), 0, "not a number, not the scale's bottom")

--------------------------------------------------------------------------
Section("the slider on the page")

ns.UI.ShowJournal()
ns.UI.SetJournalView("settings")
local P = ns.UI.SettingsPage()
P.nav.interface:Click()
local row, slider = P.paperGrain, P.paperGrain.slider

Eq(row.label:GetText(), "Paper Texture Intensity", "the label")
Eq(row.hint, nil, "the slider has small print")
local function Y(widget) return widget.recorded.points[1].args[4] end
Check(Y(row) > Y(P.bookStack), "the slider is not above the first switch of Look and Feel")
Check(Y(row) < Y(P.minimapButton), "the slider is not under the Minimap section")

local lo, hi = slider:GetMinMaxValues()
Eq(lo .. "-" .. hi, "0-200", "the range")
Eq(slider.recorded.calls.SetValueStep[1], 25, "the step")
Eq(slider.recorded.calls.SetObeyStepOnDrag[1], true, "a drag does not obey the step")
Eq(slider:GetValue(), 100, "the slider does not show the saved value")
Eq(slider.reading:GetText(), "100%", "the reading")

-- A drag: the grain moves once per step, silently.
local fired = 0
ns.On("SD_PAPER_CHANGED", function() fired = fired + 1 end)
local said = Said(function()
    slider:SetValue(125)
    Eq(ns.db.settings.paperGrain, 125, "the step was not saved")
    Eq(Style.GrainStrength(), 1.25, "the grain did not follow")
    Eq(slider.reading:GetText(), "125%", "the reading did not follow")
    Eq(fired, 1, "one step did not repaint once")

    -- Between the steps it lands on the nearest, and on the same step
    -- nothing is written or repainted.
    slider:SetValue(130)
    Eq(slider:GetValue(), 125, "not snapped back to its step")
    Eq(fired, 1, "the same step repainted")

    slider:SetValue(140)
    Eq(slider:GetValue(), 150, "not snapped up to its step")
    Eq(ns.db.settings.paperGrain, 150, "the snapped value was not saved")
    Eq(fired, 2, "the next step did not repaint")

    slider:SetValue(999)
    Eq(ns.db.settings.paperGrain, 200, "not clamped to the top")
    slider:SetValue(0)
    Eq(ns.db.settings.paperGrain, 0, "not down to none")
    Eq(Style.GrainStrength(), 0, "none is not flat")
    Check(not ns.UI.JournalFrame().book.paperLeft:IsShown(), "the painted parchment hides at zero grain")
end)
Eq(#said, 0, "dragging the slider wrote in the chat: " .. tostring(said[1]))

-- A stored value off the scale shows on it, and showing it writes nothing.
ns.db.settings.paperGrain = 37
slider:Refresh()
Eq(slider:GetValue(), 25, "37 does not show as 25")
Eq(slider.reading:GetText(), "25%", "the reading of 37")
Eq(ns.db.settings.paperGrain, 37, "showing a value rewrote it")
ns.db.settings.paperGrain = 9999
slider:Refresh()
Eq(slider:GetValue(), 200, "9999 does not show as the top")
Eq(ns.db.settings.paperGrain, 9999, "showing a value rewrote it")

-- Unavailable, it fades, as the kit's other rows do.
row:SetAvailable(false)
Eq(slider.recorded.calls.SetAlpha[1], 0.45, "unavailable, it did not fade")
row:SetAvailable(true)
Eq(slider.recorded.calls.SetAlpha[1], 1, "available, it did not come back")

ns.db.settings.paperGrain = 100
slider:Refresh()
Style.SetGrain(100)
ns.UI.CloseJournal()

--------------------------------------------------------------------------
Section("/sd art grain still says so")

local out = Said(function() SlashCmdList.ADVENTURERSDIARY("art grain 150") end)
Eq(out[1] and out[1]:match("paper grain at 150%%") ~= nil, true, "the dev command did not report")
Eq(Style.GrainStrength(), 1.5, "the dev command did not set the grain")
Eq(ns.db.settings.paperGrain, 100, "the dev trial was saved")
Style.SetGrain(100)

--------------------------------------------------------------------------
Section("every paper follows it")

-- `shown()` returns the alpha on the paper: `designed` at 100, scaling with
-- the grain.
local function Follows(what, designed, shown)
    for _, percent in ipairs({ 100, 50, 200, 0 }) do
        Style.SetGrain(percent)
        Near(shown(), designed * percent / 100, what .. " at " .. percent)
    end
    Style.SetGrain(100)
end

-- A strip, at its next laying.
local host = CreateFrame("Frame")
local strip = ns.UI.PaperStrip(host)
strip:SetNote({ name = "Bram Redfen", what = "15 min together", seed = "Bram:1" })
Follows("a strip's grain", ns.UI.PAPER_STRIP.STRIP.grain, function()
    strip:Layout(20, 300, 160, 40)
    return Alpha(strip.grain)
end)

-- A loose sheet, each facet's, at its next laying.
local sheet, K = ns.UI.LooseSheet(UIParent, 600, 400)
local facets, make = {}, sheet.sheet.CreateTexture
sheet.sheet.CreateTexture = function(self, name, layer, ...)
    local texture = make(self, name, layer, ...)
    if layer == "BORDER" then facets[#facets + 1] = texture end
    return texture
end
K.Fall("grain", 0)
K.Lay()
Check(#facets > 0, "setup: the sheet has no grain")
Eq(facets[1]:GetTexture(), Style.JOURNAL_ART.portraitParchment, "loose sheets use the illustrated stationery")
Follows("a loose sheet's grain", Alpha(facets[1]), function()
    K.Lay()
    return Alpha(facets[1])
end)


--------------------------------------------------------------------------
Section("the saved grain at load")

mock.Reset()
local ns2 = T.Load()
mock.SetUnit("player", T.F.SELF)
_G.AdventurersDiaryCharDB = { schema = 2, settings = { paperGrain = 50 } }
local silent = Said(function() mock.fire("ADDON_LOADED", ns2.addonName) end)
Eq(#silent, 0, "loading the grain wrote in the chat")
Eq(ns2.Style.GrainStrength(), 0.5, "the saved grain was not applied at load")
ns2.db.settings.introSeen = true
mock.fire("PLAYER_LOGIN")
ns2.UI.ShowJournal()
local book = ns2.UI.JournalFrame().book
Near(Alpha(book.grain[#book.grain].texture), book.grain[#book.grain].alpha * 0.5,
    "the book was not built at the saved grain")
Eq(ns2.db.settings.paperGrain, 50, "the load rewrote the setting")

Section("the painted and plain leaves share the paper outline")
for i, mask in ipairs(book.paperMasks) do
    local side = i == 1 and "Left" or "Right"
    local paint = book["paper" .. side]
    local texture = ns2.Style.JOURNAL_ART.parchment
    local stock = book.paperStock[i]
    Eq(mask.recorded.calls.SetTexture[1], texture, "the cutout uses the original parchment asset")
    Eq(paint.recorded.calls.SetTexture[1], texture, "the painted leaf uses the original asset path")
    local u = (i - 1) / 2
    for _, region in ipairs({ mask, paint }) do
        local coords = region.recorded.calls.SetTexCoord
        Check(coords[1] == u and coords[2] == u + 0.5 and coords[3] == 0 and coords[4] == 1,
            "the frame samples its half of the original spread")
    end
    Check(stock:IsShown() and stock:GetMaskTexture(1) == mask,
        "at reduced intensity the backing follows the painted paper outline")
    Near(Alpha(paint), 0.5, "the paint blends with the solid backing")
    Check(#book.leafGrain[i] > 0, "the alternate grain textures are available")
    for _, grain in ipairs(book.leafGrain[i]) do
        Check(not grain:IsShown(), "painted paper uses the grain in its illustration")
    end
end
local edge = book.paperMasks[1]
local paper = book.paperLeft
ns2.Style.SetGrain(100)
Check(paper:IsShown() and not book.paperStock[1]:IsShown() and not book.paperStock[2]:IsShown(),
    "normal grain draws the painted leaves without the solid backing")
Near(Alpha(paper), 1, "the normal painted leaf is opaque")
local ok = paper.SetTexture
paper.SetTexture = function() return false end
book:ApplyPaper()
Check(not paper:IsShown() and book.paperStock[1]:IsShown(),
    "a failed paint load keeps the journal readable on solid parchment")
paper.SetTexture = ok
book:ApplyPaper()
Check(paper:IsShown() and not book.paperStock[1]:IsShown(), "a valid paint load restores the leaf")
Said(ns2.Style.NextPaper)
Check(paper:IsShown(), "a trial paper texture is visible")
Eq(paper:GetTexture(), ns2.Style.JOURNAL_ART.paperFibre, "the alternate spread uses painted fibres")
Eq(paper.recorded.calls.AddMaskTexture[1], edge, "the trial paper doesn't follow the leaf")
for _, grain in ipairs(book.leafGrain[1]) do
    Check(grain:IsShown(), "alternate paper restores the stationery grain")
end
Said(ns2.Style.NextPaper)
Check(not paper:IsShown() and book.paperStock[1]:IsShown(), "flat paper hides the trial texture")
Eq(book.paperStock[1]:GetMaskTexture(1), edge, "flat paper retains the shape of the leaf")
Eq(paper.recorded.calls.RemoveMaskTexture[1], edge, "the hidden trial still holds the cutout")
Said(ns2.Style.NextPaper)
Eq(paper:GetTexture(), ns2.Style.JOURNAL_ART.parchment, "cycling returns to the illustrated spread")

ns2.UI.CloseJournal()

-- Saved off the scale, by an older hand or a text editor: on it, and safe.
for saved, strength in pairs({ [9999] = 2, [37] = 0.25, oops = 0 }) do
    mock.Reset()
    local again = T.Load()
    mock.SetUnit("player", T.F.SELF)
    _G.AdventurersDiaryCharDB = { schema = 2, settings = { paperGrain = saved } }
    mock.fire("ADDON_LOADED", again.addonName)
    Eq(again.Style.GrainStrength(), strength, "saved as " .. tostring(saved))
end

-- Saved data from before the setting: as designed.
mock.Reset()
local ns3 = T.Load()
mock.SetUnit("player", T.F.SELF)
_G.AdventurersDiaryCharDB = { schema = 2, settings = { tooltips = false } }
mock.fire("ADDON_LOADED", ns3.addonName)
Eq(ns3.Style.GrainStrength(), 1, "an old character's grain is not as designed")
Eq(_G.AdventurersDiaryCharDB.settings.paperGrain, 100, "an old character got no default")
Eq(_G.AdventurersDiaryCharDB.settings.tooltips, false, "an old setting was overwritten")

--------------------------------------------------------------------------
Section("weather gathers continuously across the open journal")

mock.Reset()
local weather = { type = 1, intensity = 1 }
local sheltered = false
Enum.WeatherType = { Clear = 0, Rain = 1, Snow = 2, Sandstorm = 3, Miscellaneous = 4 }
C_Weather = { GetCurrentWeather = function() return weather end }
IsIndoors = function() return sheltered end
local atlas = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD")
mock.units.player.faction, mock.units.player.level = "Horde", 29
atlas.UI.ShowJournal()
local journal = atlas.UI.JournalFrame()
local function Regions(file)
    local found = {}
    for _, region in ipairs(mock.frames) do
        local call = region.recorded.calls.SetTexture
        if call and type(call[1]) == "string" and call[1]:sub(-#file) == file
            and (not file:find("weather-", 1, true) or region.recorded.sublevel == -4 or region.recorded.sublevel == -2) then
            found[#found + 1] = region
        end
    end
    return found
end
local function Tick(seconds)
    mock.monotonic = GetTime() + seconds
    local driver = journal.book.atmosphere
    if driver and driver:GetScript("OnUpdate") then
        driver:GetScript("OnUpdate")(driver, seconds)
    end
end
local function Opacity(texture)
    return texture and texture:IsShown() and Alpha(texture) or 0
end
local rain = Regions("weather-finish-rain.tga")
Eq(#rain, 6, "rain reaches both leaves of the same open spread")
Eq(#Regions("horde-2.blp"), 9, "the weather test starts on the Horde level-20 board")
Eq(#Regions("weather-cover-finish-rain.tga"), 0, "rain stays on the exposed paper")
local paperMask = rain[1]:GetMaskTexture(1)
Check(paperMask, "rain has a dynamic paper exposure mask")
Eq(rain[2]:GetMaskTexture(1), paperMask, "both leaves share the same exposure mask")
Eq(paperMask.recorded.points[1].args[1], journal, "the mask is registered to the entire diary")
Eq(paperMask.recorded.points[2].args[1], journal, "the mask uses the entire diary height and width")
local function Front(file, stage)
    stage = stage or 1
    local backing = Regions("weather-cover-finish-" .. file .. ".tga")[stage]
    local leaf = Regions("weather-finish-" .. file .. ".tga")[stage * 2 - 1]
    local page = leaf:GetMaskTexture(1)
    local maskName = "weather-reveal-stages-" .. file .. ".tga"
    Check(page.recorded.calls.SetTexture[1]:find(maskName, 1, true), file .. " uses its own authored reveal mask")
    local pageCoords = page.recorded.calls.SetTexCoord
    if backing then
        local board = backing:GetMaskTexture(1)
        Check(board.recorded.calls.SetTexture[1]:find(maskName, 1, true), file .. " uses its own authored backing mask")
        local coverCoords = board.recorded.calls.SetTexCoord
        for i = 1, 4 do Near(coverCoords[i], pageCoords[i], "exposure stays aligned between backing and pages") end
    end
    return pageCoords
end
local initiallyDry = Front("rain")
local base = journal.book.paperLeft.recorded.calls.SetTexture[1]
Tick(0.25)
local firstWet = Opacity(rain[1])
Check(firstWet > 0 and firstWet < 0.25, "the paper starts getting wet without jumping to full coverage")
Tick(2)
Check(Opacity(rain[1]) > firstWet, "rain keeps gathering on the paper")
Near(Opacity(rain[1]), Opacity(rain[2]), "rain gathers across the spread")
local wetFront = Front("rain")
for i = 1, 4 do Near(wetFront[i], initiallyDry[i], "diffuse dampness remains registered while the individual drops fade in") end
local wet = Opacity(rain[1])
mock.fire("PLAYER_LEVEL_UP", 30)
Eq(#Regions("horde-3.blp"), 9, "the backing actually swaps during the active rain")
Near(Front("rain")[3], wetFront[3], "crossing a level decade preserves the active weather mask")
Near(Opacity(rain[1]), wet, "swapping the backing preserves the wetness of the paper")
Eq(journal.book.paperLeft.recorded.calls.SetTexture[1], base, "weather preserves the sewn parchment atlas")

sheltered = true
mock.fire("ZONE_CHANGED_INDOORS")
Near(Opacity(rain[1]), wet, "taking shelter does not instantly dry the paper")
Tick(4)
Check(Opacity(rain[1]) > 0 and Opacity(rain[1]) < wet, "the paper dries gradually under shelter")

local ice = Regions("weather-finish-frost.tga")
local snow = Regions("weather-finish-snow.tga")
weather, sheltered = { type = 0, intensity = 0 }, false
mock.mapID, mock.mapNames[1426] = 1426, "Dun Morogh"
mock.fire("ZONE_CHANGED_NEW_AREA")
Tick(3)
local frost = Opacity(ice[1])
Check(frost > 0, "a known cold zone adds frost under clear skies")
local edgeFrost, innerFrost = Front("frost"), Front("frost", 2)
Check(edgeFrost[2] < innerFrost[1], "edge and inland frost have separate fixed masks")
Eq(Opacity(ice[3]), 0, "the inward stage waits for the book to chill")
weather = { type = 2, intensity = 1 }
mock.fire("WEATHER_CHANGED")
Near(Opacity(ice[1]), frost, "a snowfall starts from the visible frost level")
Eq(Opacity(snow[1]), 0, "fresh powder has yet to settle")
Tick(6)
Check(Opacity(snow[1]) > 0 and Opacity(ice[1]) + Opacity(ice[3]) + Opacity(ice[5]) > frost, "active snow adds powder over gathering frost")
Check(Front("snow", 2)[1] > Front("snow")[1], "snow reveals two areas of the same material")
atlas.Style.SetGrain(0)
Eq(Opacity(snow[1]), 0, "zero paper texture hides weather and climate")
Eq(Opacity(Regions("weather-cover-finish-snow.tga")[1]), 0, "zero paper texture also clears the cover")
atlas.Style.SetGrain(100)
Check(Opacity(snow[1]) > 0, "restoring paper texture restores the current frost")
atlas.UI.CloseJournal()
Check(not journal.book.atmosphere or not journal.book.atmosphere:GetScript("OnUpdate"), "the closed journal stops exposure work")

mock.fire("PLAYER_LEAVING_WORLD")
mock.monotonic = GetTime() + 150
mock.mapID, mock.mapNames[1446] = 1446, "Tanaris"
weather = { type = 3, intensity = 1 }
mock.fire("PLAYER_ENTERING_WORLD")
atlas.UI.ShowJournal()
local sand = Regions("weather-finish-sandstorm.tga")
Tick(3)
Check(Opacity(ice[1]) < frost and Opacity(sand[1]) > 0,
    "reopening samples the new zone and weather while the old frost wears away")
local retainedSand = Opacity(sand[1])
weather = { type = 4, intensity = 1 }
mock.mapID, mock.mapNames[1429] = 1429, "Elwynn Forest"
mock.fire("ZONE_CHANGED_NEW_AREA")
Tick(2)
Check(Opacity(Regions("weather-finish-miscellaneous.tga")[1]) > 0, "miscellaneous weather gets a restrained treatment")
Check(Opacity(sand[1]) < retainedSand, "the old dust clears while haze builds")
journal:GetScript("OnHide")(journal)
Check(not journal.book.atmosphere:GetScript("OnUpdate"), "hiding the UI stows the exposed book")
journal:GetScript("OnShow")(journal)
Check(journal.book.atmosphere:GetScript("OnUpdate") ~= nil, "showing the UI resumes weather on the open book")
atlas.UI.CloseJournal()
Enum.WeatherType = nil
mock.Reset()
