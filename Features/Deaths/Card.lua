-- The killer card (Your Diary's plates, JRN-21; Kind.lua): a portrait
-- taped beside the map, with a pencil leader back to the death cross.
-- The creature's name and what it did are written beneath the portrait.

-- Which deaths get one (the proposal's 0.1, 0.2):
--   - only a creature's: a fall or a drowning has no card (its cross's
--     tooltip says what it was), a player's death is their fight's strip,
--     and a death from before deaths were kept is its cross alone;
--   - one card a plate: the killer that got you most there, a tie to the
--     latest; but a rare, an elite or a boss outranks any number of common
--     kills (the user's choice, 10 Oct), the higher rank first;
--   - after the people: the card is the margin's last note and the first
--     left off when the column runs out; then its name goes into the
--     caption ("Level 12, and two deaths, to a Sunscale Lashtail.").
-- The same card may carry another feature's subject, a face of its own
-- (KillerCard.RegisterFace, below): the close calls' creature that nearly
-- got you (Features/CloseCalls/Card.lua), beside its killer's card, under
-- its own heading, tag and chart.
--
-- The portrait uses the creature's display: a still, softly lit model,
-- then a 2D print if the model cannot be drawn, then the name alone. Both
-- pictures use the same mount and the name is always written. The model
-- uses guarded calls and lives on the strip, outside any plate clipping.

-- The card is ns.Deaths.Card. It is shared, and this folder owns it:
--   - Deaths' own: Match, Choose, the card's SetKiller, Tip; the pass
--     that matches the deaths to the plate's crosses and chooses the
--     killer, and the killer's note in the margin (the foot of this file);
--   - the faces other features register for it (RegisterFace): the card
--     wears one with its own subject, and its methods are on every card
--     (Features/CloseCalls/Card.lua's: SetFoe, Deed, and its chart,
--     VITALS; its pass and its note in the margin share the killer's
--     pool, page.killerPool), reaching New, KILLER and RANK here at call
--     time;
--   - read by the witnesses (Features/Witnesses/): their pass (order 30)
--     reads the crosses' deaths the killer's pass leaves and may clear
--     plate.killer (or the close call's plate.foe).

local addonName, ns = ...

local Style = ns.Style

local KillerCard = {}
ns.Deaths.Card = KillerCard

-- Keep the portrait room the same height in either picture mode so a
-- loading model can give way to the print without moving the margin.
-- The mount is wider than the model by inset pixels on each side so the
-- paper can still turn slightly around the model's rectangular frame.
-- A small turn toward the cross preserves the creature's face and gear.
local KILLER = {
    picture = { w = 70, h = 48, gap = 2 }, narrow = { w = 62, h = 42, gap = 2, below = 140 },
    turn = 1.2, tapeAt = 0.8, clear = 4, small = 14,
    distance = 1, face = { left = -math.pi / 5, right = math.pi / 5 }, check = 1.5,
    light = { point = { -0.6, -0.5, -1 }, ambient = 0.65, diffuse = 0.65,
        ambientColor = { 1, 0.94, 0.84 }, diffuseColor = { 1, 0.88, 0.72 }, desaturation = 0.55 },
    mount = { inset = 2, paper = { 0.78, 0.70, 0.56 }, edge = 0.42 },
    print = { tint = { 1, 0.88, 0.68 } },
}
-- A death matches a cross whose stop or road it fell in, `slack` seconds
-- either side; one placed on the map but in no such time goes to the
-- nearest cross within `near` px of its spot.
local MATCH = { slack = 30, near = 24 }
-- What outranks what (Capture.lua's ranks); a common creature none.
local RANK = { worldboss = 4, rareelite = 3, rare = 2, elite = 1 }

local HAND = Style.NEUTON_ITALIC

-- The displays a model drew nothing from this session (KILLER.check): their
-- cards are the print from the start.
local BLANK = {}

--------------------------------------------------------------------------
-- Another feature's face on the card (KillerCard.RegisterFace)
--------------------------------------------------------------------------

-- The card is shared: another feature may put its own subject on it (the
-- close calls' creature that nearly got you, Features/CloseCalls/Card.lua),
-- the same slip, picture ladder, name and tooltip, with its own drawings
-- over and under the name. It registers a face; a card wears it when
-- told (card:Wear(face, k, note)), and takes it off when it is given
-- another subject (SetKiller, or another face), as the margin's pool
-- hands one card to a killer and a close call by turns.
--
-- `face` (KillerCard.RegisterFace(key, face), at load, so this file loads
-- first):
--   methods  optional { name = function(card, ...) }: put on every card
--            as it is made, so a note of the pool is told through them
--            (the close call's card:SetFoe, card:Deed)
--   plan     function(card, note, width, room, pic, Least) → plan, as a
--            card wearing it is laid: it sets the note's room over and
--            under the name (note.picture, note.under), its words
--            (note.what), its tape (note.tapeAt, note.least), as the strip
--            takes them. `room` is the width inside the slip's padding,
--            `pic` the picture's room by the column (KILLER.picture or
--            .narrow; nil without a picture), Least(over, tapeAt) the
--            slip's least width for its tape to start clear of `over` px
--            at its top. card.compact is set while it is laid again with
--            its picture drawn small (Layout: it stood taller than the
--            margin's room)
--   top      function(card, plan): what it draws over the name, before
--            the picture is laid (it may move the picture's room,
--            card.picture)
--   under    function(card, plan): what it draws after the picture
--   hide     function(card): what it drew put away (and its fields for
--            the tests cleared); asked of every face on every laying,
--            worn or not, before `top`
--   off      optional function(card): its own fields cleared, the card
--            given another subject
--   smaller  function(card) → whether it gave something up (card:Smaller,
--            the margin's, short of room)
local FACES = {}

function KillerCard.RegisterFace(key, face)
    assert(type(key) == "string" and type(face) == "table" and type(face.plan) == "function"
        and type(face.top) == "function" and type(face.under) == "function" and type(face.hide) == "function"
        and type(face.smaller) == "function",
        "Deaths.Card.RegisterFace(key, { plan, top, under, hide, smaller, ... })")
    for i = #FACES, 1, -1 do
        if FACES[i].key == key then table.remove(FACES, i) end
    end
    face.key = key
    FACES[#FACES + 1] = face
    return face
end

-- Takes a face off the card again (a test's own): cards made after no
-- longer get its methods, and no card lays it.
function KillerCard.RemoveFace(key)
    for i = #FACES, 1, -1 do
        if FACES[i].key == key then table.remove(FACES, i) end
    end
end
KillerCard.FACES = FACES

--------------------------------------------------------------------------
-- Which killer
--------------------------------------------------------------------------

-- Whether a stop or road drawn as `cross` held time `t`.
local function Holds(cross, t)
    for _, seg in ipairs(cross.segs or {}) do
        local from = seg.from or 0
        if t >= from - MATCH.slack and t <= (seg.to or from) + MATCH.slack then return true end
    end
    return false
end

local function Gap(cross, x, y)
    return (cross.x - x) ^ 2 + (cross.y - y) ^ 2
end

-- The deaths (Deaths.List's records) onto the plate's death crosses:
-- `crosses` { x, y (on the card), segs (the stops or road it marks), count },
-- each given its `deaths`. A death goes to a cross whose time held it (the
-- nearest of those to its spot, when it has one), else, placed on this map
-- and in the open `entry`, to the cross nearest its spot within MATCH.near.
-- `place(death)` is its spot on the card, nil off it. Before all that,
-- `countedOn(t)` (Journey.CountedOn), where given, is the segment the death
-- was counted on: it goes to that segment's cross, or to none where that
-- cross is not on this plate, whatever its time or spot (a long fight ends
-- long after its stop's last sample).
local function Marks(cross, seg)
    for _, s in ipairs(cross.segs or {}) do
        if s == seg or (s.kind == seg.kind and s.from == seg.from and s.mapID == seg.mapID) then return true end
    end
    return false
end

function KillerCard.Match(crosses, deaths, mapID, place, entry, countedOn)
    for _, cross in ipairs(crosses) do cross.deaths = {} end
    if #crosses == 0 then return crosses end
    for _, d in ipairs(deaths or {}) do
        local seg = countedOn and type(d.t) == "number" and countedOn(d.t) or nil
        if seg then
            for _, cross in ipairs(crosses) do
                if Marks(cross, seg) then
                    cross.deaths[#cross.deaths + 1] = d
                    break
                end
            end
        elseif type(d.t) == "number" and not (d.mapID and mapID and d.mapID ~= mapID) then
            local x, y
            if d.x and d.y and place then x, y = place(d) end
            local best, gap
            for _, cross in ipairs(crosses) do
                if Holds(cross, d.t) then
                    local g = x and Gap(cross, x, y) or 0
                    if not best or g < gap then best, gap = cross, g end
                end
            end
            if not best and x and (not entry or (d.t >= entry.from and d.t < entry.to)) then
                for _, cross in ipairs(crosses) do
                    local g = Gap(cross, x, y)
                    if g <= MATCH.near ^ 2 and (not best or g < gap) then best, gap = cross, g end
                end
            end
            if best then best.deaths[#best.deaths + 1] = d end
        end
    end
    return crosses
end

-- Whether a death was a creature's: a name and no world (a player's
-- death keeps no killer).
local function Creature(d)
    return type(d.name) == "string" and d.name ~= "" and not d.environment
end

-- The plate's one killer, from its crosses' deaths (Match), or nil: the
-- highest rank (RANK), then the most deaths, then the latest. { npcID,
-- name, rank, count, last (time), spell (when each confirmed death names the
-- same spell), display (the latest kept), probable (none confirmed), cross (where the
-- latest was), death (the latest's record: what a right click on the card
-- edits, the others staying as they were) }.
function KillerCard.Choose(crosses)
    local by, list = {}, {}
    for _, cross in ipairs(crosses or {}) do
        for _, d in ipairs(cross.deaths or {}) do
            if Creature(d) then
                local key = d.npcID or d.name
                local k = by[key]
                if not k then
                    k = { npcID = d.npcID, name = d.name, count = 0, confirmed = 0, probable = true }
                    by[key] = k
                    list[#list + 1] = k
                end
                k.count = k.count + 1
                if (RANK[d.rank] or 0) > (RANK[k.rank] or 0) then k.rank = d.rank end
                if not d.probable then
                    if k.confirmed == 0 then
                        k.spell = d.spell
                    elseif k.spell ~= d.spell then
                        k.spell = nil
                    end
                    k.confirmed = k.confirmed + 1
                    k.probable = false
                    k.lastConfirmed = math.max(k.lastConfirmed or d.t, d.t)
                end
                if not k.last or d.t >= k.last then
                    k.last, k.cross, k.name, k.death = d.t, cross, d.name, d
                end
                local display = ns.Plain(d.display)
                if type(display) == "number" and display > 0 and (not k.shown or d.t >= k.shown) then
                    k.display, k.displayVerified, k.shown = display, d.displayVerified, d.t
                end
            end
        end
    end
    table.sort(list, function(a, b)
        local ra, rb = RANK[a.rank] or 0, RANK[b.rank] or 0
        if ra ~= rb then return ra > rb end
        if a.count ~= b.count then return a.count > b.count end
        return a.last > b.last
    end)
    local k = list[1]
    if k then k.shown = nil end
    return k
end

-- A death the player changed or wrote as a card of its own (Core/Custom.lua),
-- in Choose's shape: past the plate's one, one death to a card, and no hedging:
-- `probable` was the diary's doubt about what the player has now said.
local function OwnCard(d, mark)
    local display = ns.Plain(d.display)
    return { npcID = d.npcID, name = d.name, rank = d.rank, count = 1, last = d.t, spell = d.spell, death = d,
        mark = mark, display = type(display) == "number" and display > 0 and display or nil,
        displayVerified = d.displayVerified }
end

-- The plate's custom cards, the newest first, so that where the margin runs out
-- the oldest are the ones left to their marks: `edited`, the deaths the killer's
-- pass took off the crosses ({ d, mark }), and the inserted, on `marks` (their
-- own, plate.killedMarks). Only with a creature named, as a detected one: an
-- inserted death with none is its cross and no card.
function KillerCard.Customs(edited, marks)
    local list = {}
    for _, e in ipairs(edited or {}) do
        if Creature(e.d) then list[#list + 1] = OwnCard(e.d, e.mark) end
    end
    for _, mark in ipairs(marks or {}) do
        for _, m in ipairs(mark.list or {}) do
            if m.killedBy and Creature(m.killedBy) then list[#list + 1] = OwnCard(m.killedBy, mark.at) end
        end
    end
    table.sort(list, function(a, b) return (a.last or 0) > (b.last or 0) end)
    return list
end

--------------------------------------------------------------------------
-- The model, guarded
--------------------------------------------------------------------------

-- Whether `object` has `method` (a missing one is nil in the client; the
-- tests' mock raises on it, so it is looked up guarded).
local function Can(object, method)
    local ok, fn = pcall(function() return object[method] end)
    return ok and type(fn) == "function"
end

-- `method` called on `object`, if it has it: whether it ran, and what it
-- returned.
local function Try(object, method, ...)
    if not Can(object, method) then return false end
    return pcall(object[method], object, ...)
end

local NEEDS = { "ClearModel", "SetDisplayInfo", "GetDisplayInfo", "GetModelFileID", "SetFacing", "SetLight" }

local function PortraitLight()
    if type(CreateVector3D) ~= "function" or type(CreateColor) ~= "function" then return nil end
    local L = KILLER.light
    local ambient, diffuse = L.ambientColor, L.diffuseColor
    local ok, light = pcall(function()
        return { omnidirectional = false, point = CreateVector3D(unpack(L.point)),
            ambientIntensity = L.ambient, ambientColor = CreateColor(ambient[1], ambient[2], ambient[3], 1),
            diffuseIntensity = L.diffuse, diffuseColor = CreateColor(diffuse[1], diffuse[2], diffuse[3], 1) }
    end)
    return ok and light or nil
end

local function CanDrawModel(model)
    if not model then return false end
    for _, method in ipairs(NEEDS) do
        if not Can(model, method) then return false end
    end
    return Can(model, "FreezeAnimation") or (Can(model, "SetAnimation") and Can(model, "SetPaused"))
end

-- Whether the client can draw the print.
local function Prints()
    return type(SetPortraitTextureFromCreatureDisplayID) == "function"
end

-- Whether the client has a model file for this display.
local function Drawn(model)
    local ok, id = Try(model, "GetModelFileID")
    id = ok and ns.Plain(id)
    return type(id) == "number" and id > 0
end

local function Displays(model, display)
    local ok, current = Try(model, "GetDisplayInfo")
    return ok and ns.Plain(current) == display and Drawn(model)
end

-- Keep the subject in its standing pose. A loaded model can reset its
-- settings, so frame, light and freeze it immediately before revealing it.
local function DrawModel(model, facing, light)
    Try(model, "SetPortraitZoom", 0)
    Try(model, "SetCamDistanceScale", KILLER.distance)
    if not (Try(model, "SetFacing", facing) and Try(model, "SetLight", true, light)) then return false end
    Try(model, "SetDesaturation", KILLER.light.desaturation)
    Try(model, "SetParticlesEnabled", false)
    if Try(model, "FreezeAnimation", 0, 0, 0) then return true end
    return Try(model, "SetAnimation", 0) and Try(model, "SetPaused", true)
end

--------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------

-- A card on `parent` (the right page): a paper strip, its model made
-- when first wanted. card:SetKiller(k, seed, now) with Choose's killer
-- (and k.mark, its cross on `parent`), then card:Layout(x, y, width) as a
-- strip's; card.mode says what its picture is: "model", "print", "name",
-- or "loading" while an older record's display is being checked.
-- Laid through the strip's hooks (UI/Paper/Strip.lua), `hooks`, filled in
-- below, after its picture's drawing.
function KillerCard.New(parent)
    local hooks = {}
    local card = ns.UI.PaperStrip(parent, hooks)
    local requestedModel, requestedCreature, light, backdropReady
    for _, face in ipairs(FACES) do
        for name, fn in pairs(face.methods or {}) do card[name] = fn end
    end

    -- Both renderers sit on the same paper mount. It shows only once a
    -- picture is ready, so a pending request leaves no empty frame.
    card.printEdge = card:CreateTexture(nil, "ARTWORK", nil, 1)
    card.printPaper = card:CreateTexture(nil, "ARTWORK", nil, 2)
    card.backdrop = card:CreateTexture(nil, "ARTWORK", nil, 3)
    card.print = card:CreateTexture(nil, "ARTWORK", nil, 3)
    for _, texture in ipairs({ card.printEdge, card.printPaper, card.backdrop, card.print }) do
        if texture.SetSnapToPixelGrid then
            texture:SetSnapToPixelGrid(false)
            texture:SetTexelSnappingBias(0)
        end
        texture:Hide()
    end
    card.backdrop:SetAlpha(0.65)

    local function ShowMount(show)
        card.printEdge:SetShown(show)
        card.printPaper:SetShown(show)
    end

    local function LayoutOwner(request)
        local page = ns.UI.YourDiary.page
        if not (page and page.right == parent) then return end
        for _, pooled in ipairs(page.killerPool or {}) do
            if pooled == card then
                request.page, request.entry, request.piece = page, page.pieceOf, page.piece
                request.open = page.open
                request.mode, request.fullMap, request.route = page.mode, page.fullMap, page.routeMap
                return
            end
        end
    end

    local function Relayout(request, shortened)
        if not parent:IsVisible() then return end
        local page = request.page
        if page and (page ~= ns.UI.YourDiary.page or page.open ~= request.open
            or page.pieceOf ~= request.entry or page.piece ~= request.piece
            or page.mode ~= request.mode or page.fullMap ~= request.fullMap or page.routeMap ~= request.route) then
            return
        end
        if page and shortened then
            -- The smaller card may now fit, and its leader and neighbours
            -- are laid by the page, even if the first pass left it out.
            ns.UI.RedrawJourneyPage()
        elseif card:IsVisible() and card.box then
            card:Layout(card.box[1], card.box[2], card.column, card.room)
        end
    end

    local function Reveal(model)
        local request, pic = requestedModel, card.picture
        if not (request and request.accepted and pic and card.mode == "model" and card:IsVisible()
            and Displays(model, request.display)) then return false end
        if not DrawModel(model, card.facing, light) then return false end
        ShowMount(true)
        card.backdrop:SetShown(backdropReady == true)
        model:SetAlpha(1)
        return true
    end

    -- The model: a child of the strip, a level over its textures (its tape
    -- is clear of it), never taking the mouse; made once.
    local function Model()
        if card.model == nil then
            local ok, model = pcall(CreateFrame, "PlayerModel", nil, card)
            card.model = ok and model or false
            if card.model then
                model:SetFrameLevel(card:GetFrameLevel() + 1)
                card.backdrop:SetAllPoints(model)
                Try(model, "EnableMouse", false)
                model:Hide()
                -- A load may reset what was set before it: set again.
                local can, has = Try(model, "HasScript", "OnModelLoaded")
                if can and has then
                    model:SetScript("OnModelLoaded", Reveal)
                end
            end
        end
        return card.model or nil
    end

    -- What the picture is: a lit model, the print or none, down the
    -- ladder.
    local function Mode(display)
        if not display then return "name" end
        if not BLANK[display] then
            light = light or PortraitLight()
            if light and CanDrawModel(Model()) then return "model" end
        end
        if Prints() then return "print" end
        return "name"
    end

    -- A saved display from the old resolver might belong to the previous
    -- creature it loaded. Look it up by NPC again before drawing either
    -- the model or the print. Keep the picture's room while waiting.
    local function Portrait(k)
        if not (k and k.death and k.npcID and not k.displayVerified) then
            requestedCreature = nil
            return k and k.display
        end
        local npcID = k.npcID
        if requestedCreature and requestedCreature.npcID == npcID then
            LayoutOwner(requestedCreature)
            return ns.Deaths.CardDisplay(npcID)
        end
        local request = { npcID = npcID }
        LayoutOwner(request)
        requestedCreature = request
        local display, waiting = ns.Deaths.CardDisplay(npcID, function(display)
            if requestedCreature ~= request then return end
            requestedCreature = nil
            card.display, card.mode = display, Mode(display)
            Relayout(request, card.mode == "name")
        end)
        if not waiting then requestedCreature = nil end
        return display, waiting
    end

    -- The card given subject `k` (its name, its display) and `note` (the
    -- strip's, SetNote), wearing `face` (RegisterFace) or none: any other
    -- face it wore is taken off.
    function card:Wear(face, k, note)
        for _, other in ipairs(FACES) do
            if other ~= face and other.off then other.off(self) end
        end
        self.killer, self.face = k, face
        local display, waiting = Portrait(k)
        self.display, self.mode = display, waiting and "loading" or Mode(display)
        self:SetNote(note)
    end

    function card:SetKiller(k, seed, now)
        self:Wear(nil, k, { name = k.name, what = ns.Deaths.Killed(k.confirmed or k.count, k.probable),
            strong = true, seed = seed,
            tapeAt = KILLER.tapeAt, turn = KILLER.turn,
            tip = function() return KillerCard.Tip(k, now) end })
    end

    -- The print in the picture's room: the portrait, cropped to the room's
    -- shape, desaturated and warmed; false where it would not draw.
    local function Print(display)
        local texture = card.print
        if not (Prints() and pcall(SetPortraitTextureFromCreatureDisplayID, texture, display)) then return false end
        texture:SetDesaturated(true)
        local T = KILLER.print.tint
        texture:SetVertexColor(T[1], T[2], T[3], 1)
        return true
    end

    -- The picture laid in its room, as the card lies now.
    local function Picture()
        local pic, k = card.picture, card.killer
        local model = card.model or nil
        local modeled = card.mode == "model" and pic ~= nil
        if model and not modeled then
            requestedModel = nil
            model:Hide()
        end
        card.print:Hide()
        card.backdrop:Hide()
        backdropReady = false
        ShowMount(false)
        if not pic or card.mode == "loading" then return end

        local M, INK = KILLER.mount, Style.INK
        card.printEdge:SetColorTexture(INK[1], INK[2], INK[3], M.edge)
        card:Lay(card.printEdge, pic.lx, pic.ly, pic.w, pic.h)
        card.printPaper:SetColorTexture(M.paper[1], M.paper[2], M.paper[3], 1)
        card:Lay(card.printPaper, pic.lx, pic.ly, pic.w - 2, pic.h - 2)
        local w, h = pic.w - 2 * M.inset, pic.h - 2 * M.inset

        if modeled then
            -- Let the creature turn slightly toward the leader.
            local box = card.box
            local left = k.mark and box and k.mark[1] < box[1] + box[3] / 2
            card.facing = left and KILLER.face.left or KILLER.face.right
            model:ClearAllPoints()
            model:SetPoint("CENTER", card, "CENTER", pic.X, pic.Y)
            model:SetSize(w, h)

            -- The same scenery as Creature View, sampled for this encounter.
            -- Crop the square artwork to the picture without stretching it.
            local encounter = k.death or k.call
            if encounter and not card.flat then
                local art = ns.UI.Journal.Creatures.Backdrop({ encounter })
                if art and card.backdrop:SetTexture(art) ~= false then
                    local trim = (1 - math.min(1, h / w)) / 2
                    card.backdrop:SetTexCoord(0, 1, trim, 1 - trim)
                    backdropReady = true
                end
            end

            local display = card.display
            if not requestedModel or requestedModel.display ~= display then
                -- A pooled frame can still be holding the last creature.
                -- Clear it and keep the new request transparent until the
                -- client reports the requested display and a model file.
                model:SetAlpha(0)
                requestedModel = nil
                local cleared = Try(model, "ClearModel")
                local request = { display = display, accepted = cleared }
                LayoutOwner(request)
                requestedModel = request
                model:Show()
                request.accepted = cleared and Try(model, "SetDisplayInfo", display)
                if not request.accepted then model:SetAlpha(0) end
                if C_Timer and C_Timer.After then
                    C_Timer.After(KILLER.check, function()
                        if requestedModel ~= request or card.mode ~= "model" then return end
                        -- Put away before it could load (another level
                        -- opened, the book closed): no verdict, and not laid
                        -- again, which would show it on whatever page is open
                        -- now; it is tried again when next shown. (11 Oct, in
                        -- the client: level 8's close call, opened and left
                        -- at once, lay on level 7 as a print.)
                        if not (card:IsVisible() and model:IsVisible()) then
                            requestedModel = nil
                            return
                        end
                        if not Reveal(model) then
                            BLANK[display] = true
                            requestedModel = nil
                            card.mode = Prints() and "print" or "name"
                            Relayout(request, card.mode == "name")
                        end
                    end)
                end
            else
                LayoutOwner(requestedModel)
            end
            if not Reveal(model) then model:SetAlpha(0) end
            return
        end

        if card.mode ~= "print" or not Print(card.display) then return end
        -- Fit a band of the square source around the face.
        local share = math.min(1, h / w)
        local v0 = math.max(0, 0.45 - share / 2)
        card.print:SetTexCoord(0, 1, v0, v0 + share)
        card:Lay(card.print, pic.lx, pic.ly, w, h)
        card.print:Show()
        ShowMount(true)
    end

    -- Where the margin has too little room for it, a card wearing a face
    -- gives up what the face says it can (RegisterFace's `smaller`); a
    -- killer's has nothing to give up. Whether there was anything left to
    -- give up (the page lays it again).
    function hooks.smaller(self)
        if not self.face then return false end
        return self.face.smaller(self)
    end

    -- Laid as a strip, with room for its picture by the column's width
    -- (KILLER.picture, or .narrow), its name at the smaller hand where it
    -- is long, its words in ink; wearing a face, with the room its plan
    -- asks over and under the name, its picture drawn small (card.compact)
    -- where it would stand taller than `room` px (the margin's height
    -- left, where the page says: `again`). card.overfull where the name
    -- will not fit `width` even so (the page leaves it off).
    --
    -- The slip's tape `tapeAt` of the way along, the slip wide enough for
    -- it to start KILLER.clear px past what is at its top (`over` px
    -- wide): a killer's picture, a face's heading (the strip's Least).
    local function Least(over, tapeAt) return card:Least(over, tapeAt, KILLER.clear) end
    function hooks.plan(self, note, width, room, again)
        -- The first laying: the margin's room kept (for a laying of its
        -- own, Picture's), the picture at its size.
        if not again then self.room, self.compact = room, nil end
        self.column = width
        local pic = self.mode ~= "name" and (width < KILLER.narrow.below and KILLER.narrow or KILLER.picture) or nil
        local l, _, r = self:Pad()
        local inside = width - l - r
        local plan
        if self.face then
            plan = self.face.plan(self, note, width, inside, pic, Least)
        else
            note.under = nil
            note.picture = pic
            note.tapeAt = KILLER.tapeAt
            note.least = pic and Least(pic.w, KILLER.tapeAt) or nil
        end
        self.name:SetFontObject(Style.FONT.noteWritten)
        self.name:SetText(note.name or "")
        if (self.name:GetUnboundedStringWidth() or 0) > inside then self.name:SetFont(HAND, KILLER.small, "") end
        self.overfull = (self.name:GetUnboundedStringWidth() or 0) > inside
            or (note.least or 0) > width or (note.under ~= nil and note.under.w > inside)
            or (note.picture ~= nil and note.picture.w > inside)
        return plan
    end
    -- Wearing a face, laid once more with its picture drawn small where it
    -- stood taller than the margin's room.
    function hooks.again(self, w, h, room)
        if self.face and self.picture and room and h > room then
            self.compact = true
            return true
        end
        return false
    end
    function hooks.draw(self, plan)
        local INK = Style.INK
        for _, line in ipairs(self:WhatLines()) do line:SetTextColor(INK[1], INK[2], INK[3]) end
        -- A killer's card has nothing of a face's (the pool hands the same
        -- card to a killer and a close call by turns, two a plate).
        for _, face in ipairs(FACES) do face.hide(self) end
        if self.face then self.face.top(self, plan) end
        Picture()
        if self.face then self.face.under(self, plan) end
    end

    return card
end

-- The card's tooltip as Style.Tooltip takes it: the creature's name, and
-- its lines (Text.lua's KillerTip).
function KillerCard.Tip(k, now)
    local title, lines = ns.Deaths.KillerTip(k, now)
    return Style.TipList(title, lines)
end

KillerCard.KILLER, KillerCard.RANK = KILLER, RANK

--------------------------------------------------------------------------
-- On the plates: the passes over the crosses, and the margin's notes
--------------------------------------------------------------------------

-- Deaths' pass (ns.UI.JourneyPlate.RegisterPass, after the marks): the
-- deaths kept with their killers (Kind.lua's list, the logged-in
-- character's) onto the crosses they fell at, each found by the segment
-- that counted it (Journey.CountedOn) where it can be: a cross that knows
-- its killers tells them under the mouse ("Died here twice" / "Sunscale
-- Lashtail, with Bite"), and the plate's one killer is chosen from them,
-- with where its card's leader ends on the page (plate.killer.mark).
-- First of the passes: the others' (the close call's, the witness's) come
-- after it.
--
-- The list is read as the player left it (Deaths.Read): a hidden death matches
-- no cross, whose count is still the route's, so it stays a cross with no name.
-- A death they changed tells its cross's tooltip what they said, and then comes
-- off cross.deaths, into a card of its own (KillerCard.Customs): what is left
-- there is what Choose picks the plate's one card from and what the witnesses'
-- pass reads, so neither merges it with others or takes its place.
ns.UI.JourneyPlate.RegisterPass("killer", {
    order = 10,
    draw = function(plate, c)
        local j = ns.Journey.For(ns.ownGUID)
        local At = c.At
        local deaths = {}
        for _, rec in ipairs(ns.Deaths.List(j)) do
            local d = ns.Deaths.Read(rec)
            if d then deaths[#deaths + 1] = d end
        end
        KillerCard.Match(c.crosses, deaths, c.mapID, function(d) return At(d.x, d.y) end, c.entry,
            function(t) return ns.Journey.CountedOn(j, t) end)
        local edited = {}
        for _, cross in ipairs(c.crosses) do
            if #cross.deaths > 0 then
                local told, kept = cross.deaths, {}
                -- What the tooltip reads: each death as the player left it,
                -- with the level it came at (the route's, Recap.LevelAt),
                -- on a copy, so nothing is written to the saved record.
                local said = {}
                for i, d in ipairs(told) do
                    said[i] = { name = d.name, spell = d.spell, environment = d.environment, t = d.t, probable = d.probable,
                        level = type(d.t) == "number" and ns.JourneyRecap.LevelAt(j, d.t) or nil }
                end
                c.HoverCross(cross, function() return c.Tip(ns.Deaths.DeathCross(cross.count, said, c.now)) end)
                for _, d in ipairs(told) do
                    if d.customOf then
                        local px, py = c.OnPage(cross.x, cross.y)
                        edited[#edited + 1] = { d = d, mark = { px, py } }
                    else
                        kept[#kept + 1] = d
                    end
                end
                cross.deaths = kept
            end
        end
        plate.customKillers = KillerCard.Customs(edited, plate.killedMarks)
        local k = KillerCard.Choose(c.crosses)
        if k then
            local px, py = c.OnPage(k.cross.x, k.cross.y)
            k.mark = { px, py }
        end
        plate.killer = k
    end,
})

-- What killed you, in the margin (ns.UI.JourneyMargin.Register): order
-- 40, after someone who was there (a witness, 30) and before what nearly
-- got you (the close call's card, 50, which shares its pool). Left off, its
-- name goes with the deaths in the words ("Two deaths, to a Sunscale
-- Lashtail.": `said.death`, Text.lua's caption).
ns.UI.JourneyMargin.Register("killer", {
    order = 40, pool = "killerPool", count = "killersWritten",
    new = function(parent) return KillerCard.New(parent) end,
    item = function(plate)
        local k = plate.killer
        return k and { killer = k, top = k.mark[2], x = k.mark[1] } or nil
    end,
    write = function(card, it, c)
        card:SetKiller(it.killer, c.Seed("killer", it.killer.npcID or it.killer.name), c.now)
    end,
    mark = function(it) return it.killer.mark end,
    custom = function(it) return "killedBy", it.killer.death end,
    say = function(said, shown, plate)
        local killer = plate.killer
        if killer and killer.confirmed == killer.count and not shown[1] then
            said.death = ns.UI.JourneyText.KillerName(killer)
        end
    end,
})

-- The deaths the player changed or wrote, each its own killer's card, past the
-- plate's one (Choose) and never replaced by a witness's: laid before the people
-- (10) and the other custom cards after it, so they are nearly the last left off
-- (.claude/features/custom-cards.md's table of orders). The same card, the same
-- pool. Left off, the first left off is named in the words, as a killer's is; the
-- plate's own killer, asked later, overrules it where its card is left off too.
ns.UI.JourneyMargin.Register("killerCustom", {
    order = 4, pool = "killerPool", count = "customKillersWritten",
    new = function(parent) return KillerCard.New(parent) end,
    items = function(plate)
        local items = {}
        for _, k in ipairs(plate.customKillers or {}) do
            items[#items + 1] = { killer = k, top = k.mark[2], x = k.mark[1] }
        end
        return items
    end,
    write = function(card, it, c)
        card:SetKiller(it.killer, c.Seed("killer", it.killer.last or it.killer.name), c.now)
    end,
    mark = function(it) return it.killer.mark end,
    custom = function(it) return "killedBy", it.killer.death end,
    say = function(said, shown, plate)
        local on = {}
        for _, it in ipairs(shown) do on[it.killer] = true end
        for _, k in ipairs(plate.customKillers or {}) do
            if not on[k] then
                said.death = ns.UI.JourneyText.KillerName(k)
                return
            end
        end
    end,
})

-- An inserted death's mark: the cross the route's deaths get, from the core's own
-- shape so that the two cannot drift apart, on the moment of its own (Kind.lua), so
-- nothing of the route is touched to draw it. Here and not in a Mark.lua of its
-- own, since it has no drawing of its own to keep there. After the close call's (30)
-- and before the luck's (40). On its own dot of paper, as the route's cross is, so
-- no halo; hovered as the route's is, and told by the same tooltip: those on
-- one spot together ("Died here twice", each killer once), as a cross of the
-- route's tells its deaths (`tips`, 9 Nov).
local function Inserted(list)
    local deaths = {}
    for i, m in ipairs(list) do deaths[i] = m.killedBy end
    return deaths
end

ns.UI.JourneyPlate.RegisterMark("killedBy", {
    order = 32, cap = 20, count = "insertedDeaths",
    radius = 5, halo = false, hover = 14,
    tip = function(m, now) return ns.Deaths.DeathCross(1, { m.killedBy }, now) end,
    tips = function(list, now) return ns.Deaths.DeathCross(#list, Inserted(list), now) end,
    keep = "killedMarks",
    draw = function(kit, x, y) ns.UI.JourneyPlate.SHAPE.death(kit, x, y) end,
})
