local _, ns = ...
local YourDiary = ns.UI.YourDiary
local Arathi, K, L, Fmt, Style = ns.Arathi, YourDiary.MatchKit, ns.L, ns.Fmt, ns.Style
local Text = ns.UI.JourneyText

local BASE_NAMES = { L["Stables"], L["Blacksmith"], L["Lumber Mill"], L["Gold Mine"], L["Farm"] }
local STATE_NAMES = { [0] = L["Neutral"], L["Alliance holds"], L["Horde holds"], L["Alliance assault"], L["Horde assault"] }
local ALLIANCE, HORDE = { 0.18, 0.32, 0.58 }, { 0.61, 0.20, 0.15 }
local STATE_COLOURS = { [0] = Style.GRAPHITE, ALLIANCE, HORDE, ALLIANCE, HORDE }
local MAP = { x = 25, y = 112, w = 414, h = 172 }
local PER_PAGE = 6

local function BaseName(view, index)
    local base = view.bases[index]
    return base and (base.name or BASE_NAMES[index]) or L["Unknown base"]
end

local function StateName(state)
    return STATE_NAMES[state] or L["State unrecorded"]
end

local function Fit(fs, width)
    fs:SetWidth(width)
    fs:SetWordWrap(false)
    return fs
end

local function DrawBases(bg, view)
    local G, R, B = Style.GRAPHITE, MAP.x + MAP.w, MAP.y + MAP.h
    K.Stroke(bg, MAP.x, MAP.y, R, MAP.y, 1, G, Style.HAIRLINE)
    K.Stroke(bg, MAP.x, B, R, B, 1, G, Style.HAIRLINE)
    K.Stroke(bg, MAP.x, MAP.y, MAP.x, B, 1, G, Style.HAIRLINE)
    K.Stroke(bg, R, MAP.y, R, B, 1, G, Style.HAIRLINE)
    K.Words(bg, "arathiText", Style.FRIZ, 11, G, L["Map of the five bases"], MAP.x + 10, MAP.y + 13)
    for i, point in ipairs(Arathi.BASES) do
        local base = view.bases[i]
        local name, state = BaseName(view, i), StateName(base.state)
        local x, y = MAP.x + MAP.w * point.x, MAP.y + 11 + (MAP.h - 18) * point.y
        local colour = STATE_COLOURS[base.state] or G
        K.Stroke(bg, x - 4, y - 10, x + 4, y - 10, 7, colour, base.state and 1 or 0.5)
        local fs = Fit(K.Words(bg, "arathiText", Style.FRIZ, 14, Style.INK_STRONG, name, x, y + 3, "CENTER"), 102)
        Fit(K.Words(bg, "arathiText", Style.FRIZ, 11, colour, state, x, y + 17, "CENTER"), 106)
        local hit = K.Hit(bg, { x = x - 53, y = y - 15, w = 106, h = 40 }, function(self)
            K.Tip(self, name, { state, Fmt(L["Fights: %d"], base.fights), Fmt(L["Your deaths: %d"], base.deaths) })
        end)
        hit.pad = { kind = "base", key = "arathi:base:" .. i, words = fs }
    end
end

local function EventWords(view, event)
    local base = BaseName(view, event.base)
    if event.kind == "base" then
        return Fmt(L["%1$s (%2$s)"], base, StateName(event.state)), event.initial and L["Initial reading"] or nil
    elseif event.kind == "fight" then
        return Fmt(L["%1$s (%2$s)"], L["Fight"], base), Fmt(L["%d sec"], event.duration)
    end
    return Fmt(L["%1$s (%2$s)"], L["Death"], base), event.killer
end

local function DrawRecord(bg, match, view)
    local G, I = Style.GRAPHITE, Style.INK_STRONG
    local key = "arathi:" .. match.id
    local pages = math.max(1, math.ceil(#view.events / PER_PAGE))
    local page = math.min(bg.faces[key] or 1, pages)
    bg.faces[key] = page
    K.Words(bg, "arathiText", Style.FRIZ, 15, I, L["Match record"], MAP.x, 308)
    if pages > 1 then
        local function Turn(offset, words, x, control)
            local link = K.LinkWord(bg, words, x, 308, true, nil, function()
                bg.faces[key] = page + offset
                Style.PlaySound("pageTurn")
                ns.UI.RedrawJourneyPage()
            end)
            link.pad.kind, link.pad.key = "turn", control
            link.pad.prompt = { "PAD1", words, main = true }
        end
        K.Words(bg, "arathiText", Style.FRIZ, 11, G, ("%d / %d"):format(page, pages), 373, 308, "CENTER")
        if page > 1 then Turn(-1, L["Previous"], 310, "arathi:previous") end
        if page < pages then Turn(1, L["Next"], 424, "arathi:next") end
    end
    K.Stroke(bg, MAP.x, 322, MAP.x + MAP.w, 322, 1, G, Style.HAIRLINE)
    if #view.events == 0 then
        K.Words(bg, "arathiText", Style.FRIZ, 13, G, L["No match events recorded yet."], MAP.x, 344)
        return
    end
    for row = 1, PER_PAGE do
        local i = (page - 1) * PER_PAGE + row
        local event = view.events[i]
        if not event then break end
        local y = 338 + (row - 1) * 22
        local time = ("%d:%02d"):format(math.floor(event.t / 60), event.t % 60)
        local words, detail = EventWords(view, event)
        K.Words(bg, "arathiText", Style.FRIZ, 12, G, time, MAP.x + 36, y, "RIGHT")
        local fs = Fit(K.Words(bg, "arathiText", Style.FRIZ, 14, I, words, MAP.x + 47, y), detail and 232 or 364)
        if detail then
            Fit(K.Words(bg, "arathiText", Style.FRIZ, 11, G, detail, MAP.x + MAP.w - 3, y, "RIGHT"), 122)
        end
        local hit = K.Hit(bg, { x = MAP.x, y = y - 10, w = MAP.w, h = 20 }, function(self)
            K.Tip(self, words, { time, detail })
        end)
        hit.pad = { kind = "event", key = "arathi:event:" .. i, words = fs }
    end
end

function YourDiary.DrawArathi(_, match, back)
    local bg = K.Board()
    bg.board:Show()
    K.Begin(bg)
    bg.match, bg.session, bg.story = match, nil, nil
    local map = Text.MatchMap(match)
    local sub = match.state == "open" and not match.completeAt
        and Text.WithMatchPromotion(match, L["Match in progress"]) or Text.MatchSubtitle(match)
    local box, fs = K.Title(bg, map, { name = map, instanceID = match.map }, sub)
    K.Hit(bg, box, function(self) K.Tip(self, map, { sub }) end).pad = { kind = "title", key = "title", words = fs }
    local at = ns.MatchPage.MATCH.back
    if back then
        local link = K.LinkWord(bg, Text.MATCH.back, at.x, at.y, false, nil, function()
            Style.PlaySound("pageTurn")
            YourDiary.OpenMatches(back)
        end)
        link.pad.kind, link.pad.key = "back", "back"
    end
    local label = L["Scoreboard"]
    local w = K.Measure(bg, label, Style.FRIZ, K.LOOK.words.link)
    local link = K.LinkWord(bg, label, MAP.x + MAP.w - w, at.y, false, nil, function()
        Style.PlaySound("pageTurn")
        YourDiary.OpenMatchBoard(true)
    end)
    link.pad.kind, link.pad.key = "stub", "stub"
    local view = Arathi.View(match)
    DrawBases(bg, view)
    DrawRecord(bg, match, view)
    K.Finish(bg)
    return 0
end
