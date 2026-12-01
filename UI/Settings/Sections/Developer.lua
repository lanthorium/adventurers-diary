-- Developer previews for the open diary.
local _, ns = ...
local L = ns.L
local Settings = ns.UI.Settings

local function BuildDeveloper(_, column)
    local page = Settings.page
    local weather = page:GetParent().atmosphere
    local function Choices()
        local choices = {
            { key = "live", label = L["Live weather"] },
            { key = "rain", label = L["Rain"] },
            { key = "downpour", label = L["Heavy rain"] },
            { key = "swim", label = L["Surface swim"] },
            { key = "dive", label = L["After a dive"] },
            { key = "snow", label = L["Snow"] },
            { key = "frost", label = L["Frost"] },
            { key = "sandstorm", label = L["Sandstorm"] },
            { key = "miscellaneous", label = L["Haze"] },
        }
        if weather:Preview() ~= "live" then
            choices[#choices + 1] = { key = "fade", label = L["Fade out"] }
        end
        return choices
    end
    local row = column:Choice(L["Weather preview"], Choices, function() return weather:Preview() end, function(mode)
        weather:SetPreview(mode)
        Settings.Refresh()
    end, L["Weather preview"])
    local refresh = row.Refresh
    function row:Refresh()
        refresh(self)
        self:SetAvailable(weather:CanPreview())
    end
    page.controls[#page.controls + 1] = row
    page.weatherPreview = row
    ns.On("SD_PAPER_CHANGED", function() row:Refresh() end)
    column:Hint(L["Choose an effect, then Fade out to watch it clear. Paper Texture Intensity must be above 0."])

    local speeds = {}
    for _, rate in ipairs({ 0.5, 1, 2, 4, 8 }) do
        local label = ns.UI.Format.Decimal(rate, rate < 1 and 1 or 0) .. "×"
        speeds[#speeds + 1] = { key = rate, label = label }
    end
    page.weatherPreviewSpeed = column:Choice(L["Weather preview speed"], speeds,
        function() return weather:PreviewSpeed() end, function(rate)
            weather:SetPreviewSpeed(rate)
            Settings.Refresh()
        end, L["Weather preview speed"])
    page.controls[#page.controls + 1] = page.weatherPreviewSpeed
end

Settings.RegisterSection("developer", { order = 27, label = L["Developer"], parent = "interface",
    build = BuildDeveloper })
