-- SPDX-License-Identifier: GPL-3.0-or-later
-- CPU-only plans shared by prepared artwork and field colours over the client map.
local _, ns = ...
local C = ns.Cartography
local E = {}
C.Engine = E

-- Join consecutive equal bands horizontally, then join identical runs on
-- successive rows. Band zero is also a region for Finished Map's draft wash.
local function MergeBands(width, height, step, bands, includeZero)
    local nx, ny = math.ceil(width / step), math.ceil(height / step)
    local runs, previous = {}, {}
    for row = 0, ny - 1 do
        local y, h = row * step, math.min(step, height - row * step)
        local current, start, old = {}, 0, 0
        local function close(x)
            if (old == 0 and not includeZero) or x <= start then return end
            local key = start .. ":" .. x .. ":" .. old
            local run = previous[key]
            if run then
                run.h = run.h + h
            else
                run = { x = start, y = y, w = x - start, h = h, level = old }
                runs[#runs + 1] = run
            end
            current[key] = run
        end
        for col = 0, nx - 1 do
            local level = bands[row * nx + col + 1] or 0
            if level ~= old then
                close(col * step)
                start, old = col * step, level
            end
        end
        close(width)
        previous = current
    end
    return runs
end

function E.FieldAt(snapshot, x, y, radius)
    local total, rr = 0, radius * radius
    for _,p in ipairs(snapshot.points) do
        local q=((x-p.x)^2+(y-p.y)^2)/rr
        if q<1 then total=total+p.w*(1-q)^2 end
    end
    return total
end
local function FieldRuns(snapshot, width, height, radius, step, ox, oy)
    local nx,ny=math.ceil(width/step),math.ceil(height/step)
    local values,xs,ys={},{},{}
    for x=0,nx-1 do xs[x+1]=ox+x*step+math.min(step,width-x*step)/2 end
    for y=0,ny-1 do ys[y+1]=oy+y*step+math.min(step,height-y*step)/2 end
    local rr=radius*radius
    -- Compact-support splatting: work depends on occupied cells, not every pixel × history.
    for _,p in ipairs(snapshot.points) do
        local left=math.max(0,math.floor((p.x-radius-ox)/step))
        local right=math.min(nx-1,math.floor((p.x+radius-ox)/step))
        local top=math.max(0,math.floor((p.y-radius-oy)/step))
        local bottom=math.min(ny-1,math.floor((p.y+radius-oy)/step))
        local dx={}; for x=left,right do dx[x]=(xs[x+1]-p.x)^2 end
        for y=top,bottom do
            local dy=(ys[y+1]-p.y)^2
            for x=left,right do
                local q=(dx[x]+dy)/rr
                if q<1 then
                    local i = y * nx + x + 1
                    values[i] = (values[i] or 0) + p.w * (1 - q) ^ 2
                end
            end
        end
    end
    for i, value in pairs(values) do values[i] = C.Band(value, C.FIELD_THRESHOLDS) end
    local runs = MergeBands(width, height, step, values, true)
    for _, run in ipairs(runs) do run.x, run.y = run.x + ox, run.y + oy end
    return runs
end

function E.PrecinctRuns(snapshot, precincts, width, height, step)
    local summary = C.SummarizePrecincts(snapshot, precincts)
    local nx, ny = math.ceil(width / step), math.ceil(height / step)
    local bands = {}
    for i, precinct in ipairs(precincts) do
        local level = C.Band(summary.counts[i], C.PRECINCT_THRESHOLDS)
        if level > 0 then
            local first = math.max(0, math.floor(precinct.x / step))
            local last = math.min(nx - 1, math.floor((precinct.x + precinct.w) / step))
            local top = math.max(0, math.floor(precinct.y / step))
            local bottom = math.min(ny - 1, math.floor((precinct.y + precinct.h) / step))
            for row = top, bottom do
                local y = row * step + math.min(step, height - row * step) / 2
                for col = first, last do
                    local x = col * step + math.min(step, width - col * step) / 2
                    if C.InPolygon(precinct.poly, x, y) then
                        local cell = row * nx + col + 1
                        bands[cell] = bands[cell] == nil and level or 0
                    end
                end
            end
        end
    end
    return MergeBands(width, height, step, bands, true)
end

function E.New()
    local self={cache={},order={},hits=0,builds=0}
    function self:Runs(snapshot,pack,radius,step,window)
        local left, top, right, bottom = 0, 0, pack.width, pack.height
        if window then
            -- Anchor crop edges to the chart grid so changing the viewport
            -- cannot shift the sample points that are already visible.
            left = math.max(0, math.floor(window[1] * pack.width / step) * step)
            top = math.max(0, math.floor(window[2] * pack.height / step) * step)
            right = math.min(right, math.ceil(window[3] * pack.width / step) * step)
            bottom = math.min(bottom, math.ceil(window[4] * pack.height / step) * step)
            if left >= right or top >= bottom then return {} end
        end
        local key = table.concat({ snapshot.key, pack.id, pack.revision, radius, step, left, top, right, bottom }, "|")
        local cached=self.cache[key]
        if cached then self.hits=self.hits+1; return cached end
        local runs=FieldRuns(snapshot,right-left,bottom-top,radius,step,left,top)
        self.builds=self.builds+1; self.cache[key]=runs; self.order[#self.order+1]=key
        if #self.order>3 then self.cache[table.remove(self.order,1)]=nil end
        return runs
    end
    function self:Build(pack,snapshot,style,options)
        assert(C.Style(style),"invalid style")
        options=options or {}
        local radius=options.radius or pack.radius
        local step=options.step or 3
        assert(C.Finite(radius) and radius>0 and radius<=math.max(pack.width,pack.height),"invalid radius")
        assert(C.Finite(step) and step>=1 and step%1==0,"invalid resolution")
        local plan={base=style=="finish" and "draft" or "original",commands={},style=style,
            total=snapshot.total,unassigned=0,step=step,radius=radius,coarse=snapshot.coarse,
            ignored=snapshot.ignored,items={}}
        if style=="blocks" then
            local summary=C.SummarizePrecincts(snapshot,pack.precincts)
            plan.unassigned=summary.unassigned; plan.assigned=summary.assigned
            for i,b in ipairs(pack.precincts) do
                local value=summary.counts[i]; local level=C.Band(value,C.PRECINCT_THRESHOLDS)
                if value>0 then plan.items[#plan.items+1]={name=b.name,value=value,level=level} end
                if level>0 then
                    local asset=pack.assets["block"..i.."_"..level]
                    plan.commands[#plan.commands+1]={id="block"..i.."_"..level,x=b.x,y=b.y,w=b.w,h=b.h,
                        sx=0,sy=0,sw=asset.w,sh=asset.h,alpha=1,level=level}
                end
            end
        else
            for _,v in ipairs(self:Runs(snapshot,pack,radius,step)) do
                if v.level > 0 then
                    plan.commands[#plan.commands+1]={id=style..v.level,x=v.x,y=v.y,w=v.w,h=v.h,
                        sx=v.x,sy=v.y,sw=v.w,sh=v.h,alpha=1,level=v.level}
                end
            end
        end
        table.sort(plan.items,function(a,b) if a.value~=b.value then return a.value>b.value end;return a.name<b.name end)
        return plan
    end

    function self:BuildNative(map, snapshot, style, step)
        local commands
        if style == "blocks" then
            step = step or 1
            local columns = math.ceil(map.width / step)
            local bands = {}
            for _, point in ipairs(snapshot.points) do
                local col = math.floor((point.cell % map.width) / step)
                local row = math.floor(point.cell / map.width / step)
                local index = row * columns + col + 1
                -- Coarse blocks keep the strongest recorded cell in a bucket.
                bands[index] = math.max(bands[index] or 0, C.Band(point.w, C.PRECINCT_THRESHOLDS))
            end
            commands = MergeBands(map.width, map.height, step, bands, false)
        else
            commands = self:Runs(snapshot, map, map.radius, step)
        end
        return { native = true, style = style, commands = commands, total = snapshot.total,
            cellCount = #snapshot.points, step = step }
    end
    return self
end
