local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local ns = T.Boot()
local Pad, U = ns.UI.Pad, ns.UI.Cartography
local pack = ns.Cartography.Packs.ordered[1]
C_AddOns = setmetatable({}, { __index = C_AddOns })
local metadata = C_AddOns.GetAddOnMetadata
C_AddOns.GetAddOnMetadata = function(name, key)
    if name == ns.addonName and key == "X-Cartography-Revision" then return pack.revision end
    return metadata(name, key)
end

local guid = "Player-0000-0000DADA"
ns.Characters.Observe(guid, { first = "Roadwalker" })
ns.Diary.Add(guid, { source = "test" })
ns.Characters.Get(guid).heat = { [1412] = { [1000] = 6 } }
ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SelectPerson(guid)
local book = ns.UI.JournalFrame()
local profile = ns.UI.Journal.journal.profile

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local function Press(key)
    local scope = assert(Pad.Top())
    local catcher = Pad.Catcher(scope.host())
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end

Section("clickable Cartography previews are reachable by controller")
ns.UI.ShowSettings("cartography")
local pane = ns.UI.SettingsPage().panes.cartography
local sharedCrop, samples = nil, 0
for _, region in ipairs(mock.frames) do
    local parent = region:GetParent()
    local file = region:GetTexture()
    if region.frameType == "Texture" and region:IsShown() and parent and parent:GetParent() == pane
        and (file == pack.assets.original.path or file == pack.assets.draft.path)
        and parent:GetText() ~= U.StyleName("auto") then
        local uv = table.concat(region.recorded.calls.SetTexCoord, ":", 1, 4)
        Check(region.recorded.calls.SetTexCoord[1] > 0.2, "the prepared previews zoom past the western border")
        Eq(uv, sharedCrop or uv, "all three style samples use the same prepared map crop")
        sharedCrop = uv
        samples = samples + 1
    end
end
Eq(samples, 3, "all three named styles draw a close-up with prepared art")
local settings = Pad.Scope("settings")
Check(settings.focus:Focus("nav:cartography", "nav"), "focus reaches Cartography")
Press("PAD1")
for _, id in ipairs({ "auto", "ivory", "blocks", "finish" }) do
    local item = settings.focus:Current()
    Eq(item.frame:GetText(), U.StyleName(id), "D-pad reaches the " .. id .. " preview")
    local red, green, blue = item.frame.label:GetTextColor()
    Press("PAD1")
    local nextRed, nextGreen, nextBlue = item.frame.label:GetTextColor()
    Check(red == nextRed and green == nextGreen and blue == nextBlue, "selecting preserves the focus colour")
    Eq(ns.Cartography.Store.Preferred(), id, "A saves the focused style")
    Eq(Pad.Top().key, "settings", "A keeps the picker open")
    if id ~= "finish" then Press("PADDDOWN") end
end
Press("PAD2")
Eq(settings.focus:Current().key, "nav:cartography", "B returns to the settings sections")
ns.UI.SetJournalView("people")

Section("the People map menu still offers artwork approval by controller")
local people = Pad.Scope("people")
Check(people.focus:Focus("tab:map", "tabs"), "focus reaches the map tab")
Press("PAD1")
local mapItem
for _, item in ipairs(people.focus.groups.sheet.items) do
    if item.frame == profile.map.mapButton then mapItem = item end
end
Check(mapItem, "focus reaches the map-name menu")
people.focus:Set(mapItem)
Press("PAD1")
Eq(Pad.Top().key, "menu", "the only menu opened is the diary's pad menu")
Eq(mock.contextMenu, nil, "Blizzard menu was not opened")
local menu = Pad.Top().focus
for _, item in ipairs(menu.groups.menu.items) do
    if item.element.text == "Review map artwork" then menu:Set(item); break end
end
Eq(menu:Current().element.text, "Review map artwork", "the review action is focusable")
Press("PAD1")
Eq(Pad.Top().key, "cartographyReview", "review owns the controller")

local review = U.Review.view
local scope = Pad.Top()
local seen = {}
for _ = 1, #scope.focus.groups.review.items do
    seen[scope.focus:Current().frame] = true
    Press("PADDDOWN")
end
for _, button in pairs(review.tabs) do Check(seen[button], "each review tab is reachable") end
Check(not seen[review.approve] and not seen[review.forget], "unavailable approval actions cannot be focused")
Eq(ns.Cartography.Store.Preferred(), "finish", "artwork approval leaves the saved style alone")
Press("PAD2")
Check(not review:IsShown(), "B puts the review away")
Check(book:IsShown() and profile.map:IsShown(), "B returns to the open People map")
Eq(people.focus:Current().frame, profile.map.mapButton, "B restores the map-name focus")

review:Show()
Pad.Refresh()
Check(Pad.Top().key ~= "cartographyReview", "showing a review outside a player action does not take the pad")
review:Hide()
