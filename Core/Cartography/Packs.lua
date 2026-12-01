-- SPDX-License-Identifier: GPL-3.0-or-later
local _, ns = ...
local C = ns.Cartography
local P = {byID = {}, ordered = {}}
C.Packs = P
local function PowerOfTwo(n)
    if not C.Finite(n) or n < 1 or n % 1 ~= 0 then return false end
    while n > 1 do if n % 2 ~= 0 then return false end; n = n / 2 end
    return true
end
function P.Register(pack)
    assert(type(pack.id)=="string" and not P.byID[pack.id], "duplicate pack")
    assert(C.Finite(pack.width) and pack.width>0 and C.Finite(pack.height) and pack.height>0, "bad pack size")
    assert(type(pack.revision)=="string" and type(pack.assets)=="table", "bad manifest")
    assert(type(pack.locales)=="table" and type(pack.mapNames)=="table" and C.Finite(pack.radius) and pack.radius>0, "bad pack metadata")
    for key, asset in pairs(pack.assets) do
        assert(type(key)=="string" and type(asset.path)=="string" and not asset.path:find("%.%."), "unsafe asset path")
        for _,k in ipairs({"x","y","w","h","pw","ph"}) do assert(C.Finite(asset[k]), "invalid asset bounds") end
        assert(asset.x>=0 and asset.y>=0 and asset.w>0 and asset.h>0 and asset.x+asset.w<=asset.pw and asset.y+asset.h<=asset.ph, "asset exceeds page")
        assert(PowerOfTwo(asset.pw) and PowerOfTwo(asset.ph), "non-power-of-two page")
    end
    for _,id in ipairs({"original","draft","ivory1","ivory2","ivory3","finish1","finish2","finish3"}) do
        local a = assert(pack.assets[id], "missing plate "..id)
        assert(a.w==pack.width and a.h==pack.height, "plate dimensions differ")
    end
    for i,b in ipairs(pack.precincts or {}) do
        assert(type(b.name)=="string" and #b.poly>=3, "bad precinct")
        for _,key in ipairs({"x","y","w","h"}) do assert(C.Finite(b[key]), "bad precinct bounds") end
        assert(b.x>=0 and b.y>=0 and b.w>0 and b.h>0 and b.x+b.w<=pack.width and b.y+b.h<=pack.height, "precinct exceeds map")
        for _,p in ipairs(b.poly) do
            assert(C.Finite(p[1]) and C.Finite(p[2]) and p[1]>=b.x and p[1]<=b.x+b.w
                and p[2]>=b.y and p[2]<=b.y+b.h, "bad precinct vertex")
        end
        for level=1,3 do assert(pack.assets["block"..i.."_"..level], "missing precinct art") end
    end
    P.byID[pack.id]=pack; P.ordered[#P.ordered+1]=pack
end
function P.CanReview(pack, context)
    if type(pack)~="table" or type(context)~="table" or type(context.signature)~="string"
        or not C.Finite(context.mapID) or context.mapID<=0 or not C.Finite(context.width) or context.width<=0
        or not C.Finite(context.height) or context.height<=0 then return false,"map-unavailable" end
    if context.artwork ~= true then return false, "artwork-unavailable" end
    if not context.locale or not pack.locales[context.locale] then return false,"locale-mismatch" end
    if not pack.mapNames[context.name] then return false,"wrong-map" end
    if math.abs(context.width/context.height-pack.width/pack.height)>.015 then return false,"art-aspect-mismatch" end
    if not context.reveal then return false,"discovery-protected" end
    return true
end
function P.Resolve(context, db, requested)
    if not context or not context.signature then return nil, nil, "map-unavailable" end
    if type(db) ~= "table" or db.readOnly or type(db.bindings) ~= "table" then
        return nil, nil, "future-or-invalid-settings"
    end
    if context.artwork ~= true then return nil, nil, "artwork-unavailable" end
    local binding = db.bindings[tostring(context.mapID)]
    local pack
    if binding then
        if type(binding) ~= "table" or binding.attestation ~= "user-reviewed" then
            return nil, nil, "map-art-changed"
        end
        pack = P.byID[binding.pack]
        if not pack then return nil, nil, "map-art-changed" end
    else
        for _, candidate in ipairs(P.ordered) do
            if candidate.mapNames[context.name] then pack = candidate; break end
        end
        if not pack then return nil, nil, "unsupported-map" end
    end

    local ok, reason = P.CanReview(pack, context)
    if not ok then return nil, nil, reason end
    if not binding then return nil, nil, "needs-review" end
    if binding.revision ~= pack.revision or binding.signature ~= context.signature then
        return nil, nil, "map-art-changed"
    end
    local hasPrecincts = #(pack.precincts or {}) > 0
    local style = C.Style(requested) and requested or (hasPrecincts and "blocks" or "ivory")
    if style == "blocks" and not hasPrecincts then return nil, nil, "precincts-unavailable" end
    return pack, style
end
