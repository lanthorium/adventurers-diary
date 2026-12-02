-- Rare kills go to the group session when that session can account for
-- them. An independently credited kill also belongs in the player's
-- outing when no shared session accounts for it.
--
--   Kind.lua     this header, and the feature's namespace
--   Capture.lua  PARTY_KILL, and the unit still on the corpse that says
--                what kind of creature it was
--
-- Its own names are on ns.Rares, made here, the first of its files the TOC
-- loads. No Dev.lua: Tester's rares are fields of Tester's sessions, which
-- Dev/TestData.lua writes whole, as it does the sessions' deaths.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - the session's rares (Sessions.Rare: participant.rares, MAX_RARES;
--     Core/Sessions.lua), which Capture.lua writes through, as Deaths
--     writes the session's deaths;
--   - the timeline's activity "rare" (Core/Timeline.lua's RANK, an
--     episode's rare items) and its words and icon ("killed Humar the
--     Pridelord"; UI/Words/Timeline.lua), keyed by activity, not by kind;
--   - the "rare" art (UI/Style/Art.lua);
--   - /sd sessions' count of a session's rares (Dev/Diagnostics.lua).

local addonName, ns = ...

local Rares = {}
ns.Rares = Rares

local Journey = ns.Journey
Journey.RegisterList("ownRares", { cap = 200 })

function Rares.Add(j, name, npcID, kind, at, where)
    return Journey.Append(j, "ownRares", { name = name, npcID = npcID, kind = kind, t = at,
        subZone = where and where.subZone, zone = where and where.zone }, where)
end

ns.JourneyRecap.RegisterMoment("own-rare", { order = 73, list = "ownRares", readingOnly = true,
    excerpt = function(rare) return "rare", rare.name end,
    searchTerms = function(rare, add) add(rare.name) end })
