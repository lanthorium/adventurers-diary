-- Read the unfiltered owned GUIDs. The visible Pet Journal can exclude
-- owned pets, and the same species can have more than one owned copy.
local _, ns = ...
local list = ns.CompanionMilestones.list

local function PetID(value)
    local id = ns.Plain(value)
    if type(id) == "string" and id:match("^BattlePet%-%d+%-%x+$") then return id end
end

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Collection()
    local journal = C_PetJournal
    local owned = journal and Read(journal.GetOwnedPetIDs)
    if type(owned) ~= "table" then return end
    if #owned ~= 1 then return #owned end
    local id = PetID(owned[1])
    local pet = id and Read(journal.GetPetInfoTableByPetID, id)
    if type(pet) ~= "table" then return 1, id end
    local species = ns.Plain(pet.speciesID)
    local name = ns.Diary.Clean(ns.Plain(pet.name), 160)
    if type(species) == "number" and species > 0 and species % 1 == 0 and name then
        return 1, id, { speciesID = species, name = name }
    end
    return 1, id
end

ns.Milestones.WatchCollection("NEW_PET_ADDED", { list = list, id = PetID, read = Collection,
    recorded = function(journey) return #ns.Journey.List(journey, list) > 0 end,
    record = function(_, pet, at) return { t = at, speciesID = pet.speciesID, name = pet.name } end })
