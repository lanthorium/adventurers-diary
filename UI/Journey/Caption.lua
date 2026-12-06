-- A plate glued in on Your Diary's right page (JRN-21, JRN-22): its
-- heading by hand (Heading), its words and margin written until they agree
-- (Plated, over the plate with its notes in a row where the caption is
-- short), and the open level's plates on the page their weights give
-- (DrawPlates, which tries FL's print tucked in first: F+L). The words are
-- UI/Journey/Text/Caption.lua's, the margin UI/Journey/Margin.lua's.
--
-- The module and its siblings: UI/Journey/Look.lua.

local addonName, ns = ...

local L = ns.L

local Style = ns.Style
local FONT = Style.FONT
local Text = ns.UI.JourneyText
local Plate = ns.UI.JourneyPlate
local YourDiary = ns.UI.YourDiary

local CAPTION = YourDiary.CAPTION
local ArtSize, Holds, PlatesOf = YourDiary.ArtSize, YourDiary.Holds, YourDiary.PlatesOf
local SheetOf, MomentsOf = YourDiary.SheetOf, YourDiary.MomentsOf
local PlateAt, Leader = YourDiary.PlateAt, YourDiary.Leader
local People, Named = YourDiary.People, YourDiary.Named
local NONE, MARGIN, MARGIN_ORDER = YourDiary.NONE, YourDiary.MARGIN, YourDiary.MARGIN_ORDER
local Mark, Undo, WriteMargin = YourDiary.Mark, YourDiary.Undo, YourDiary.WriteMargin

-- Captions with a full column below a print can give its place more room.
-- Captions tucked into a narrow column or over a print keep the sizes
-- already allowed for in those slots.
local ROOMY_HEADING = { width = 260, size = 18 }

-- Text at x, y of the right page (its top left), `width` wide and wrapped,
-- set flush to `align` (left by default); returns its height. `font` nil
-- keeps the font the string already has (a heading fitted by hand).
local function Write(text, font, words, x, y, width, align)
    local page = YourDiary.page
    if font then text:SetFontObject(font) end
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", page.right, "TOPLEFT", x, -y)
    text:SetWidth(width)
    text:SetJustifyH(align or "LEFT")
    text:SetText(words)
    return math.ceil(text:GetStringHeight() or 0)
end

-- A plate's heading by hand, "The Barrens, yesterday", in ink: on one line
-- at the first heading size that fits `width`. Where none does,
-- the zone alone (at the size that fits, else the smallest, wrapping), and
-- the day is returned to open the words under it. Returns the heading and
-- that day, if moved. A plate the same day as the one `before` it counts
-- on from it ("Forty-five minutes later").
local function Heading(text, p, width, before, over)
    local page = YourDiary.page
    local line, zone, day = Text.PlateHeading(p, page.now, before)
    local function AtSize(words, size)
        text:SetFontObject(Style.FontForText(Style.FontVariant(FONT.noteWritten, size), words))
        text:SetText(words)
        return (text:GetUnboundedStringWidth() or 0) <= width
    end
    local function Fits(words)
        if not over and width >= ROOMY_HEADING.width and AtSize(words, ROOMY_HEADING.size) then
            return true
        end
        for _, size in ipairs(CAPTION.hand) do
            if AtSize(words, size) then return true end
        end
        return false
    end
    if Fits(line) then return line, nil end
    Fits(zone)
    return zone, day
end

-- One plate (ctx: the entry `e`, its plan `p`, the `plate`, its
-- `heading` and `words`, the plate `before` it, when the road `began`,
-- the journey `j`) drawn in `slot`, with its caption and margin notes.
-- `over`: the caption over the plate and its notes in a row under it
-- (TOP), which holds only while the caption fits: one line each for the
-- heading and words, or a measured `cap.limit` where given. Check again
-- once the margin is laid and whatever had no room is named. Where it is
-- not, nothing is left laid and it returns false (the plate goes under its
-- caption instead: decided once, on the words as written last, so it
-- never flips back). A slot that must hold its plate's margin `whole`
-- (FL's `tucked`, its row shared with a print) returns false in the same
-- way when anything of it had no room in the row. Returns true.
local function Plated(ctx, slot, over)
    local page = YourDiary.page
    local e, p, plate, heading, words = ctx.e, ctx.p, ctx.plate, ctx.heading, ctx.words
    plate:SetSlot(slot, page.daily, page.daily)
    local aw, ah = ArtSize(slot)
    plate:Draw(SheetOf(p.mapID), e, Plate.Window(p.mapID, p.cx, p.cy, aw, ah), { moments = MomentsOf(e),
        cap = Plate.Share(slot), fights = page.fights, witnesses = page.witnesses, now = page.now, preview = p,
        deferTrail = true })
    plate.share, plate.plan = Plate.Share(slot), p
    -- A close-up looks at nothing closer. The first plate is the one a full
    -- page was just drawn on, shown all along, so its view would stay (only
    -- its hiding clears it): the wheel would still work here, and the cursor
    -- would read through the full page's view (plate:MapAtCursor).
    plate:Look(nil)
    plate:SetClick(function()
        Style.PlaySound("pageTurn")
        YourDiary.OpenFull(p.mapID)
    end, not page.daily)

    -- Its caption, written by hand on the page beside it; who its
    -- notes name is not named again in the words.
    local cap = slot.cap
    local shortOnly = over and not cap.limit
    local groups = People(plate)
    local headingWords, day = Heading(heading, p, cap.w, ctx.before, over)
    -- A line of each, measured as written, for what "short" means.
    local oneHeading = Write(heading, nil, "Ag", cap.x, cap.y, cap.w, cap.align)
    local h = Write(heading, nil, headingWords, cap.x, cap.y, cap.w, cap.align)
    local oneLine = Write(words, FONT.strong, "Ag", cap.x, cap.y, cap.w, cap.align)
    local function Short(tall) return tall <= oneLine * 1.5 end
    if shortOnly and h > oneHeading * 1.5 then return false end
    -- The words, told what the margin shows (Text.PlateCaption's `said`),
    -- the day first where the heading had no room for it.
    local function Words(said)
        local text = Text.PlateCaption(p, ctx.began, said)
        return day and (day:sub(1, 1):upper() .. day:sub(2) .. ". " .. text) or text
    end
    -- The margin (WriteMargin) under the words, and the words naming
    -- what had no room in the margin: written once more and the margin
    -- laid again until the words are as tall as the margin was laid
    -- under (11 Oct, in the client: a strip lay over the words' second
    -- line, written longer after it was placed). Over the plate the words
    -- are clear of the margin, so once is enough.
    local top = cap.y + h + CAPTION.under
    -- First as if the margin had room for all of it: the people's notes
    -- and every kind's (its `assume`: what its cards would show), each
    -- taken as shown until it is left off.
    local first = { named = Named(groups, #groups) }
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.assume then spec.assume(first, plate, slot, p) end
    end
    local tall = Write(words, FONT.strong, Words(first), cap.x, top, cap.w, cap.align)
    if shortOnly and not Short(tall) then return false end
    if over and cap.limit and top + tall > cap.limit then return false end
    local at, shown, all = Mark(), nil, 0
    local people, byKind, left, rewrite, quiet
    for pass = 1, 4 do
        -- Its notes: in their own column first and then under the
        -- caption, or under the caption; over the plate, in the row
        -- under it.
        local boxes
        if over then
            boxes = { row = true }
            for k, box in ipairs(slot.row) do boxes[k] = box end
        else
            local under = { x = cap.x, y = top + tall + CAPTION.notes, w = cap.w, limit = cap.limit,
                align = cap.align }
            boxes = slot.notes and { slot.notes, under } or { under }
        end
        local order
        shown, order = WriteMargin(plate, e, groups, boxes)
        all = #order
        -- What it showed, by kind, and the filler it left off: a kind
        -- with an item in the margin and none of it shown.
        people, byKind, left = {}, {}, {}
        for _, it in ipairs(shown) do
            if it.kind == "person" then
                if slot.keepQuotes and it.note.quoteCut then
                    Undo(at)
                    return false
                end
                people[#people + 1] = it.g
            else
                local list = byKind[it.kind] or {}
                byKind[it.kind] = list
                list[#list + 1] = it
            end
        end
        local filler = false
        for _, it in ipairs(order) do
            local spec = MARGIN[it.kind]
            if spec and spec.filler and not byKind[it.kind] then left[it.kind], filler = true, true end
        end
        -- Whoever and whatever has no note goes back into the words: each
        -- kind's `say`, in the margin's order, told what of it showed (a
        -- witness in a sentence of their own, and the creature their card
        -- did not name; a killer whose card had no room). Filler only
        -- with `withFiller`.
        rewrite = function(withFiller)
            local said = { named = Named(people, #people) }
            for _, spec in ipairs(MARGIN_ORDER) do
                if spec.say and (withFiller or not spec.filler) then
                    spec.say(said, byKind[spec.kind] or NONE, plate)
                end
            end
            return Write(words, FONT.strong, Words(said), cap.x, top, cap.w, cap.align)
        end
        local again = rewrite(filler)
        if over or again <= tall or pass == 4 then
            -- Over the plate, filler's words never cost the caption its
            -- place there (the user, 14 Oct): it is left to its mark.
            if shortOnly and not Short(again) and filler then
                local plain = rewrite(false)
                if Short(plain) then again, quiet = plain, true end
            end
            tall = math.max(tall, again)
            if (shortOnly and not Short(again)) or (slot.whole and #shown < all) then
                Undo(at)
                return false
            end
            break
        end
        tall = again
        Undo(at)
    end
    -- Nor where saying it would run the words past their foot: they leave
    -- it to its mark on the plate and its tooltip. (14 Oct, rasterised:
    -- level 13's FL print, whose caption has two lines, ran a third off the
    -- page.) Each filler kind's `flag` on the plate says whether the words
    -- told it.
    local told = next(left) ~= nil and not quiet
    local limit = cap.limit or CAPTION.limit
    local pauseFoot = cap.x + cap.w > YourDiary.OFF.x and page.pauseFoot
    if pauseFoot then limit = math.min(limit, pauseFoot) end
    if told and not over and top + tall > limit then
        tall = math.min(tall, rewrite(false))
        told = false
    end
    if (cap.fit or (pauseFoot and cap.fitPaused)) and top + tall > limit then
        Undo(at)
        return false
    end
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.filler and spec.flag then plate[spec.flag] = told and left[spec.kind] == true end
    end
    page.notesWritten = page.notesWritten + #people
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.count then
            local list = byKind[spec.kind] or NONE
            page[spec.count] = (page[spec.count] or 0) + (spec.counted and spec.counted(list, plate) or #list)
        end
    end
    -- What a kind draws besides its notes (good luck's leader up its print).
    local drawn = { Leader = function(from, mark) Leader(from, mark, plate) end }
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.after then spec.after(plate, drawn) end
    end
    -- For the tests: where the words end, what the margin shows, and
    -- whether the caption is over the plate.
    plate.captionFoot, plate.margin, plate.captionOver = top + tall, shown, over
    -- Its heading: the plate's words for the pad (UI/Journey/Pad.lua),
    -- red while the pad is on it or among its marks.
    plate.heading, plate.captionWords = heading, words
    return true
end

-- The open level's plates, laid out on the page their weights and count
-- give (PlatesOf), each with its caption and margin notes.
local function ResetMarginCounts(page)
    page.notesWritten = 0
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.count then page[spec.count] = 0 end
    end
end

local function CanTuck(slots, first, second)
    if not (slots and Holds(first, slots[1]) and Holds(second, slots[2])) then return false end
    for _, spec in ipairs(MARGIN_ORDER) do
        if spec.fits and not spec.fits(second, slots[2]) then return false end
    end
    return true
end

local function BlankCornersMeet(front, back)
    if not (front.outline and back.outline) then return false end
    local Atlas = ns.Style.Atlas
    local _, bottom = front:PhotoHitSpan()
    local top = back:PhotoHitSpan()
    if bottom + 0.25 > top then return false end
    local function OnPage(plate, outline)
        local result = {}
        for i, p in ipairs(outline) do result[i] = { plate:SheetToPage(p[1], p[2]) } end
        return result
    end
    local frontPaper = OnPage(front, Atlas.PaperOutline(front.outline))
    local backPaper = OnPage(back, Atlas.PaperOutline(back.outline))
    return Atlas.Intersects(frontPaper, backPaper)
        and not Atlas.Intersects(frontPaper, OnPage(back, back.outline))
        and not Atlas.Intersects(backPaper, OnPage(front, front.outline))
end

local function DrawPlates(e)
    local page = YourDiary.page
    local plates, layout, pattern = PlatesOf(e)
    page.layout, page.pattern = #plates, pattern
    ResetMarginCounts(page)
    if #plates == 0 then
        -- JRN-21: a level whose road was not kept says so, faded.
        page.nothing:SetText(L["Nothing of this level's road was kept."])
        page.nothing:Show()
        return 0
    end
    local j = ns.Journey.For(ns.ownGUID)
    local began = j and j.startedAt
    local contexts = {}
    for i, p in ipairs(plates) do
        contexts[i] = { e = e, p = p, plate = PlateAt(i), heading = page.headingPool:Next(),
            words = page.captionPool:Next(), before = plates[i - 1], began = began, j = j }
    end

    local function Show(ctx)
        ctx.plate:FinishTrail()
        ctx.plate:Show()
    end

    local function TryPhotos(slots, checkCorners, overFirst)
        if not slots then return end
        -- A layout that holds the map may still be too tight for its caption
        -- or notes. Expose it only after the whole trial fits.
        local at, fits = Mark(), true
        for i, ctx in ipairs(contexts) do
            if not Plated(ctx, slots[i], overFirst == true and i == 1) then
                fits = false
                break
            end
        end
        if fits and (not checkCorners or BlankCornersMeet(contexts[1].plate, contexts[2].plate)) then
            for _, ctx in ipairs(contexts) do Show(ctx) end
            YourDiary.RouteLeaders(#plates)
            return true
        end
        Undo(at)
        ResetMarginCounts(page)
    end

    -- The dated atlas can feature the later outing. Use independent zone
    -- headings on both maps, and keep the normal layout if the inset cannot
    -- fit its caption or the main map cannot fit its notes.
    local atlas = YourDiary.ATLAS_PAIR
    local function TryAtlasPair()
        if not (page.daily and pattern == "LF" and CanTuck(atlas, plates[2], plates[1])) then return end
        local first, second = contexts[1], contexts[2]
        local at = Mark()
        first.p, second.p, second.before = plates[2], plates[1], nil
        if Plated(second, atlas[2], false) and Plated(first, atlas[1], true) then
            page.pattern = "F+L"
            Show(first)
            Show(second)
            YourDiary.RouteLeaders(2)
            return true
        end
        Undo(at)
        ResetMarginCounts(page)
        first.p, second.p, second.before = plates[1], plates[2], plates[1]
    end

    -- Keep a short first stop in reading order when the crossing and both
    -- captions fit. The inset atlas remains available if that trial fails.
    local photoLayout, photoKey, photoTop
    if page.daily then photoLayout, photoKey, photoTop = YourDiary.PhotoLayout(plates, pattern) end
    local compactFirst = photoKey == "compactFirst"
    if not compactFirst and TryAtlasPair() then return 2 end
    if page.daily and TryPhotos(YourDiary.OverlapLayout(plates, pattern), true) then return #plates end
    if TryPhotos(photoTop, false, true) then return #plates end
    if TryPhotos(photoLayout) then return #plates end
    if compactFirst and TryAtlasPair() then return 2 end

    -- FL can tuck its print into the full plate's row (F+L) when the
    -- main caption stays short, the margin fits, and the print's caption
    -- clears the recording notice.
    local tucked = CanTuck(layout.tucked, plates[1], plates[2]) and layout.tucked
    if tucked and TryPhotos(tucked, false, true) then
        page.pattern = "F+L"
        return #plates
    end
    for i, ctx in ipairs(contexts) do
        local slot = layout[i]
        -- One plate with a short caption has it over the plate (TOP); a
        -- caption that will not stay short is under it, as on every other
        -- page.
        if not (slot.top and Plated(ctx, slot.top, true)) then
            Plated(ctx, slot, false)
        end
        -- A fitting trial can move the same plate again. Show it only at
        -- the mount that survived the caption and margin measurements.
        Show(ctx)
    end
    YourDiary.RouteLeaders(#plates)
    return #plates
end

YourDiary.DrawPlates = DrawPlates
