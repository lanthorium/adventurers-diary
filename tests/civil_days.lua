local T = ...
local Eq = T.Eq
local ns = T.Boot(true)
local originalDate, originalTime = date, time

T.Section("civil midnight and the 05:00 diary boundary through Prague clock changes")
-- Fixed UTC timestamps make the test independent of the test host's time zone.
local function Transition(month, day, midnight, nextMidnight, offsetBefore, offsetAfter)
    local clockChange = midnight + (offsetBefore == 3600 and 7200 or 10800)
    local previousMidnight = midnight - ns.DAY
    _G.date = function(format, at)
        local utcOffset = at < clockChange and offsetBefore or offsetAfter
        return os.date("!" .. format, at + utcOffset)
    end
    _G.time = function(fields)
        local start = ({ [day - 1] = previousMidnight, [day] = midnight, [day + 1] = nextMidnight,
            [day + 2] = nextMidnight + ns.DAY })[fields.day]
        assert(fields.year == 2026 and fields.month == month and start and fields.hour == 0)
        assert(fields.isdst == nil, "the ISO date must choose its own UTC offset")
        return start
    end
    Eq(ns.DayStart(clockChange - 1), midnight, "the last second before the transition starts on this civil day")
    Eq(ns.DayStart(clockChange), midnight, "the first second after the transition starts on the same civil day")
    Eq(ns.DayStart(nextMidnight - 1), midnight, "the final hour remains in this calendar date")
    Eq(ns.DayStart(nextMidnight), nextMidnight, "the next civil day starts on its actual midnight")
    local boundary = clockChange + (offsetAfter == 7200 and 7200 or 10800)
    Eq(ns.JourneyRecap.SittingDay(boundary - 1), previousMidnight, "04:59:59 still belongs to yesterday's diary")
    Eq(ns.JourneyRecap.SittingDay(boundary), midnight, "05:00 opens today's diary")
    local seen = T.F.FRIEND.guid
    ns.history.sightings[seen] = { { time = nextMidnight - 1 }, { time = nextMidnight } }
    local days = ns.Sightings.Days()
    Eq(days[1].start, nextMidnight, "sightings on the new date appear under the next midnight")
    Eq(days[2].start, midnight, "sightings retain the preceding civil date")
    Eq(ns.Sightings.OnDay(midnight)[1].last, nextMidnight - 1, "the nearby list clips to the true end of the day")

    local record = ns.Characters.Observe(seen, { first = "Mira", time = clockChange })
    local oldMidnight = midnight + offsetBefore - offsetAfter
    record.sightingSummary = { days = 1, count = 1, first = clockChange, last = clockChange, lastDay = oldMidnight }
    Eq(ns.Sightings.Summary(seen).days, 2, "the saved calendar count does not count the transition day twice")
end

Transition(3, 29, 1774738800, 1774821600, 3600, 7200)
Transition(10, 25, 1792879200, 1792969200, 7200, 3600)
_G.date, _G.time = originalDate, originalTime
