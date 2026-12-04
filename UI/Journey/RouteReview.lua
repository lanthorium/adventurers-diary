-- Ordered observations for a single outing in the map's current date or
-- chapter scope. Visit indices address the existing map, including returns
-- to a chart already seen before a crossing.
local _, ns = ...
local Route = ns.UI.YourDiary.RouteMap

local function SameOuting(a, b)
    if a == b then return true end
    local ref = a and (a.outingRef or a.ref)
    return ref and b and ref == (b.outingRef or b.ref)
end

function Route.ReviewSteps(visits, visitIndex, outing)
    local parts = visits and visits.reviewParts
    if not parts or not parts[1] then return {} end
    local visit = visits[visitIndex or 1]
    outing = outing or (visit and visit.outing) or parts[1].outing
    visits.reviews = visits.reviews or {}
    if visits.reviews[outing] then return visits.reviews[outing] end
    local steps, keys = {}, {}
    local function Add(part, index, kind, t, source, x, y, moment, road, to)
        if type(t) ~= "number" or t < part.scope.from or t >= part.scope.to then return end
        local chart = visits[index]
        local guid = moment and moment.guid or ""
        -- Persisted IDs survive replacement of the saved row. For an older
        -- row, table identity is safe within this open book. Never persist it
        -- or use an occurrence number to resolve an evidence link.
        local id = ns.History.Ref(source) or tostring(source or "")
        local base = table.concat({ part.owner or "", kind, t, id, guid }, ":")
        keys[base] = (keys[base] or 0) + 1
        steps[#steps + 1] = { kind = kind, t = t, to = to, key = base .. ":" .. keys[base], order = #steps + 1,
            owner = part.owner, outing = part.outing, source = source, moment = moment, road = road,
            visitIndex = index, mapID = chart and chart.mapID, x = x, y = y }
    end
    local function Moment(part, index, m)
        if not index and m.to and (m.kind == "stop" or m.kind == "dungeon") then
            Add(part, nil, m.kind, m.t, m.seg, nil, nil, nil, nil, m.to)
            return
        end
        -- These recap framing marks describe geometry already represented by
        -- its own timed step. A dungeon can also have a useful recorded name.
        if m.kind == "arrive" or m.kind == "road" or m.kind == "stay" or m.kind == "boat"
            or m.kind == "dungeon" then return end
        Add(part, index, m.kind, m.t, Route.MomentRecord(m), index and m.x, index and m.y, m)
    end
    for _, part in ipairs(parts) do
        if SameOuting(part.outing, outing) then
            for i = part.first, part.last do
                local v = visits[i]
                local sheet, named = v.sheet, {}
                for _, m in ipairs(v.moments) do
                    if m.kind == "dungeon" and m.seg then named[m.seg] = m end
                    Moment(part, i, m)
                end
                for _, road in ipairs(sheet.roads) do
                    local pts = ns.Journey.Points(road)
                    Add(part, i, "road", road.from, road, pts[1], pts[2], nil, road)
                end
                for _, stays in ipairs({ sheet.stops, sheet.dungeons }) do
                    for _, stay in ipairs(stays) do
                        local seg = stay.reviewSource or stay
                        Add(part, i, stay.kind, stay.from, seg, stay.x, stay.y, named[seg], nil,
                            stay.to > stay.from and stay.to or nil)
                    end
                end
                for _, trips in ipairs({ sheet.flights, sheet.boats }) do
                    for _, endpoint in ipairs(trips) do
                        local departure = endpoint.x1 ~= nil
                        Add(part, i, endpoint.kind .. (departure and "-depart" or "-arrive"), endpoint.from,
                            endpoint.reviewSource, endpoint.x1 or endpoint.x2, endpoint.y1 or endpoint.y2)
                    end
                end
            end
            for _, m in ipairs(part.unplaced) do Moment(part, nil, m) end
        end
    end
    local function Landing(step)
        return (step.kind == "flight-arrive" or step.kind == "boat-arrive")
            and step.source and type(step.source.from) == "number" and step.source.from < step.t or false
    end
    table.sort(steps, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        -- When an earlier trip lands in the same second as the next road
        -- begins, its known destination anchors the start of that road.
        local aLands, bLands = Landing(a), Landing(b)
        if aLands ~= bLands then return aLands end
        local ag, bg = a.moment and a.moment.guid or "", b.moment and b.moment.guid or ""
        if ag ~= bg then return ag < bg end
        return a.order < b.order
    end)
    local endAt, endVisit, endX, endY
    for _, step in ipairs(steps) do
        local arrival = step.kind == "flight-arrive" or step.kind == "boat-arrive"
        local geometry = arrival or step.kind == "flight-depart" or step.kind == "boat-depart"
            or step.road or step.kind == "road-end" or step.kind == "stop" or step.kind == "dungeon"
        if geometry then
            if endAt and step.x and not arrival then
                -- Road coordinates are packed in thousandths. A recorded
                -- stay reaching the next stroke covers the intervening time.
                step.gap = endAt < step.t or endVisit ~= step.visitIndex or (endAt == step.t
                    and (math.abs(endX - step.x) > .0005 or math.abs(endY - step.y) > .0005))
            end
            if step.x then
                endAt, endVisit, endX, endY = step.to or step.t, step.visitIndex, step.x, step.y
                if step.road then
                    local pts = ns.Journey.Points(step.road)
                    endAt, endX, endY = step.road.to, pts[#pts - 1], pts[#pts]
                end
            else
                endAt = nil
            end
        end
    end
    visits.reviews[outing] = steps
    return steps
end
