local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local Journey, Diary = ns.Journey, ns.UI.YourDiary
local place = "Reedwater Pool"
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", place
mock.position, mock.world = { x = 0.6, y = 0.7 }, { x = 3000, y = 2333 }

local outdoors, submerged, swimming, rainfall = true, false, false, 0
_G.IsIndoors = function() if outdoors ~= nil then return not outdoors end end
_G.IsSwimming = function() return swimming end
_G.IsSubmerged = function() return submerged end
Enum.WeatherType = { Clear = 0, Rain = 1 }
C_Weather = { GetCurrentWeather = function() return { type = Enum.WeatherType.Rain, intensity = rainfall } end }

local function Tick(seconds)
    mock.now = mock.now + seconds
    ns._test.JourneyTick()
end

mock.fire("PLAYER_ENTERING_WORLD")
Tick(0)
local function History() return Journey.List(Journey.Mine(), "outingAtmosphere") end

T.Section("the outing retains a downpour that overlapped a recorded milestone")
rainfall = .9
local began = mock.now + 5
Tick(5)
Tick(5)
Tick(5)
local reached = mock.now + 5
mock.now = reached
mock.fire("PLAYER_LEVEL_UP", 11)
Tick(0)
Tick(5)
rainfall = 0
Tick(5)
Tick(5)
local records = History()
Eq(#records, 1, "one sustained outdoor downpour is retained")
Eq(records[1].observedSince, began, "keep when the fresh observations began")
Eq(records[1].t, reached + 5, "end at the last observation rather than the next dry sample")
Eq(records[1].subZone, place, "preserve the actual place")
Check(ns.History.RefFor(ns.ownGUID, records[1]), "the condition has a durable reference")

local showPopup = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = showPopup(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local function Copy(at)
    ns.UI.ShowJournal(nil, "journey")
    Check(Diary.OpenOutingAt(at), "open the observed outing")
    local page = ns.UI.JourneyPage()
    local item = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    item.action()
    local copied = mock.popups[#mock.popups].EditBox.text
    ns.UI.CloseJournal()
    return copied
end

local copied = Copy(reached)
Check(copied:find("I reached level 11", 1, true), "Copy retains the meaningful action")
local _, mentions = copied:gsub("downpour", "")
Eq(mentions, 1, "Copy tells the old downpour once after the sky clears")

T.Section("unknown gaps and ordinary swimming do not qualify")
rainfall = 1
outdoors = false
for _ = 1, 6 do Tick(5) end
outdoors = nil
for _ = 1, 6 do Tick(5) end
outdoors = true
Tick(5)
Tick(20)
Tick(5)
rainfall = mock.secret(1)
for _ = 1, 6 do Tick(5) end
rainfall = 0
Tick(5)
swimming = true
for _ = 1, 6 do Tick(5) end
Eq(#History(), 1, "shelter, separated samples and surface swimming add no claims")

T.Section("confirmed submersion stays contextual")
mock.now = mock.now + 86400
submerged = true
local diveAt = mock.now + 5
for _ = 1, 5 do Tick(5) end
submerged, swimming = false, false
Tick(5)
Tick(5)
records = History()
Eq(#records, 2, "one continuous observation below the surface is retained")
Eq(records[2].observedSince, diveAt, "the start comes from a readable submerged sample")
Check(not Copy(diveAt):find("underwater", 1, true), "atmosphere alone stays out of the main account")

T.Section("another place cannot borrow a nearby observation")
mock.now = mock.now + 86400
submerged = true
for _ = 1, 4 do Tick(5) end
mock.subZone = "Farbank"
Tick(5)
local otherPlace = mock.now
mock.fire("PLAYER_LEVEL_UP", 12)
submerged = false
Tick(5)
Tick(5)
local otherCopy = Copy(otherPlace)
Check(otherCopy:find("I reached level 12", 1, true), "the other place still tells the milestone")
Check(not otherCopy:find("underwater", 1, true), "same map and nearby time are insufficient")

T.Section("the dated outing can set a recorded deed underwater")
mock.now = mock.now + 86400
submerged = true
for _ = 1, 4 do Tick(5) end
local underwaterDeed = mock.now
mock.fire("PLAYER_LEVEL_UP", 13)
submerged = false
Tick(5)
Tick(5)
local diveCopy = Copy(underwaterDeed)
Check(diveCopy:find("I reached level 13", 1, true), "the underwater location still tells the milestone")
Check(diveCopy:find("I spent some time underwater.", 1, true), "Copy includes the observed dive")

StaticPopup_Show = showPopup
