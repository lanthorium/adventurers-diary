-- SPDX-License-Identifier: GPL-3.0-or-later
-- The local prepared pack transforms these exact Forever client tiles.
local _, ns = ...
local files = {}
for file = 8061676, 8061716 do files[file] = true end -- Duskwood
for file = 8068388, 8068418 do files[file] = true end -- Wetlands
for file = 8023297, 8023308 do files[file] = true end -- Eastern Kingdoms
for file = 8025428, 8025439 do files[file] = true end -- Azeroth
for file = 8067822, 8067833 do files[file] = true end -- Westfall base
for _, file in ipairs({ 8067794, 8067795, 8067796, 8067800, 8067801, 8067802, 8067803, 8067804,
    8067807, 8067810, 8067815, 8067816, 8067817, 8067818, 8067819, 8067820, 8067821 }) do
    files[file] = true -- Westfall explored overlays
end
ns.UI.Cartography.OutingMaterials = { revision = "2026-11-29.1", client = "1.60.1.71139", files = files }
