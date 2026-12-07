-- WoW opens SavedVariables by addon folder name. Only the migration-only
-- replacements may be loaded for their files, never the old recorder itself.
local _, ns = ...
local Legacy = { diary = "social_diary", archive = "social_diary_archive" }
ns.LegacyDiary = Legacy

function Legacy.Installed(name)
    return C_AddOns and C_AddOns.GetAddOnMetadata
        and C_AddOns.GetAddOnMetadata(name, "X-AdventurersDiary-Migration") == "1"
end

-- true: saves are readable; false: the installed bridge couldn't load;
-- nil: there is no migration bridge for this folder.
function Legacy.Load(name)
    if not Legacy.Installed(name) then return end
    local api = C_AddOns
    if not api.IsAddOnLoaded or not api.LoadAddOn then return false end
    if api.IsAddOnLoaded(name) then return true end
    local ok, loaded = pcall(api.LoadAddOn, name)
    return ok and loaded and api.IsAddOnLoaded(name) and true or false
end

function Legacy.Vacant(value)
    return value == nil or (type(value) == "table" and next(value) == nil)
end

local function CopySaved(value, seen)
    if type(value) ~= "table" then return value end
    if seen[value] then return seen[value] end
    local copy = {}
    seen[value] = copy
    for key, child in next, value do copy[key] = CopySaved(child, seen) end
    return copy
end
Legacy.CopySaved = CopySaved

function Legacy.Candidate(destination, source)
    if Legacy.Vacant(destination) and source ~= nil then return CopySaved(source, {}), true end
    return destination, false
end
