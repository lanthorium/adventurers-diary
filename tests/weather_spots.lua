-- Settled weather reveals the fixed material artwork through local masks.
local T = ...
local mock = T.mock
local Check, Eq, Section = T.Check, T.Eq, T.Section
local types = { Clear = 0, Rain = 1, Snow = 2, Sandstorm = 3, Miscellaneous = 4 }
local weather, sheltered = types.Rain, false
Enum.WeatherType = types
C_Weather = { GetCurrentWeather = function() return { type = weather, intensity = 1 } end }
IsIndoors = function() return sheltered end

local ns = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD")
ns.UI.ShowJournal()
local panel = ns.UI.JournalFrame()
local driver = panel.book.atmosphere

local function Tick(seconds)
    mock.monotonic = GetTime() + seconds
    driver:GetScript("OnUpdate")(driver, seconds)
end
local function Run(seconds)
    for _ = 1, seconds * 10 do Tick(.1) end
end
local function Patches(kind, visible)
    local found = {}
    for _, region in ipairs(mock.frames) do
        if region.frameType == "Texture" and (not visible or region:IsVisible()) then
            local mask = region:GetMaskTexture(1)
            local calls = mask and mask.recorded.calls.SetTexture
            local file = calls and calls[1]
            if type(file) == "string" and (file:find("weather-spot-" .. kind .. ".tga", 1, true)
                or kind == "wet" and file:find("weather-spot-wet-paths.tga", 1, true)) then
                found[#found + 1] = { region = region, mask = mask }
            end
        end
    end
    return found
end

local function RainTraces()
    local found = {}
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        if type(path) == "string" and path:find("weather-rain-traces.tga", 1, true) and region:IsVisible() then
            found[#found + 1] = region
        end
    end
    return found
end

Section("a raindrop fades in place over the exposed paper")
Tick(.25)
local patches = Patches("wet", true)
Check(#patches > 0, "live rain reveals the wet artwork through rounded masks")
local first = patches[1]
local trace = RainTraces()[1]
Check(trace, "a fresh hit also shows surface water")
Eq(trace:GetParent(), panel.book, "the surface water stays below writing and controls")
local traceOutline = trace:GetMaskTexture(1)
Check(traceOutline and traceOutline:GetTexture():find("weather%-rain%-leaf%-%a+%.tga"),
    "the drop has a standalone outline for its leaf")
Eq(first.mask.recorded.calls.SetTexCoord[3], trace.recorded.calls.SetTexCoord[3],
    "the moving water and its absorption mask follow the same path")
local anchor = first.mask.recorded.points[1].args
local width, height = first.mask:GetWidth(), first.mask:GetHeight()
local crop = first.region.recorded.calls.SetTexCoord
local damp = first.region:GetAlpha()
Tick(.15)
Eq(first.mask.recorded.points[1].args[3], anchor[3], "the drop stays at the same x")
Eq(first.mask.recorded.points[1].args[4], anchor[4], "the drop stays at the same y")
Eq(first.mask:GetWidth(), width, "the drop's width stays fixed as the paper gets wet")
Eq(first.mask:GetHeight(), height, "the drop's height stays fixed as the paper gets wet")
Eq(first.region.recorded.calls.SetTexCoord, crop, "fading samples the same area of the coating")
Check(first.region:GetAlpha() > damp and damp > 0, "dampness fades in over the fixed area")
panel.ribbons.settings:Click()
Check(panel.views.settings:IsShown() and first.region:IsVisible(), "changing tabs leaves the settled wet spots in place")
Check(panel.book.settingsSurface:IsShown(), "Settings opens on the flat workspace")
Eq(panel.book.paperLeft:GetAlpha(), 0, "painted parchment is suppressed under the Settings workspace")
Check(panel.book.workspaceGrain:GetAlpha() > 0, "Settings paper shows a softer preview of the grain setting")
panel.ribbons.journey:Click()
Check(not panel.book.settingsSurface:IsShown() and panel.book.paperLeft:GetAlpha() > 0,
    "returning to the diary restores the painted parchment")
Eq(panel.book.workspaceGrain:GetAlpha(), 0, "the softer grain only applies in Settings")
panel.ribbons.settings:Click()
Run(12)
local aligned
local leaves = {}
for _, patch in ipairs(Patches("wet", true)) do
    local path = patch.region.recorded.calls.SetTexture[1]
    Eq(patch.region:GetParent(), panel.book, "wet spots stay on the paper beneath the text")
    Check(path:find("weather%-finish%-rain"), "paper reveals the wet parchment atlas")
    local left = patch.region.recorded.calls.SetTexCoord[1] < 0.5
    local previous = leaves[patch.mask]
    if previous ~= nil and previous ~= left then aligned = true end
    leaves[patch.mask] = left
end
Check(aligned, "a raindrop that straddles the crease uses one mask on both leaves")
Check(#Patches("wet") <= 48, "steady rainfall uses bounded patches")

Section("surface water follows different paths and gives way to absorption")
ns.UI.CloseJournal()
ns.UI.ShowSettings("interface")
local traceDriver = ns.UI.JournalFrame().book.atmosphere
traceDriver:SetPreview("rain")
Tick(.25)
trace = RainTraces()[1]
Check(trace, "a new preview starts from the first landing")
local initialFrame = trace.recorded.calls.SetTexCoord[1]
local initialFootprint = trace.recorded.points[1]
local initialHeight = trace:GetHeight()
local initialWet = Patches("wet", true)[1].region:GetAlpha()
Tick(.55)
Check(trace:IsVisible() and trace.recorded.calls.SetTexCoord[1] ~= initialFrame, "water moves within the fixed landing area")
Eq(trace.recorded.points[1], initialFootprint, "the footprint stays anchored to the page")
Eq(trace:GetHeight(), initialHeight, "the texture stays the same size as the water moves")
Check(Patches("wet", true)[1].region:GetAlpha() > initialWet, "the wet fibers darken as the water travels")
Run(3)
local families = {}
local activeTraces = RainTraces()
for _, region in ipairs(activeTraces) do families[region.recorded.calls.SetTexCoord[3]] = true end
local distinct = 0
for _ in pairs(families) do distinct = distinct + 1 end
Check(distinct >= 2, "separate landings choose different water paths")
Check(#activeTraces <= 24, "rain reuses a bounded pool of trace textures")
traceDriver:SetPreview("fade")
Run(4)
Eq(#RainTraces(), 0, "surface glints disappear before their damp marks")
Check(#Patches("wet", true) > 0, "damp marks linger after visible water has soaked in")
traceDriver:SetPreview("live")
ns.UI.CloseJournal()
ns.UI.ShowJournal()

Section("snow settles separately and spots recover under shelter")
weather = types.Snow
mock.fire("WEATHER_CHANGED")
Tick(.35)
local powder = Patches("powder", true)[1]
Check(powder and #Patches("wet", true) > 0, "fresh powder accumulates while old wet spots linger")
local powderWidth, powderHeight = powder.mask:GetWidth(), powder.mask:GetHeight()
local fresh = powder.region:GetAlpha()
Tick(.25)
Check(powder.region:GetAlpha() > fresh, "powder becomes more visible as it settles")
Eq(powder.mask:GetWidth(), powderWidth, "powder settles without growing")
Run(2)
local settled = powder.region:GetAlpha()
sheltered = true
mock.fire("ZONE_CHANGED_INDOORS")
Tick(.3)
Check(#Patches("powder", true) > 0, "shelter does not remove settled powder immediately")
Run(7)
Check(powder.region:GetAlpha() > 0 and powder.region:GetAlpha() < settled, "powder fades under shelter")
Eq(powder.mask:GetWidth(), powderWidth, "powder width stays fixed while fading")
Eq(powder.mask:GetHeight(), powderHeight, "powder height stays fixed while fading")
Run(40)
Eq(#Patches("powder", true) + #Patches("wet", true), 0, "sheltered spots fade without replacements")
sheltered = false
mock.fire("ZONE_CHANGED_INDOORS")
Run(2)
Check(#Patches("powder", true) > 0, "snow builds up again outside")
ns.Style.SetGrain(0)
Eq(#Patches("powder", true), 0, "zero texture intensity clears settled effects immediately")
Run(2)
Eq(#Patches("powder", true), 0, "zero texture intensity prevents new spots")
ns.Style.SetGrain(100)
Run(1)
ns.UI.CloseJournal()
Eq(driver:GetScript("OnUpdate"), nil, "closing stops weather work")
weather = types.Clear
mock.fire("WEATHER_CHANGED")
mock.monotonic = GetTime() + 120
ns.UI.ShowJournal()
Eq(#Patches("powder", true), 0, "time spent stowed clears old powder")
Run(2)
Eq(#Patches("powder", true), 0, "clear weather makes no new spots")
ns.UI.CloseJournal()

Section("the Developer preview can isolate or fade every effect indoors")
weather, sheltered = types.Snow, true
ns.UI.ShowSettings("developer")
local settings = ns.UI.SettingsPage()
Eq(settings:Section(), "developer", "Developer is available from the Settings entry point")
local preview = settings.weatherPreview
Check(preview and preview:GetParent() == settings.panes.developer, "Developer has a temporary weather preview")
local function Choose(label)
    preview.choice:Click()
    Check(mock.MenuClick(label), "the weather menu offers " .. label)
    Eq(preview.choice.label:GetText(), label, "the active preview is shown in Developer")
end
local function Coat(file, partialOnly)
    local amount = 0
    local paperOnly = file == "rain" or file == "sandstorm"
    local owner = paperOnly and panel.book or panel
    local asset = (paperOnly and "weather-finish-" or "weather-cover-finish-") .. file .. ".tga"
    for _, region in ipairs(mock.frames) do
        local record = region.recorded
        local call = record.calls.SetTexture
        if region:GetParent() == owner and call and type(call[1]) == "string"
            and call[1]:find(asset, 1, true)
            and record.sublevel == (paperOnly and -4 or -2)
            and (not paperOnly or record.calls.SetTexCoord[1] == 0)
            and (not partialOnly or region:GetNumMaskTextures() > 0) and region:IsShown() then
            amount = amount + region:GetAlpha()
        end
    end
    return amount
end
local effects = { { "Rain", "rain" }, { "Snow", "snow" }, { "Frost", "frost" },
    { "Sandstorm", "sandstorm" }, { "Haze", "miscellaneous" } }
Eq(preview.choice.label:GetText(), "Live weather", "the journal starts in live weather")
for _, effect in ipairs(effects) do
    local label, file = unpack(effect)
    Choose(label)
    Eq(Coat(file), 0, label .. " starts on a clear book")
    Run(7)
    local settled = Coat(file)
    Check(settled > 0, label .. " builds indoors")
    for _, other in ipairs(effects) do
        if other ~= effect then Eq(Coat(other[2]), 0, label .. " is previewed by itself") end
    end
    Choose("Fade out")
    Eq(Coat(file), settled, "fading begins from the existing effect")
    mock.fire("WEATHER_CHANGED")
    Run(5)
    Check(Coat(file) < settled, label .. " fades even if real weather changes")
end

Section("preview speed controls buildup and fade on the same timeline")
local function ChooseSpeed(label)
    local speed = ns.UI.SettingsPage().weatherPreviewSpeed
    Check(speed and speed:GetParent() == ns.UI.SettingsPage().panes.developer, "Developer has a preview speed control")
    speed.choice:Click()
    Check(mock.MenuClick(label), "the speed menu offers " .. label)
    Eq(speed.choice.label:GetText(), label, "the current preview speed is shown")
end
ChooseSpeed("1×")
Choose("Frost")
Run(4)
local beforeSpeedChange = Coat("frost")
Choose("Frost")
Run(3)
mock.monotonic = GetTime() + 1
ChooseSpeed("4×")
Check(math.abs(Coat("frost") - beforeSpeedChange) < 0.00001,
    "changing speed advances the time since the last paint at the old rate")
Run(1)
local spedUp = Coat("frost")
Check(spedUp > beforeSpeedChange, "frost keeps building after a speed change")

ChooseSpeed("1×")
Choose("Frost")
Run(8)
Check(math.abs(Coat("frost") - spedUp) < 0.00001, "4× continues from the current age and advances four times as fast")
Choose("Fade out")
Run(4)
local normalFade = Coat("frost")
ChooseSpeed("4×")
Choose("Frost")
Run(2)
Choose("Fade out")
Run(1)
Check(math.abs(Coat("frost") - normalFade) < 0.00001, "fade uses the same preview rate as buildup")
ChooseSpeed("1×")

Section("the preview travels with the book and stays out of its settings")
local previousGrain = ns.Setting("paperGrain")
Choose("Rain")
Run(4)
Check(#Patches("wet", true) > 0, "preview rain leaves the normal wet spots")
panel.ribbons.journey:Click()
local before = Coat("rain")
Run(2)
Check(Coat("rain") > before, "the preview keeps building on Your Diary")
ns.UI.ShowSettings("developer")
Eq(preview.choice.label:GetText(), "Rain", "the preview selection survives a page turn")
sheltered = false
Choose("Live weather")
Eq(Coat("rain"), 0, "returning to live weather removes simulated exposure")
Run(3)
Check(Coat("snow") > 0 and #Patches("powder", true) > 0, "returning to live weather samples the actual snow")
Choose("Frost")
ns.Style.SetGrain(0)
Check(preview.unavailable, "a zero paper texture cannot start an invisible preview")
ns.Style.SetGrain(previousGrain)
Check(not preview.unavailable, "raising paper texture makes the preview available again")
Choose("Rain")
Run(1)
ChooseSpeed("2×")
ns.UI.CloseJournal()
ns.UI.ShowSettings("developer")
Eq(preview.choice.label:GetText(), "Live weather", "closing the book ends the preview")
Eq(settings.weatherPreviewSpeed.choice.label:GetText(), "2×", "the preview speed survives reopening the diary this session")
ChooseSpeed("1×")
Eq(Coat("rain"), 0, "the simulated coat was cleared on close")
Eq(ns.Setting("paperGrain"), previousGrain, "previewing never rewrites paper texture intensity")
Eq(ns.db.settings.weatherPreview, nil, "the preview choice is never stored")
Eq(ns.db.settings.weatherPreviewSpeed, nil, "the preview speed is never stored")
ns.UI.CloseJournal()

Section("weather accumulates before the first opening and keeps changing offscreen")
mock.Reset()
weather, sheltered = types.Clear, false
Enum.WeatherType = types
local intensity, samples = 1, 0
C_Weather = { GetCurrentWeather = function()
    samples = samples + 1
    return { type = weather, intensity = intensity }
end }
IsIndoors = function() return sheltered end
mock.monotonic = 100
ns = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD", true, false)
mock.monotonic = 101
weather = types.Rain
mock.fire("WEATHER_CHANGED")
mock.monotonic = 111
Eq(#Patches("wet"), 0, "observing rain before opening creates no spot textures")
ns.UI.ShowJournal()
panel = ns.UI.JournalFrame()
driver = panel.book.atmosphere
local wetAfterTenSeconds = Coat("rain")
Check(wetAfterTenSeconds > 0.1, "first opening shows ten seconds of accumulated wetness")
Check(#Patches("wet", true) > 0, "first opening reveals drops from recent rain")
ns.UI.CloseJournal()

mock.monotonic = 114
weather = types.Snow
mock.fire("WEATHER_CHANGED")
mock.monotonic = 127
ns.UI.ShowJournal()
Check(Coat("rain") > 0 and Coat("rain") < wetAfterTenSeconds, "wetness fades from when hidden rain ended")
local settledSnow = Coat("snow")
Check(settledSnow > 0.06 and #Patches("powder", true) > 0, "hidden snow accumulates before reopening")
ns.UI.CloseJournal()

mock.monotonic = 129
sheltered = true
mock.fire("ZONE_CHANGED_INDOORS")
mock.monotonic = 153
ns.UI.ShowJournal()
Check(Coat("snow") < settledSnow, "snow has been receding since the book entered shelter")
Eq(#Patches("powder", true), 0, "sheltered snow deposits finish aging offscreen")
ns.UI.CloseJournal()

Section("the fallback sampler and preview use separate timelines")
mock.monotonic = 200
weather, sheltered, intensity = types.Rain, false, 0.2
local sampleWeather
for _, timer in ipairs(mock.tickers) do
    local previous = samples
    timer.fn()
    if samples > previous then sampleWeather = timer.fn; break end
end
Check(sampleWeather, "weather is sampled with the diary closed")
mock.monotonic = 210
intensity = 1
sampleWeather()
ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
local lightRain = Coat("rain")
Check(lightRain > 0.02 and lightRain < 0.10, "heavier rain does not apply to the previous ten seconds")
ChooseSpeed("8×")
Choose("Frost")
Run(12)
Eq(Coat("rain"), 0, "live rain remains hidden throughout the frost preview")
Choose("Live weather")
Check(Coat("rain") > lightRain * 2 and #Patches("wet", true) > 0, "ending preview restores accumulated live rain")
Check(Coat("rain") < 0.80, "live rain has elapsed in real time even at the fastest preview rate")
Eq(Coat("frost"), 0, "simulated frost stays out of the live exposure")
ChooseSpeed("1×")
ns.UI.CloseJournal()

mock.fire("PLAYER_LEAVING_WORLD")
local beforeLoading = samples
mock.monotonic = 275
sampleWeather()
Eq(samples, beforeLoading, "the fallback sampler pauses during the loading screen")
mock.fire("PLAYER_ENTERING_WORLD")
ns.UI.ShowJournal()
Check(Coat("rain") < lightRain, "the previous storm clears during the unobserved loading interval")
Eq(#Patches("wet", true), 0, "no new drops land during the loading interval")
ns.UI.CloseJournal()

Section("nearby hits share one reveal of the same material")
local function BeginRain()
    mock.Reset()
    weather, sheltered = types.Rain, false
    Enum.WeatherType = types
    C_Weather = { GetCurrentWeather = function() return { type = weather, intensity = 1 } end }
    IsIndoors = function() return sheltered end
    mock.monotonic = 100
    ns = T.Boot()
    mock.fire("PLAYER_ENTERING_WORLD")
    ns.UI.ShowJournal()
    panel = ns.UI.JournalFrame()
    driver = panel.book.atmosphere
end
BeginRain()

local function FootReveals()
    local found, registered = {}, {}
    for _, patch in ipairs(Patches("wet", true)) do
        if not registered[patch.mask] then
            registered[patch.mask] = true
            local anchor = patch.mask.recorded.points[1].args
            local x, y = anchor[3], -anchor[4]
            if x > 380 and x < 398 and y > 573 and y < 590 then
                found[#found + 1] = { x = x, y = y, alpha = patch.region.recorded.calls.SetAlpha[1], width = patch.mask:GetWidth() }
            end
        end
    end
    return found
end

Run(20)
local firstReveal = FootReveals()
Eq(#firstReveal, 1, "the first hit has revealed the lower binding")
Run(5)
local secondReveal = FootReveals()
Eq(#secondReveal, 1, "a nearby hit extends the same reveal instead of stacking another patch")
Eq(secondReveal[1].x, firstReveal[1].x, "the reveal keeps the original x")
Eq(secondReveal[1].y, firstReveal[1].y, "the reveal keeps the original y")
Check(secondReveal[1].alpha < .39, "a repeated hit contributes one subtle damp mark even at peak rain")
Eq(secondReveal[1].width, firstReveal[1].width, "a repeated hit keeps the same outline through the fade")
Run(9)
Check(#FootReveals() <= 1, "the full wet coat still allows only one damp mark at the same landing")
ns.UI.CloseJournal()

BeginRain()
Run(20)
ns.UI.CloseJournal()
mock.monotonic = 125
ns.UI.ShowJournal()
local resumed = FootReveals()
Eq(#resumed, 1, "the region is still revealed after the diary was closed")
Eq(resumed[1].x, secondReveal[1].x, "a hit while closed reveals the same x as continuous rain")
Eq(resumed[1].y, secondReveal[1].y, "a hit while closed reveals the same y as continuous rain")
ns.UI.CloseJournal()

Section("sustained previews reach a full coat across the book and fade back")
local finishCases = { {"Rain", "rain"}, {"Snow", "snow"}, {"Frost", "frost"},
    {"Sandstorm", "sandstorm"}, {"Haze", "miscellaneous"} }
ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview

local function Finished(file)
    local layers = {}
    for _, region in ipairs(mock.frames) do
        local call = region.recorded.calls.SetTexture
        if call and type(call[1]) == "string" and call[1]:find("finish-" .. file .. ".tga", 1, true)
            and region:GetNumMaskTextures() == 0 then
            local alpha = region:IsShown() and region:GetAlpha() or 0
            layers[#layers + 1] = { region = region, alpha = alpha }
        end
    end
    return layers
end

for _, effect in ipairs(finishCases) do
    local label, file = unpack(effect)
    Choose(label)
    local layers = Finished(file)
    local pageOnly = file == "sandstorm" or file == "rain"
    Eq(#layers, pageOnly and 2 or 3, label .. " has full overlays for its exposed surfaces")
    for _, layer in ipairs(layers) do Eq(layer.alpha, 0, label .. " starts with the full coat hidden") end
    Tick(120)
    if file == "rain" then Eq(#RainTraces(), 0, "surface traces give way to the fully soaked finish") end
    for _, layer in ipairs(Finished(file)) do
        Check(layer.alpha >= (file == "sandstorm" and 0.80 or 0.55) and layer.alpha < 1,
            label .. " reaches a visible full coat with headroom for ink")
        Eq(layer.region:GetNumMaskTextures(), 0, label .. " at full exposure uses its whole surface")
    end
    Eq(Coat(file, true), 0, label .. " has finished crossfading from the earlier partial coat")
    Choose("Fade out")
    local before = Finished(file)[1].alpha
    Tick(7)
    Check(Finished(file)[1].alpha < before, label .. " fades from the full coat")
    Tick(240)
    Eq(Finished(file)[1].alpha, 0, label .. " clears after a sustained recovery")
end
ns.UI.CloseJournal()

local function PageWeatherLayers(file)
    local gutter, paper, cover = {}, 0, 0
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        local coords = region.recorded.calls.SetTexCoord
        local alpha = region:IsShown() and region:GetAlpha() or 0
        if type(path) == "string" and path:find("weather-gutter-" .. file .. ".tga", 1, true) then
            gutter[#gutter + 1] = { region = region, coords = coords, alpha = alpha }
        elseif type(path) == "string" and path:find("weather-finish-" .. file .. ".tga", 1, true)
            and region:GetParent() == panel.book and region.recorded.sublevel == -4 and coords[1] == 0 then
            paper = paper + alpha
        elseif type(path) == "string" and path:find("weather-cover-finish-" .. file .. ".tga", 1, true)
            and region:GetParent() == panel then
            cover = cover + alpha
        end
    end
    return gutter, paper, cover
end

Section("light live weather can saturate and climate can frost the entire book")
mock.Reset()
Enum.WeatherType = types
local liveType, liveIntensity = types.Rain, 0.2
C_Weather = { GetCurrentWeather = function() return { type = liveType, intensity = liveIntensity } end }
mock.monotonic = 100
ns = T.Boot()
mock.fire("PLAYER_ENTERING_WORLD")
ns.UI.ShowJournal()
panel = ns.UI.JournalFrame()
driver = panel.book.atmosphere
Tick(8)
Eq(Finished("rain")[1].alpha, 0, "light rain does not soak the whole book immediately")
ns.UI.CloseJournal()
mock.monotonic = 460
ns.UI.ShowJournal()
Check(Finished("rain")[1].alpha >= 0.8, "sustained light rain soaks the book while it is closed")
local drizzle = PageWeatherLayers("rain")
Check(drizzle[1].alpha > 0 and drizzle[3].alpha == 0, "light rain soaks the paper without forming wide pools")

liveType, liveIntensity = types.Clear, 0
mock.mapID, mock.mapNames[1426] = 1426, "Dun Morogh"
mock.fire("ZONE_CHANGED_NEW_AREA")
Tick(120)
Check(Finished("frost")[1].alpha >= 0.8, "time outdoors in a cold zone freezes the book")
liveType, liveIntensity = types.Snow, 1
mock.fire("WEATHER_CHANGED")
Tick(120)
local snowAndFrost = Finished("snow")[1].alpha + Finished("frost")[1].alpha
Check(snowAndFrost <= 0.95, "snow and frost share a whole-book opacity budget")
ns.UI.CloseJournal()


Section("weather reveals advance through fixed masks")
ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Frost")
local stages = {}
for _, region in ipairs(mock.frames) do
    local mask = region:GetMaskTexture(1)
    local asset = mask and mask:GetTexture()
    if region:GetParent() == panel and type(asset) == "string" and asset:find("reveal-stages-frost", 1, true) then
        stages[#stages + 1] = { region = region, mask = mask, coords = mask.recorded.calls.SetTexCoord }
    end
end
Eq(#stages, 2, "frost has two spatial stages anchored to the book")
Tick(2)
Check(stages[1].region:GetAlpha() > 0 and stages[2].region:GetAlpha() == 0, "edge frost reveals first")
Tick(7)
Check(stages[2].region:GetAlpha() > 0, "inland frost appears as exposure accumulates")
for _, stage in ipairs(stages) do
    Eq(stage.mask.recorded.calls.SetTexCoord, stage.coords, "reveal coordinates stay fixed as opacity changes")
end
ns.UI.CloseJournal()

Section("sand collects and clears in the gutter on its own schedule")
local function SandBanks()
    local banks = {}
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        if type(path) == "string" and path:find("weather-sand-drifts.tga", 1, true) then
            banks[#banks + 1] = region
        end
    end
    return banks
end

local function SandGusts()
    local gusts = {}
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        if type(path) == "string" and path:find("weather-sand-gusts.tga", 1, true) then
            gusts[#gusts + 1] = region
        end
    end
    return gusts
end

ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Sandstorm")
local gusts = SandGusts()
Check(#gusts >= 4 and #gusts <= 8, "the storm uses a bounded group of gusts across the two leaves")
for _, gust in ipairs(gusts) do
    Eq(gust:GetParent(), panel.book, "blowing sand is painted below the ink")
    Eq(gust:GetNumMaskTextures(), 1, "each moving texture has a single full leaf clip")
    Check(gust:GetMaskTexture(1):GetTexture():find("weather%-rain%-leaf%-%a+%.tga"),
        "the moving grains use the full-UV parchment outline")
    Eq(gust:IsVisible(), false, "gusts start clear")
end
local banks = SandBanks()
Eq(#banks, 2, "settled sand uses a separate bank texture for each leaf")
for _, bank in ipairs(banks) do
    Eq(bank:GetParent(), panel.book, "banks rest on the open book")
    Eq(bank:GetNumMaskTextures(), 0, "the bank outline is baked so the deposit cannot be cut in half")
    Eq(bank:IsVisible(), false, "the preview starts with no sand banks")
end
local channels = PageWeatherLayers("sandstorm")
Eq(#channels, 4, "sand in the gutter has two fixed stages for each leaf")
for _, layer in ipairs(channels) do
    Eq(layer.region:GetParent(), panel.book, "sand deposits are drawn over the paper")
    Eq(layer.region:GetNumMaskTextures(), 0, "the gutter has its parchment edge baked into the artwork")
    Eq(layer.alpha, 0, "the sand preview starts with a clean gutter")
end
Tick(2)
local early, film, shell = PageWeatherLayers("sandstorm")
Check(early[1].alpha > film and early[3].alpha == 0, "the crease catches sand before the wider buildup")
Eq(banks[1]:IsVisible(), false, "loose grit arrives before banks build")
Eq(shell, 0, "sandstorm artwork stays on the exposed leaves")
do
    local positions, sizes, moved = {}, {}, false
    for _ = 1, 40 do
        Tick(.25)
        for i, gust in ipairs(gusts) do
            if gust:IsVisible() then
                local x = gust.recorded.points[1].args[3]
                if positions[i] and x > positions[i] + 1 then moved = true end
                positions[i] = x
                if not sizes[i] then sizes[i] = gust:GetWidth() end
                Eq(gust:GetWidth(), sizes[i], "sand travels without changing the texture size")
            else
                positions[i] = nil
            end
        end
    end
    Check(moved, "fine sand visibly sweeps across the parchment")
end
local _, visibleFilm = PageWeatherLayers("sandstorm")
Check(visibleFilm > 0.65, "a substantial dust film is visible within twelve seconds of the preview")
Check(banks[1]:GetAlpha() > 0.55 and banks[1]:GetAlpha() < 0.94, "sand banks take shape as the storm builds")
Tick(35)
local loaded, settledFilm = PageWeatherLayers("sandstorm")
Check(loaded[3].alpha > early[1].alpha and settledFilm > 0, "sand spills onto the leaf as exposure continues")
local packedBank = banks[1]:GetAlpha()
Check(packedBank >= 0.90 and banks[2]:GetAlpha() == packedBank, "a sustained sandstorm leaves substantial deposits")
Choose("Fade out")
local beginning, initialFilm = PageWeatherLayers("sandstorm")
Eq(beginning[3].alpha, loaded[3].alpha, "switching to Fade out keeps the current deposit")
Eq(initialFilm, settledFilm, "switching to Fade out keeps the current paper film")
Eq(banks[1]:GetAlpha(), packedBank, "switching to Fade out does not erase accumulated sand")
Tick(8)
Check(banks[1]:GetAlpha() > 0 and banks[1]:GetAlpha() < packedBank, "banks fade while their shape stays in place")
for _, gust in ipairs(gusts) do Eq(gust:IsVisible(), false, "the wind clears while the banks are still visible") end
Tick(20)
local thinning = PageWeatherLayers("sandstorm")
Check(thinning[1].alpha > thinning[3].alpha, "sand recedes into the crease first")
Tick(152)
local remaining, cleared = PageWeatherLayers("sandstorm")
Eq(cleared, 0, "the paper film has fully cleared")
Check(remaining[1].alpha > 0.02, "the gutter retains sand after the parchment clears")
for index, layer in ipairs(remaining) do
    Eq(layer.coords, channels[index].coords, "buildup and recovery never move the artwork")
end
Tick(240)
local clearedGutter = PageWeatherLayers("sandstorm")
for _, layer in ipairs(clearedGutter) do Eq(layer.alpha, 0, "the last deposits fade completely") end
Eq(banks[1]:IsVisible(), false, "the settled banks clear completely")
ns.UI.CloseJournal()

Section("the sand deposit follows live weather while the diary is stowed")
liveType, liveIntensity = types.Clear, 0
mock.mapID = 1446
sheltered = false
IsIndoors = function() return sheltered end
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.monotonic = GetTime() + 40
ns.UI.ShowJournal()
local dryWind = PageWeatherLayers("sandstorm")
Check(dryWind[1].alpha > 0 and dryWind[1].alpha < 0.18 and dryWind[3].alpha == 0,
    "desert climate leaves only a light trace of grit in the crease")
Eq(banks[1]:IsVisible(), false, "clear desert weather leaves no banks on the leaves")
for _, gust in ipairs(gusts) do Eq(gust:IsVisible(), false, "calm desert weather leaves no moving sand") end
liveType, liveIntensity = types.Sandstorm, 1
mock.fire("WEATHER_CHANGED")
ns.UI.CloseJournal()
mock.monotonic = GetTime() + 45
ns.UI.ShowJournal()
local storm = PageWeatherLayers("sandstorm")
Check(storm[3].alpha > 0.80, "a live storm deposits a wider bank while the book is closed")
Check(storm[3].alpha > 4 * dryWind[1].alpha, "the storm deposit is distinct from clear desert weather")
sheltered = true
mock.fire("ZONE_CHANGED_INDOORS")
ns.UI.CloseJournal()
mock.monotonic = GetTime() + 180
ns.UI.ShowJournal()
local shelteredDust, shelteredFilm = PageWeatherLayers("sandstorm")
Eq(shelteredFilm, 0, "the exposed paper clears while stowed under shelter")
Check(shelteredDust[1].alpha > 0.02 and shelteredDust[3].alpha == 0, "shelter leaves slowly fading grit in the stowed gutter")
ns.Style.SetGrain(0)
local disabledDust = PageWeatherLayers("sandstorm")
for _, layer in ipairs(disabledDust) do Eq(layer.alpha, 0, "turning off weather appearance hides the deposits") end
ns.UI.CloseJournal()

Section("water pools between the leaves and drains before the parchment dries")
ns.Style.SetGrain(100)
ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Rain")
local dry = PageWeatherLayers("rain")
Eq(#dry, 4, "rain has two separately revealable pool stages on each leaf")
for _, layer in ipairs(dry) do
    Eq(layer.region:GetParent(), panel.book, "the pool is above the paper")
    Eq(layer.region:GetNumMaskTextures(), 0, "the gutter uses its baked cutout without another leaf mask")
    Eq(layer.alpha, 0, "rain preview starts without any pools")
end
for stage = 1, 2 do
    local left, right = dry[stage * 2 - 1], dry[stage * 2]
    Eq(left.coords[2], right.coords[1], "both halves sample the same continuous pool at the fold")
    Eq(left.region.recorded.points[2].args[3], right.region.recorded.points[1].args[3],
        "the two halves meet at the same stitch line")
end
Tick(2)
local wetCrease, dampPaper, wetBoard = PageWeatherLayers("rain")
Check(wetCrease[1].alpha > 0 and wetCrease[3].alpha == 0 and dampPaper > 0, "a little water pools as the page starts to soak")
Eq(wetBoard, 0, "rain is confined to the paper and fold")
Tick(45)
local standingWater, soakedPaper = PageWeatherLayers("rain")
Check(standingWater[3].alpha > wetCrease[1].alpha and soakedPaper > dampPaper, "the pools broaden as the paper soaks through")
Choose("Fade out")
local start, startPaper = PageWeatherLayers("rain")
Eq(start[3].alpha, standingWater[3].alpha, "beginning the fade does not jump the pool")
Eq(startPaper, soakedPaper, "beginning the fade does not jump the soaked paper")
Tick(18)
local draining = PageWeatherLayers("rain")
Check(draining[1].alpha > 0 and draining[3].alpha == 0, "water recedes into the narrow parts of the fold")
Tick(40)
local drained, stillDamp = PageWeatherLayers("rain")
Check(stillDamp > 0.01 and stillDamp < soakedPaper, "the parchment is still damp after the water has drained")
for index, layer in ipairs(drained) do
    Eq(layer.alpha, 0, "the pool is fully gone before the soaked paper clears")
    Eq(layer.coords, dry[index].coords, "the water pattern never slides as it recedes")
end
Tick(180)
local _, dried = PageWeatherLayers("rain")
Eq(dried, 0, "the parchment eventually dries completely")
ns.UI.CloseJournal()

Section("heavy rain adds flowing water and deeper saturation")
local function Downpour()
    local amounts = {}
    for _, region in ipairs(mock.frames) do
        local asset = region:GetTexture()
        local kind = type(asset) == "string" and asset:match("weather%-downpour%-(%a+)%.tga")
        if kind and region:IsVisible() then
            amounts[kind] = math.max(amounts[kind] or 0, region:GetAlpha())
            Eq(region:GetParent(), kind == "cover" and panel or panel.book, "heavy rain follows its material layer")
            if kind == "water" then
                Eq(region:GetNumMaskTextures(), 0, "pre-cut surface water spans the entire leaf without a cropped mask")
            end
        end
    end
    return amounts.cover or 0, amounts.paper or 0, amounts.water or 0
end

local function Runoff()
    local tracks = {}
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        if type(path) == "string" and path:find("weather-downpour-runoff.tga", 1, true) then
            tracks[#tracks + 1] = region
        end
    end
    return tracks
end

ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Rain")
Tick(45)
local ordinaryCover, ordinaryPaper, ordinaryWater = Downpour()
Eq(ordinaryCover + ordinaryPaper + ordinaryWater, 0, "ordinary rain keeps its own appearance")
Choose("Heavy rain")
local dryCover, dryPaper, dryWater = Downpour()
Eq(dryCover + dryPaper + dryWater, 0, "heavy rain starts on a dry diary")
Tick(3)
local wetCover, wetPaper, water = Downpour()
Check(wetCover > 0 and wetPaper > 0 and water > wetPaper, "surface water gathers while the fibers soak")
Tick(45)
local soakedCover, soakedPaper, runoff = Downpour()
Check(soakedCover > wetCover and soakedPaper > wetPaper and runoff > water, "all three heavy layers build")
Run(1)
Check(#RainTraces() > 0, "a heavy storm still renews moving water over the saturated finish")
Check(#Patches("wet", true) > 0, "fresh hits leave local absorption even on saturated paper")
local tracks = Runoff()
Check(#tracks >= 4 and #tracks <= 8, "heavy rain uses a bounded set of distinct runoff paths")
local cells, moving, lastY = {}, {}, {}
for index, track in ipairs(tracks) do
    Eq(track:GetParent(), panel.book, "runoff artwork sits on the book below the writing")
    Eq(track:GetNumMaskTextures(), 1, "the cutout is baked into the runoff so only the moving mask is needed")
    local reveal = track:GetMaskTexture(1)
    Check(reveal and reveal:GetTexture():find("weather-downpour-wave.tga", 1, true), "a soft mask carries each wave")
    local crop = track.recorded.calls.SetTexCoord
    local cell = crop[1] .. ":" .. crop[3]
    Check(not cells[cell], "each path has separate registered artwork")
    cells[cell] = true
    moving[index] = { mask = reveal, anchor = track.recorded.points[1], crop = crop, height = reveal:GetHeight() }
end
local moved, maxTogether = {}, 0
for _ = 1, 45 do
    Tick(.1)
    local together = 0
    for index, track in ipairs(tracks) do
        local wave = moving[index]
        if track:IsVisible() then
            local y = wave.mask.recorded.points[1].args[4]
            if lastY[index] and y < lastY[index] then moved[index] = true end
            lastY[index] = y
            together = together + 1
        else
            lastY[index] = nil
        end
    end
    maxTogether = math.max(maxTogether, together)
end
local moveCount = 0
for index, wave in ipairs(moving) do
    local track = tracks[index]
    Eq(track.recorded.points[1], wave.anchor, "the source water stays registered as the mask travels")
    Eq(track.recorded.calls.SetTexCoord, wave.crop, "runoff keeps sampling the same path")
    Eq(wave.mask:GetHeight(), wave.height, "the reveal travels at a fixed size")
    if moved[index] then moveCount = moveCount + 1 end
end
Check(moveCount >= 4 and maxTogether > 1, "separate waves move downhill during fully saturated heavy rain")
local closed = {}
local function TrackClosedWaves()
    for index, track in ipairs(tracks) do
        if not track:IsVisible() then closed[index] = true end
        if closed[index] and track:IsVisible() then closed.restarted = true end
    end
end
local function FadeDownpour()
    local peak, contact = 0
    for _, bead in ipairs(RainTraces()) do
        if bead:GetAlpha() > peak then
            peak, contact = bead:GetAlpha(), bead.recorded.points[1].args
        end
    end
    Check(contact, "there is a visible drop as the storm stops")
    local function ContactAlpha(regions)
        for _, region in ipairs(regions) do
            local point = region.recorded.points[1].args
            if point[3] == contact[3] and point[4] == contact[4] then return region:GetAlpha() end
        end
        return 0
    end
    Choose("Fade out")
    Eq(ContactAlpha(RainTraces()), peak, "stopping the storm preserves the current bead opacity")
    local fading = 0
    for _ = 1, 32 do
        Tick(.1)
        TrackClosedWaves()
        local alpha = ContactAlpha(RainTraces())
        if alpha > .025 and alpha < peak * .60 then fading = fading + 1 end
    end
    Check(fading >= 4, "the bead spends multiple frames visibly fading into the paper")
    Eq(ContactAlpha(RainTraces()), 0, "the original bead finishes its fade")
    local damp
    for _, patch in ipairs(Patches("wet", true)) do
        local point = patch.mask.recorded.points[1].args
        if point[3] == contact[3] and point[4] == contact[4] then damp = patch.region:GetAlpha() end
    end
    Check(damp and damp > .04, "the damp footprint remains at the same spot after the surface bead has absorbed")
end
FadeDownpour()
for _ = 1, 38 do
    Tick(.1)
    TrackClosedWaves()
end
Check(not closed.restarted, "new waves do not form once the storm stops")
for _, track in ipairs(tracks) do Eq(track:IsVisible(), false, "the last wave finishes before the paper dries") end
Tick(45)
local dryRim, damp, drained = Downpour()
Eq(dryRim + drained, 0, "cover gloss and flowing water drain")
Check(damp > 0.05 and damp < soakedPaper, "the soaked paper dries more slowly")
Tick(180)
local clearCover, clearPaper, clearWater = Downpour()
Eq(clearCover + clearPaper + clearWater, 0, "heavy exposure clears fully")
ns.UI.CloseJournal()

Section("live rain intensity controls the heavy finish")
sheltered = false
mock.mapID = 1429
liveType, liveIntensity = types.Rain, 0.55
mock.fire("WEATHER_CHANGED")
mock.monotonic = GetTime() + 120
ns.UI.ShowJournal()
local calmCover, calmPaper, calmWater = Downpour()
Eq(calmCover + calmPaper + calmWater, 0, "ordinary live rain can soak a diary without heavy runoff")
liveIntensity = 1
mock.fire("WEATHER_CHANGED")
Tick(4)
local _, _, rising = Downpour()
Check(rising > 0 and rising < 0.80, "a live downpour starts building gradually")
ns.UI.CloseJournal()
mock.monotonic = GetTime() + 40
ns.UI.ShowJournal()
local _, _, stowed = Downpour()
Check(stowed > rising, "heavy water gathers while the book is stowed")
liveIntensity = 0.55
mock.fire("WEATHER_CHANGED")
Tick(45)
local recededCover, recededPaper, recededWater = Downpour()
Eq(recededCover + recededWater, 0, "weaker rain lets the heavy surface water drain")
Check(recededPaper > 0 and Finished("rain")[1].alpha > 0, "ordinary rain and residual saturation remain")
ns.UI.CloseJournal()

Section("snow settles separately on the tab crests and binding stitches")
local function TabSnow()
    local caps = {}
    for _, region in ipairs(mock.frames) do
        local file = region:GetTexture()
        if type(file) == "string" and file:find("weather-snow-tabs.tga", 1, true) then
            caps[#caps + 1] = region
        end
    end
    return caps
end

ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Snow")
local caps = TabSnow()
Eq(#caps, #ns.UI.Journal.Ribbons(), "every index tab has a powder cap")
local capCells = {}
for index, ribbon in ipairs(ns.UI.Journal.Ribbons()) do
    local cap, tab = caps[index], panel.ribbons[ribbon.key]
    Eq(cap:GetParent(), panel, "snow sits above the stock and beneath the labels")
    Eq(cap.recorded.points[1].args[1], tab, "each cap follows its tab's position")
    Eq(cap.recorded.points[2].args[1], tab, "each cap follows its tab's width")
    local crop = cap.recorded.calls.SetTexCoord
    local cell = crop[1] .. ":" .. crop[3]
    Check(not capCells[cell], "each tab uses a distinct snowdrift silhouette")
    capCells[cell] = true
    Eq(cap:IsVisible(), false, "snow preview starts with clear tabs")
end
Tick(12)
local earlySnow = PageWeatherLayers("snow")
Eq(#earlySnow, 2, "each buildup stage draws one unbroken cap across the fold")
local fold = panel.book.paperEdges[2]
for _, deposit in ipairs(earlySnow) do
    local region = deposit.region
    local top, bottom = unpack(region.recorded.points)
    Eq(region:GetParent(), panel.book, "the binding cap belongs to the open book")
    Eq(top.point, "TOP", "the cap is centered over the binding")
    Eq(top.args[3], fold, "the cap straddles the seam")
    Eq(bottom.args[3], fold, "the foot stays aligned with the cap")
    Eq(region:GetNumMaskTextures(), 0, "the two leaf masks cannot slice a cap in half")
end
Check(earlySnow[1].alpha > 0, "a soft cap is already visible in the early buildup")
local earlyCap = caps[1]:GetAlpha()
Check(caps[1]:IsVisible() and earlyCap > 0 and earlyCap < 0.8, "powder builds gradually on the tabs")
Tick(50)
local packed = PageWeatherLayers("snow")
Check(packed[2].alpha > earlySnow[2].alpha, "heavier deposits collect around the stitches")
local fullCap = caps[1]:GetAlpha()
Check(fullCap > earlyCap, "the tab caps thicken during sustained snowfall")
panel.book.paperLeft:Hide()
Tick(.1)
for _, deposit in ipairs(PageWeatherLayers("snow")) do
    Eq(deposit.alpha, 0, "a missing leaf hides the shared cap instead of showing a cut half")
end
panel.book.paperLeft:Show()
Tick(.1)
Check(PageWeatherLayers("snow")[2].alpha > 0, "the intact caps return with the open spread")
Choose("Fade out")
Tick(24)
Check(caps[1]:GetAlpha() > 0 and caps[1]:GetAlpha() < fullCap, "tab snow fades in place")
Tick(240)
local clearedSnow = PageWeatherLayers("snow")
Eq(caps[1]:IsVisible(), false, "the tabs clear completely")
for _, layer in ipairs(clearedSnow) do Eq(layer.alpha, 0, "the stitch caps clear too") end
ns.UI.CloseJournal()

Section("Haze drifts across the artwork and thins in different places")
local function FogLayers()
    local layers = {}
    for _, region in ipairs(mock.frames) do
        local asset = region:GetTexture()
        if type(asset) == "string" and asset:find("weather-fog-wisps.tga", 1, true) then
            layers[#layers + 1] = region
        end
    end
    return layers
end

ns.UI.ShowSettings("developer")
preview = ns.UI.SettingsPage().weatherPreview
Choose("Haze")
local mist = FogLayers()
Check(#mist >= 3 and #mist <= 8, "fog uses a small number of separate wisps")
local guard = mist[1]:GetMaskTexture(1)
Check(guard and type(guard:GetTexture()) == "string" and guard:GetTexture():find("weather-fog-guard.tga", 1, true),
    "fog has a shared soft perimeter")
for _, wisp in ipairs(mist) do
    Eq(wisp:GetParent(), panel.book, "fog is drawn under the diary content")
    Eq(wisp:GetMaskTexture(1), guard, "each moving patch fades at the same perimeter")
    Eq(wisp:IsVisible(), false, "the haze preview starts clear")
end
Tick(10)
local positions, opacities = {}, {}
for index, wisp in ipairs(mist) do
    positions[index], opacities[index] = wisp.recorded.points[1].args, wisp:GetAlpha()
end
Tick(5)
local moved, brightened, thinned
for index, wisp in ipairs(mist) do
    local position = wisp.recorded.points[1].args
    local delta = wisp:GetAlpha() - opacities[index]
    moved = moved or position[3] ~= positions[index][3] or position[4] ~= positions[index][4]
    brightened = brightened or delta > .01
    thinned = thinned or delta < -.01
    Check(wisp:GetAlpha() <= .50, "fog remains translucent")
end
Check(moved and brightened and thinned, "wisps drift and change opacity independently")
Choose("Fade out")
Tick(45)
for _, wisp in ipairs(mist) do Eq(wisp:IsVisible(), false, "fading clears airborne fog") end
ns.UI.CloseJournal()

Section("misty places carry a light outdoor fog")
liveType, liveIntensity, sheltered = types.Clear, 0, false
mock.mapID = 1431
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.monotonic = GetTime() + 45
ns.UI.ShowJournal()
local peak = 0
for _, wisp in ipairs(mist) do peak = math.max(peak, wisp:GetAlpha()) end
Check(peak > 0 and peak < .20, "Duskwood can have light fog under clear skies")
sheltered = true
mock.fire("ZONE_CHANGED_INDOORS")
Tick(40)
for _, wisp in ipairs(mist) do Eq(wisp:IsVisible(), false, "fog clears when taking shelter") end
sheltered = false
mock.mapID = 1435
mock.fire("ZONE_CHANGED_NEW_AREA")
Tick(30)
local visible
for _, wisp in ipairs(mist) do visible = visible or wisp:IsVisible() end
Check(visible, "the Swamp of Sorrows also has ambient fog")
mock.mapID = 1429
liveType, liveIntensity = types.Miscellaneous, 1
mock.fire("WEATHER_CHANGED")
Tick(30)
local weatherPeak = 0
for _, wisp in ipairs(mist) do weatherPeak = math.max(weatherPeak, wisp:GetAlpha()) end
Check(weatherPeak > .20, "reported haze builds fog even outside misty zones")
ns.Style.SetGrain(0)
for _, wisp in ipairs(mist) do Eq(wisp:IsVisible(), false, "zero texture intensity clears all the wisps") end
ns.UI.CloseJournal()

local function CheckImmersion()
    Section("soaked preview dries in three layers over three minutes")
    local function SoakedLayers()
        local layers = { paper = 0, margins = 0, fold = 0, film = 0, pools = 0, cover = 0 }
        for _, region in ipairs(mock.frames) do
            local asset = region:GetTexture()
            local kind = type(asset) == "string" and asset:match("weather%-soaked%-(%a+)%.tga")
            if kind == "drying" and region.frameType == "Texture" then
                kind = region.recorded.calls.SetTexCoord[3] < .5 and "margins" or "fold"
            end
            if kind and layers[kind] and region:IsVisible() then
                if kind == "cover" then
                    Eq(region:GetParent(), panel, "damp leather belongs to the cover")
                else
                    Eq(region:GetParent(), panel.book, "soaking sits over the diary stock and below ink")
                    Eq(region:GetNumMaskTextures(), 0, "immersion uses a pre-cut leaf without cropped runtime masks")
                end
                layers[kind] = math.max(layers[kind], region:GetAlpha())
            end
        end
        return math.max(layers.paper, layers.margins, layers.fold), layers.film, layers.pools, layers.cover,
            layers.paper, layers.margins, layers.fold
    end

    ns.Style.SetGrain(100)
    ns.UI.ShowSettings("developer")
    preview = ns.UI.SettingsPage().weatherPreview
    Choose("Surface swim")
    local swimPaper, swimFilm, swimPools, swimCover, swimField, swimMargins = SoakedLayers()
    Check(swimPaper < .5 and swimField > .17 and swimMargins > .30 and swimMargins > swimField,
        "surface swimming leaves visible dampness with more moisture at the margins")
    Check(swimFilm > .15 and swimPools < .3 and swimCover > 0, "surface swimming leaves light surface water")
    Tick(30)
    local midSwim = SoakedLayers()
    Check(midSwim > .1 and midSwim < swimPaper, "the lighter soak is still visible halfway through drying")
    Tick(29)
    Check(SoakedLayers() > 0, "a surface swim stays damp for about a minute")
    Tick(1)
    Eq(SoakedLayers(), 0, "the surface swim preview clears at one minute")
    ChooseSpeed("8×")
    Choose("Surface swim")
    Eq(SoakedLayers(), swimPaper, "8× speed starts with the same visible surface soak")
    Tick(3.75)
    Eq(SoakedLayers(), midSwim, "the same surface soak is halfway dry at 3.75 seconds")
    Tick(3.75)
    Eq(SoakedLayers(), 0, "8× speed clears the surface swim at 7.5 seconds")
    Choose("Surface swim")
    Eq(SoakedLayers(), swimPaper, "reselecting Surface swim restarts its fade")
    ChooseSpeed("1×")
    Choose("After a dive")
    local soakedPaper, soakedFilm, soakedPools, soakedCover = SoakedLayers()
    Check(soakedPaper > .85 and soakedFilm > .85 and soakedPools > .85, "the preview starts fully soaked")
    Check(soakedCover > .8, "the soaked preview paints its own damp leather")
    local hanging, binding = {}, {}
    for _, region in ipairs(mock.frames) do
        local path = region:GetTexture()
        if type(path) == "string" and path:find("weather-soaked-beads.tga", 1, true) then
            local atBinding = region:GetParent() == panel.book
            local beads = atBinding and binding or hanging
            local anchor = region.recorded.points[1]
            Eq(anchor.args[1], atBinding and panel.book or panel, "beads stay attached to their own surface")
            Eq(anchor.args[2], atBinding and "TOPLEFT" or "BOTTOMLEFT", "beads hang below a stitch or the cover lip")
            Check(region:IsVisible(), "the fresh dive preview starts with attached water beads")
            beads[#beads + 1] = region
        end
    end
    Eq(#hanging, 3, "the cover lip carries three beads")
    Eq(#binding, 3, "each stitch carries a water bead")
    Eq(Downpour(), 0, "immersion leaves the heavy-rain gloss clear")
    for _, stripe in ipairs(PageWeatherLayers("rain")) do
        Eq(stripe.alpha, 0, "immersion leaves its own pockets of water along the fold")
    end
    local first = binding[1]
    local attachedY = first and first.recorded.points[1].args[4]
    local initialAlpha = first and first:GetAlpha()
    Tick(1)
    if first then
        Eq(first.recorded.points[1].args[4], attachedY, "a gathering bead stays attached")
        Check(first:GetAlpha() > initialAlpha, "a gathering bead becomes visible at its attachment")
    end
    panel.book.paperRight:Hide()
    Tick(.2)
    for _, bead in ipairs(binding) do Eq(bead:IsVisible(), false, "binding beads require the full spread") end
    Check(hanging[1]:IsVisible(), "cover drainage is independent of page visibility")
    panel.book.paperRight:Show()
    Tick(.8)
    Check(#Runoff() >= 4, "diving reuses the distinct runoff paths")
    local moving
    for _, track in ipairs(Runoff()) do moving = moving or track:IsVisible() end
    Check(moving, "water runs down the leaves just after leaving the water")
    Tick(1)
    local flowing = 0
    for _, track in ipairs(Runoff()) do
        if track:IsVisible() then flowing = flowing + 1 end
    end
    Eq(flowing, 2, "immersion leaves a pair of trails across the open spread")
    if first then
        Check(first:IsVisible() and first.recorded.points[1].args[4] < attachedY,
            "a released bead moves down from the stitch before fading")
        Check(first.recorded.calls.SetTexCoord[3] > .5, "a falling bead has lost its attachment neck")
    end
    Tick(17)
    for _, track in ipairs(Runoff()) do Eq(track:IsVisible(), false, "immersion runoff ends without repeating") end
    for _, bead in ipairs(hanging) do Eq(bead:IsVisible(), false, "the hanging water drains once") end
    for _, bead in ipairs(binding) do Eq(bead:IsVisible(), false, "binding beads finish draining without restarting") end
    local dampPaper, thinFilm, drainingPools = SoakedLayers()
    Check(thinFilm < drainingPools and drainingPools < dampPaper, "the exposed film drains first")
    Choose("Fade out")
    Eq(SoakedLayers(), dampPaper, "Fade out preserves the drying already in progress")
    Tick(25)
    local paper, film, pools = SoakedLayers()
    Check(paper > 0 and film == 0 and pools > 0, "pools outlast surface water")
    Tick(65)
    paper, film, pools = SoakedLayers()
    Check(paper > 0 and paper < dampPaper and film + pools == 0, "the fibers remain damp after the pools drain")
    local _, _, _, _, field, margins, fold = SoakedLayers()
    Eq(field, 0, "the exposed reading field dries first")
    Check(fold > margins and fold > 0, "the baked fold and foot stay damp longest")
    Tick(69)
    Check(SoakedLayers() > 0, "a trace of moisture remains until the three-minute mark")
    Tick(1)
    local dryPaper, dryFilm, dryPools, dryCover = SoakedLayers()
    Eq(dryPaper + dryFilm + dryPools + dryCover, 0, "the preview is dry at exactly 180 seconds")
    ChooseSpeed("4×")
    Choose("After a dive")
    Eq(first.recorded.points[1].args[4], attachedY, "restarting the preview returns the bead to the stitch")
    Check(first.recorded.calls.SetTexCoord[3] < .5, "a new bead starts with its attachment neck")
    Tick(44)
    Check(SoakedLayers() > 0, "accelerated preview still follows the same final drying stage")
    Tick(1)
    Eq(SoakedLayers(), 0, "four-times speed shows the three-minute cycle in 45 seconds")
    ChooseSpeed("1×")
    ns.UI.CloseJournal()

    Section("live soaking follows swimming, submersion, and time with the book closed")
    local oldSwimming, oldSubmerged = IsSwimming, IsSubmerged
    local swimming, submerged = true, false
    IsSwimming = function() return swimming end
    IsSubmerged = function() return submerged end
    local function WorldTick(seconds)
        mock.monotonic = GetTime() + seconds
        mock.now = mock.now + seconds
        for _, ticker in ipairs(mock.tickers) do
            if ticker.interval == 1 then ticker.fn() end
        end
    end
    liveType, liveIntensity, sheltered = types.Clear, 0, true
    WorldTick(1)
    WorldTick(70)
    for _ = 1, 8 do WorldTick(1) end
    ns.UI.ShowJournal()
    Tick(.5)
    local surfacePaper = SoakedLayers()
    Eq(surfacePaper, swimPaper, "a long live surface swim reaches the same wetness as the preview")
    ns.UI.CloseJournal()
    swimming = false
    WorldTick(1)
    ns.UI.ShowJournal()
    Check(SoakedLayers() > .3, "leaving a surface swim retains dampness on land")
    Tick(60)
    Eq(SoakedLayers(), 0, "live surface wetness clears after one minute")
    ns.UI.CloseJournal()
    submerged = true
    WorldTick(1)
    ns.UI.ShowJournal()
    for _ = 1, 6 do WorldTick(0) end
    Tick(.5)
    local dipPaper = SoakedLayers()
    Check(dipPaper > surfacePaper and dipPaper < .60, "one underwater reading gives an intermediate wetness even after duplicate observations")
    WorldTick(30)
    Tick(.5)
    Eq(SoakedLayers(), dipPaper, "a loading gap does not count as continuous submersion")
    for _ = 1, 6 do WorldTick(1) end
    Tick(.5)
    Eq(SoakedLayers(), soakedPaper, "sustained submersion fully soaks the paper even without swimming")
    swimming, submerged = true, false
    WorldTick(1)
    Tick(.5)
    Eq(SoakedLayers(), soakedPaper, "surfacing does not start the drying clock")
    swimming, submerged = nil, false
    WorldTick(45)
    Tick(.1)
    Eq(SoakedLayers(), soakedPaper, "an unreadable movement sample does not count as leaving water")
    ns.UI.CloseJournal()
    swimming = false
    WorldTick(1)
    WorldTick(85)
    ns.UI.ShowJournal()
    paper, film, pools = SoakedLayers()
    Check(paper > 0 and paper < soakedPaper and film == 0 and pools > 0, "drying continues while the book is closed and when indoors")
    local afterFirstExit = paper
    Check(type(AdventurersDiaryCharDB.immersion) == "table", "the confirmed exit stores a per-character checkpoint")
    Eq(AdventurersDiaryDB.immersion, nil, "the checkpoint stays out of account-wide data")
    submerged = true
    WorldTick(1)
    Tick(.5)
    Check(SoakedLayers() > 0 and SoakedLayers() < soakedPaper, "a brief re-entry keeps some of the previous wetness")
    for _ = 1, 6 do WorldTick(1) end
    Tick(.5)
    Eq(SoakedLayers(), soakedPaper, "another dive restores full soaking")
    submerged = false
    WorldTick(1)
    Tick(85)
    Check(math.abs(SoakedLayers() - afterFirstExit) < .02, "leaving again starts a fresh drying period")
    Tick(95)
    Eq(SoakedLayers(), 0, "the live soaking is dry when the second 180-second period ends")

    sheltered, liveType, liveIntensity = false, types.Rain, .55
    WorldTick(1)
    Tick(120)
    local rainAtFull = Finished("rain")[1].alpha
    Check(rainAtFull > .8, "rain can keep the paper wet after immersion has ended")
    local rainGutter = PageWeatherLayers("rain")
    Check(rainGutter[1].alpha > 0, "ongoing rain collects in the fold")
    swimming = true
    submerged = true
    WorldTick(1)
    for _ = 1, 6 do WorldTick(1) end
    Tick(.5)
    Eq(Finished("rain")[1].alpha, 0, "the saturated finish prevents double-darkening from rain")
    for _, stripe in ipairs(PageWeatherLayers("rain")) do
        Eq(stripe.alpha, 0, "the immersion pockets take over the rain reflections")
    end
    swimming, submerged = false, false
    WorldTick(1)
    Tick(180)
    Eq(SoakedLayers(), 0, "rain does not extend the immersion timer")
    Eq(Finished("rain")[1].alpha, rainAtFull, "ongoing rain keeps its own exposure during the swim")
    for i, stripe in ipairs(PageWeatherLayers("rain")) do
        Eq(stripe.alpha, rainGutter[i].alpha, "rain reflections return as the immersion pockets clear")
    end
    ns.UI.CloseJournal()

    Section("immersion checkpoint restores elapsed drying after reload")
    local exitWall = 1789680700
    mock.Reset()
    mock.monotonic, mock.now = 200, exitWall + 75
    AdventurersDiaryCharDB = { immersion = { wetness = 1, exited = exitWall } }
    ns = T.Boot()
    mock.fire("PLAYER_ENTERING_WORLD")
    ns.UI.ShowJournal()
    panel, driver = ns.UI.JournalFrame(), ns.UI.JournalFrame().book.atmosphere
    paper, film, pools = SoakedLayers()
    Check(paper > 0 and paper < soakedPaper and film == 0 and pools > 0, "reload restores the remaining pools and paper without restarting runoff")
    for _, track in ipairs(Runoff()) do Eq(track:IsVisible(), false, "aged checkpoints do not replay outgoing water") end
    Tick(105)
    Eq(SoakedLayers(), 0, "the restored effect expires at the original wall-clock deadline")
    mock.fire("PLAYER_LOGOUT")
    Eq(AdventurersDiaryCharDB.immersion, nil, "expired checkpoints clear from this character's saved data")
    ns.UI.CloseJournal()

    mock.Reset()
    mock.monotonic, mock.now = 200, exitWall + 86400
    AdventurersDiaryCharDB = { immersion = { wetness = 1, exited = exitWall } }
    ns = T.Boot()
    Eq(AdventurersDiaryCharDB.immersion, nil, "logging back in after the deadline keeps the diary dry")
    IsSwimming, IsSubmerged = oldSwimming, oldSubmerged
end
CheckImmersion()
