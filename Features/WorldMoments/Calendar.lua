-- A snapshot of named public holidays listed when the player marks a moment.
-- Both boundaries use the game's calendar clock. Nothing is scheduled here.
local _, ns = ...
local WorldMoments, Plain = ns.WorldMoments, ns.Plain

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return Plain(value) end
end

local function Integer(value, low, high)
    value = Plain(value)
    if type(value) == "number" and value >= low and value <= high and value % 1 == 0 then return value end
end

local function Month(date)
    if type(date) ~= "table" then return end
    local year, month = Integer(date.year, 1, 9999), Integer(date.month, 1, 12)
    if year and month then return year * 12 + month end
end

local function Stamp(date, month)
    if not month then return end
    local day = Integer(date.monthDay, 1, 31)
    local hour, minute = Integer(date.hour, 0, 23), Integer(date.minute, 0, 59)
    if day and hour and minute then return ((month * 32 + day) * 24 + hour) * 60 + minute end
end

local function Holidays()
    local calendar, clock = C_Calendar, C_DateAndTime
    if not (calendar and clock) then return end
    local now = Read(clock.GetCurrentCalendarTime)
    local month = Month(now)
    local stamp = Stamp(now, month)
    local displayed = Month(Read(calendar.GetMonthInfo, 0))
    if not (stamp and displayed) then return end
    local offset, day = month - displayed, Plain(now.monthDay)
    local count = Integer(Read(calendar.GetNumDayEvents, offset, day), 1, 128)
    if not count then return end
    local names, seen = {}, {}
    for i = 1, count do
        local event = Read(calendar.GetDayEvent, offset, day, i)
        if type(event) == "table" and Plain(event.calendarType) == "HOLIDAY" then
            local holiday = Read(calendar.GetHolidayInfo, offset, day, i)
            local first = type(holiday) == "table" and Plain(holiday.startTime) or Plain(event.startTime)
            local last = type(holiday) == "table" and Plain(holiday.endTime) or Plain(event.endTime)
            local startAt, endAt = Stamp(first, Month(first)), Stamp(last, Month(last))
            -- The calendar grid can use a global string key or a native
            -- custom title. The holiday pane supplies the localized name.
            local title = type(holiday) == "table" and Plain(holiday.name)
            if not title and Plain(event.isCustomTitle) == true then title = Plain(event.title) end
            if startAt and endAt and startAt <= stamp and stamp < endAt
                and type(title) == "string" and #title <= 160 and not title:find("[%c|]") then
                title = ns.Diary.Clean(title, 160)
                if title and not seen[title] then
                    names[#names + 1], seen[title] = title, true
                end
            end
        end
    end
    if #names > 0 then table.sort(names); return names end
end

local requested
ns.On("SD_WORLD_SETTLED", function()
    if not requested and WorldMoments.Live(true) and type(C_Calendar) == "table" then
        requested = true
        Read(C_Calendar.OpenCalendar)
    end
end)

ns.On("SD_MARK_MOMENT_CONTEXT", function(_, journey, marker)
    if WorldMoments.Live(true) == journey then marker.calendarHolidays = Holidays() end
end)
