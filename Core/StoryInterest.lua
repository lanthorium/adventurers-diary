local _, ns = ...
local Interest = { main = 50 }
ns.StoryInterest = Interest

local OUTCOME = { success = true, failure = true, died = true, survived = true }
local RARE = { rare = true, rareelite = true, worldboss = true }

-- A tag is the reader's preference for which confirmed deeds to remember.
-- Producers assign the deed only after establishing the person's part in it.
function Interest.RelationshipBonus(guid, deed)
    if not (guid and deed) then return 0 end
    local friend, helper, foe, avoid
    local entry = ns.Diary.Get(guid)
    for _, tag in ipairs(entry and entry.tags or {}) do
        if tag == "friend" then friend = true
        elseif tag == "helper" then helper = true
        elseif tag == "foe" then foe = true
        elseif tag == "avoid" then avoid = true end
    end
    local warm, wary = friend or helper, foe or avoid
    if warm and wary then return 0 end
    if deed == "aid" and warm then return helper and 14 or 8 end
    if deed == "shared" and friend then return 8 end
    if deed == "harm" and wary then return 14 end
    if deed == "opposition" and foe then return 8 end
    return 0
end

local function Source(value)
    if type(value) ~= "table" then return end
    return type(value.rec) == "table" and value.rec or type(value.row) == "table" and value.row or value
end

local function Novel(rec)
    return rec.first == true or rec.firstArrival == true or rec.firstBeast == true
        or RARE[rec.rank] or (type(rec.itemID) == "number" and type(rec.quality) == "number" and rec.quality >= 3)
end

-- Producers know which outcomes are consequential in their own domain.
-- Their priority is the starting point. Each kind of evidence can add
-- weight once, so a long event list cannot outscore a single decisive act.
function Interest.Score(beat, person)
    local outcome = beat.questProgress ~= nil or OUTCOME[beat.outcome]
    local personal = type(beat.actors) == "table" and next(beat.actors) ~= nil
        or (beat.person ~= nil and beat.thread ~= nil)
    local continuing = beat.previous ~= nil or beat.relatedAt ~= nil or beat.earlier ~= nil
    local authored, novel = beat.authored == true, false
    local function Read(value)
        local rec = Source(value)
        if not rec then return end
        local original = rec.customOf or rec
        local edit = original.custom
        authored = authored or rec.inserted == true
            or (type(edit) == "table" and type(edit.description) == "string" and edit.description ~= "")
        novel = novel or Novel(original)
        outcome = outcome or OUTCOME[original.outcome] or OUTCOME[original.result]
            or original.recovered == true or original.retreated == true
    end
    Read(beat.source)
    for _, rec in ipairs(beat.records or {}) do Read(rec) end
    local score = beat.priority or 0
    if outcome then score = score + 6 end
    if personal then score = score + 5 end
    if novel then score = score + 4 end
    if continuing then score = score + 3 end
    if Interest.Automatic(beat) then
        score = score + Interest.RelationshipBonus(person or beat.person, beat.relationshipDeed)
    end
    if authored then score = math.max(score, 85) end
    return score, authored
end

-- The evidence contract still decides whether a beat is suitable for an
-- automatic story. Explicit story choices are handled by the reader.
function Interest.Automatic(beat)
    return beat.automatic ~= false and not beat.contextOnly and not beat.detailsOnly
end
