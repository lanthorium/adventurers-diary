local _, ns = ...
local L, WorldMoments = ns.L, ns.WorldMoments

-- These are quest IDs, independent of the calendar. Receipt of an own hand-in
-- establishes a completed quest even when the occasion has no current schedule.
-- The seasonal rows come from the Forever 71139 quest data. The city procession
-- and Riverglades ring use the Forever quest variants.
local groups = {
    darkmoon = { 7881, 7894, 7905, 7926, 8222, 8223 },
    winterVeil = { 6961, 6962, 6963, 6964, 6983, 6984, 7021, 7022, 7023, 7024, 7025,
        7042, 7043, 7045, 7061, 7062, 7063, 8746, 8762 },
    lunarFestival = { 8862, 8863, 8864, 8865, 8866, 8867, 8868, 8870, 8871, 8872,
        8873, 8874, 8875, 8876, 8877, 8878, 8879, 8880, 8881, 8882, 8883 },
    newYearFireworks = { 8860, 8861 },
    loveIsInTheAir = { 8897, 8898, 8899, 8900, 8901, 8902, 8903, 8904, 8979, 8980, 8981, 8982, 8983,
        8984, 8993, 9024, 9025, 9026, 9027, 9028 },
    childrensWeek = { 171, 172, 1468, 5502 },
    midsummer = { 9319, 9322, 9323, 9324, 9325, 9326, 9330, 9331, 9332, 9339, 9365, 9367, 9368, 9386, 9388, 9389 },
    harvestFestival = { 8149, 8150 },
    hallowsEnd = { 1657, 1658, 8311, 8312 },
    gurubashi = { 7838, 7908 },
    masquerade = { 6403, 99435 },
    darrowshire = { 5721 },
    bloodmaster = { 94668, 94670, 94739, 94962, 94964, 94965, 95063 },
    warEffort = { 8492, 8517 },
    scourge = { 9085, 9153, 9265 },
    abyssalCouncil = { 8538 },
    plaguelandsTowers = { 9664, 9665 },
    silithyst = { 9419, 9422 },
}

WorldMoments.EventQuest = {}
for event, ids in pairs(groups) do
    for _, id in ipairs(ids) do WorldMoments.EventQuest[id] = event end
end

WorldMoments.EventNames = {
    darkmoon = L["Darkmoon Faire"],
    winterVeil = L["Feast of Winter Veil"],
    lunarFestival = L["Lunar Festival"],
    newYearFireworks = L["New Year fireworks"],
    loveIsInTheAir = L["Love is in the Air"],
    childrensWeek = L["Children’s Week"],
    midsummer = L["Midsummer Fire Festival"],
    harvestFestival = L["Harvest Festival"],
    hallowsEnd = L["Hallow’s End"],
    gurubashi = L["Gurubashi Arena chest contest"],
    masquerade = L["The Great Masquerade"],
    darrowshire = L["The Battle of Darrowshire"],
    bloodmaster = L["Bloodmaster’s Ring"],
    warEffort = L["Ahn’Qiraj War Effort"],
    scourge = L["Scourge Invasion"],
    abyssalCouncil = L["Abyssal Council"],
    plaguelandsTowers = L["Eastern Plaguelands towers"],
    silithyst = L["Silithyst"],
    stitches = L["Stitches"],
    elementalInvasions = L["Elemental Invasions"],
}

-- A mapped, deliberately observed creature supplies a sighting. The
-- location and creature do not establish when the wider event was enabled.
WorldMoments.EventCreatures = {
    [412] = { mapID = 1431, event = "stitches" },
    [14454] = { mapID = 1451, event = "elementalInvasions" }, -- The Windreaver, Silithus
    [14457] = { mapID = 1452, event = "elementalInvasions" }, -- Princess Tempestria, Winterspring
    [14461] = { mapID = 1449, event = "elementalInvasions" }, -- Baron Charr, Un'Goro Crater
    [14464] = { mapID = 1447, event = "elementalInvasions" }, -- Avalanchion, Azshara
}
