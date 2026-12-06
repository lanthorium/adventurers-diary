-- Settings: Recording, the first section (UI/Settings/Page.lua lists them;
-- its controls are UI/Settings/Kit.lua's): your own route, chat,
-- sightings and auto-add.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Style = ns.Style
local SettingsUI = ns.UI.Settings
local Kit = SettingsUI.Kit
local Switch, Number, Choice, DependsOn, Saved = Kit.Switch, Kit.Number, Kit.Choice, Kit.DependsOn, Kit.Saved
local INDENT = Kit.INDENT

local MAX_CHAT_LINES = 5000  -- above it, "No maximum" says it better

local function RuleChoices(amounts, text)
    local choices = {}
    for _, amount in ipairs(amounts) do
        choices[#choices + 1] = { key = amount, label = amount == 0 and L["Off"] or Fmt(text, amount) }
    end
    return choices
end

local function BuildRecording(pane, c)
    local page = SettingsUI.page

    -- JRN-17: the timer starts and stops at once.
    c:Heading(L["Your Diary"])
    page.keepRoute = Switch(c, L["Keep my own route"], "keepRoute", nil,
        function(on) ns.JourneyCapture.SetEnabled(on) end,
        L["Data needed for the 'Your Diary' Page: Where you go and what you do."])
    c:Heading(L["Sharing"])
    page.shareWithPlayers = Switch(c, L["Share with other players"], "shareWithPlayers", nil, nil,
        L["Turn this off to stop sending and receiving quest progress and item stories. Applies to every character."])
    page.sharePartyQuestHandIns = Switch(c, L["Share quest hand-ins with party members"], "sharePartyQuestHandIns", INDENT, nil,
        L["Exchange quest hand-ins with party members who also have sharing on, even with route recording off. Applies to every character."])
    DependsOn(page.sharePartyQuestHandIns, "shareWithPlayers")
    page.sharePartyQuestObjectives = Switch(c, L["Share when I finish a quest’s objectives"], "sharePartyQuestObjectives", INDENT, nil,
        L["Exchange objective completions with nearby party members in the open world. Both players need this setting and “Keep my own route” turned on."])
    DependsOn(page.sharePartyQuestObjectives, function()
        return Saved().shareWithPlayers and Saved().keepRoute
    end)
    page.shareTradeItemStories = Switch(c, L["Share item stories when trading"], "shareTradeItemStories", INDENT, nil,
        L["Exchange the histories of distinctive items when both traders have this on. Applies to every character."])
    DependsOn(page.shareTradeItemStories, "shareWithPlayers")
    page.shareTradeItemHistoryOnward = Switch(c, L["Let later owners pass on my part of an item’s story"],
        "shareTradeItemHistoryOnward", 2 * INDENT, nil,
        L["Give later owners permission to pass on your part of the story, even while you’re offline. This choice applies when you share a story. Turning it off leaves permissions you already gave in place. Applies to every character."])
    DependsOn(page.shareTradeItemHistoryOnward, function()
        return Saved().shareWithPlayers and Saved().shareTradeItemStories
    end)

    c:Heading(L["Chat"])
    -- INT-4 asks for the hint to be said in the settings.
    page.storeChat = Switch(c, L["Keep whisper, /say and party text"], "storeChat", nil, nil,
        L["some text in dungeons cannot be accessed, fyi."])

    -- A lower limit applies now, to everyone's chat.
    page.chatLines = Number(c, L["Maximum chat lines kept per person"], L["lines"], "chatLines",
        1, MAX_CHAT_LINES, function() ns.Interactions.TrimChat() end)
    DependsOn(page.chatLines, function() return Saved().storeChat and not Saved().chatUnlimited end)
    page.chatUnlimited = Switch(c, L["Unlimited"], "chatUnlimited", INDENT,
        function(on) if not on then ns.Interactions.TrimChat() end end)
    DependsOn(page.chatUnlimited, "storeChat")
    c:Hint(L["Lines can still be lost if they exceed file size limits."])

    -- SIG-1 and SIG-5, through the same calls as /sd sightings on|off (Dev/)
    -- and /sd sightings city, so they take effect at once.
    c:Heading(L["Sightings"])
    local Capture = ns.SightingCapture
    page.detectSightings = Switch(c, L["Notice nearby players"], "detectSightings", nil,
        function(on) Capture.SetEnabled(on) end,
        L["Nameplates help the diary see nearby players. In battlegrounds, only direct sightings count."])

    -- The cities on SIG-5's list, two to a line. Saved, a city on means it
    -- pauses there; ticked here means it notices people there, so that a
    -- tick never stands for something that is not being recorded. The list
    -- is the one saved when the page was built; a city added by command
    -- shows after a reload.
    c:Hint(L["Enable sightings in cities - performance warning:"], INDENT)
    local cities = Capture.Cities()
    for _, city in ipairs(cities) do
        city.name = ns.CityName(city.key) or Fmt(L["map %s"], city.key)
    end
    table.sort(cities, function(a, b) return a.name < b.name end)

    local half = (c.width - INDENT) / 2
    page.cities = {}
    local function CityBox(city)
        local box = Style.Checkbox(c.parent, half - 8, city.name,
            function() return Saved().cities[city.key] ~= true end,
            function(on) Capture.SetCity(city.key, not on) end)
        DependsOn(box, "detectSightings")
        page.controls[#page.controls + 1] = box
        page.cities[city.key] = box
        return box
    end
    for i = 1, #cities, 2 do
        local left = CityBox(cities[i])
        local right = cities[i + 1] and CityBox(cities[i + 1])
        local height = math.max(left.height, right and right.height or 0)
        if right then
            local top = c.y
            c:Place(right, height, INDENT + half, 4)
            c.y = top
        end
        c:Place(left, height, INDENT, 4)
    end

    c:Heading(L["People"])
    page.autoAdd = Switch(c, L["Auto-Add Players"], "autoAdd", nil, function(on) ns.UI.AutoAdd.Offer(on) end,
        L["People you remove from the diary stay out."])
    page.autoAddGroupMinutes = Choice(c, L["Group members"], "autoAddGroupMinutes",
        RuleChoices(ns.AutoAdd.GROUP_MINUTES, L["%d minutes together"]), nil, L["Group members"])
    DependsOn(page.autoAddGroupMinutes, "autoAdd")
    c:Hint(L["The group must stay together without a break. This rule pauses in battlegrounds."])
    page.autoAddTradeCount = Choice(c, L["Trade partners"], "autoAddTradeCount",
        RuleChoices(ns.AutoAdd.TRADE_COUNTS, L["%d completed trades"]), nil, L["Trade partners"])
    DependsOn(page.autoAddTradeCount, "autoAdd")
    page.autoAddSightings = Switch(c, L["People seen nearby three times"], "autoAddSightings", nil,
        function(on) ns.UI.AutoAdd.Offer(on and Saved().autoAdd) end)
    DependsOn(page.autoAddSightings, "autoAdd")
    c:Hint(Fmt(L["Sightings count only while “%s” is on."], L["Notice nearby players"]))
end

SettingsUI.RegisterSection("recording", { order = 10, label = L["Recording"],
    build = BuildRecording, scroll = true })
