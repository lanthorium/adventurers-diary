-- Fresh Ink has its own preferences, independent of reunion cards.
local _, ns = ...
local UI, L = ns.UI, ns.L
local Settings = UI.Settings
local Kit, Style = Settings.Kit, ns.Style

local function Build(pane, column)
    local page = Settings.page
    page.memorableEntries = Kit.Switch(column, L["Show memorable-entry slips"], "memorableEntries")
    page.memorableMotion = Kit.Switch(column, L["Animate paper and ink"], "memorableMotion")
    page.memorableSound = Kit.Switch(column, L["Writing sound"], "memorableSound")
    page.memorableReadTime = Kit.Number(column, L["Reading time"], L["sec"], "memorableReadTime", 7, 12)
    column:Hint(L["Raid slips can appear after you leave the instance."])
    page.memorablePreview = Style.Link(pane, Style.FONT.body, function()
        if not UI.MemorableQueue.Preview() then
            ns.Print(L["The preview needs a clear notification spot and a quiet moment."])
        end
    end)
    page.memorablePreview:SetText(L["Preview slip"])
    column:Place(page.memorablePreview, 22)
end

Settings.RegisterSection("memorable", {
    order = 27,
    label = L["Memorable entries"],
    parent = "interface",
    build = Build,
})
