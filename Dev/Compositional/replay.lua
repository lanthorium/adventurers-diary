-- Run from package root: texlua candidate/Dev/Compositional/replay.lua candidate baseline
-- This is a COMPONENT replay. Feature clauses are constructed; the unchanged
-- production Narrative.Compose and the new compositor are executed, not imitated.
local root, baseline = arg[1] or ".", arg[2] or "../baseline"
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local function Json(v)
    if v == nil then return "null" end
    if type(v) == "boolean" or type(v) == "number" then return tostring(v) end
    if type(v) == "string" then return '"' .. v:gsub('[%z\1-\31\\"]', function(c)
        local codes = { ['"']='\\"', ['\\']='\\\\', ['\n']='\\n', ['\r']='\\r', ['\t']='\\t' }
        return codes[c] or string.format('\\u%04x',c:byte()) end) .. '"' end
    local array,n = true,0
    for k in pairs(v) do n=n+1;if type(k)~="number" then array=false end end
    if array and n==#v then
        local a={};for i,x in ipairs(v) do a[i]=Json(x) end;return "["..table.concat(a,",").."]"
    end
    local keys={};for k in pairs(v) do keys[#keys+1]=k end;table.sort(keys)
    local a={};for i,k in ipairs(keys) do a[i]=Json(k)..":"..Json(v[k]) end;return "{"..table.concat(a,",").."}"
end
local function Build(c)
    local n=H.New(root,baseline)
    local j,p,stop=H.Environment(c.epoch)
    p.from=c.epoch-5*3600;p.to=p.from+86400
    stop.from=c.epoch-100;stop.to=c.epoch+500
    if c.noStop then j.stops={} end
    if c.twoStops or c.separateVisits then
        local other=H.Copy(stop);other.from=c.epoch+500;other.to=c.epoch+2000;other.diaryRecordID=other.diaryRecordID.."-second"
        if c.twoStops then other.mapID=2;other.subZone="Lakeshire" end
        j.stops[2]=other
    end
    if c.allLakeshire then stop.mapID=2;stop.subZone="Lakeshire" end
    local b={}
    for i,e in ipairs(c.events) do
        local extras={}
        for _,k in ipairs({"quantity","itemID","recipeID","mapID","subZone","me","itemGUID","first"}) do extras[k]=e[k] end
        if e.endOffset then extras.endedAt=c.epoch+e.endOffset end
        if e.notableYield then extras.yield={{notable=true}} end
        -- Stable fictional identities across every experimental condition.
        -- The harness serial is only an allocation convenience, not evidence.
        extras.itemID=extras.itemID or (100000+i)
        extras.recipeID=extras.recipeID or (200000+i)
        local beat,r=H.Beat(n,e.kind,c.epoch+e.offset,e.label,extras)
        beat.id,r.diaryRecordID=c.id..":"..i,c.id..":"..i
        beat.order=i
        if r.site then r.site="site:"..c.id..":"..i end
        if e.kind=="quest" then r.questID=e.questID or (300000+i);beat.quest.id=r.questID end
        if e.authored then beat.authored=true end
        -- Equal evidence on both sides, including exact quantities and places.
        -- These are CONSTRUCTED feature clauses, not a reconstruction of every
        -- feature-specific upstream aggregation and exceptional writer.
        local where=" at "..r.subZone
        if e.kind=="craft" or e.kind=="fish" then
            local q=r.quantity;local noun=n.UI.JourneyText.ItemWord(q,e.label)
            beat.text="I "..(e.kind=="craft" and "made " or "caught ")..(q==1 and "one" or tostring(q)).." "..noun..where.."."
        elseif e.kind=="herbalism" or e.kind=="mining" or e.kind=="skinning" then
            beat.text="I "..(e.kind=="herbalism" and "picked " or e.kind=="mining" and "mined " or "skinned ")..e.label..where.."."
        elseif e.kind=="level" then beat.text="I reached level "..e.label..where.."."
        elseif e.kind=="learn" then beat.text="I learned "..e.label..where.."."
        elseif e.kind=="quest" then
            beat.text="I turned in “"..e.label.."”"..where.."."
            beat.quest.place=n.UI.JourneyText.Narrative.Place(r)
        end
        beat.text=e.baselineText or beat.text
        for _,claim in ipairs(beat.claims or {}) do claim.words=beat.text end
        b[#b+1]=beat
    end
    return n,j,p,b
end
local modes={
    {id="baseline",label="Unmodified production compositor / constructed feature clauses"},
    {id="semantics-only",options={noAggregation=true,noFusion=true}},
    {id="aggregation-only",options={noFusion=true}},
    {id="no-aggregation",options={noAggregation=true}},
    {id="coordination-only",options={simple=true}},
    {id="wide-search",options={fullSearch=true}},
    {id="full"},
}
local report={schema=1,execution="Lua component replay with mocked client/history boundaries",
    baseline="Unmodified pinned Narrative.Compose consuming constructed feature beats. NOT the full previous addon writer.",
    warning="Existing upstream feature aggregation is not exercised. Repetition reductions here do not establish superiority over the complete production writer.",
    heldout="Frozen after initial implementation; not independent or blind human evaluation.",cases={}}
for _,split in ipairs({"development","held-out","new-48-date"}) do
    local cases=assert(loadfile(root.."/Dev/Compositional/fixtures/"..split..".lua"))()
    for _,c in ipairs(cases) do
        local entry={id=c.id,title=c.title,date=c.date,split=split,evidence=c.events,readings={}}
        local evidenceSignature
        for _,mode in ipairs(modes) do
            local n,j,p,b=Build(c)
            local resolved={}
            for i,beat in ipairs(b) do resolved[i]={id=beat.id,at=beat.at,text=beat.text,record=beat.records[1]} end
            local signature=Json(resolved)
            assert(not evidenceSignature or evidenceSignature==signature,"Unequal evidence across conditions: "..c.id)
            evidenceSignature=signature
            entry.resolvedEvidence=resolved
            local prepared,trace
            if mode.id=="baseline" then
                prepared,trace=b,{reason="unmodified-baseline-no-preparation",transformed=0,input=#b,groups={},rejected={}}
            else prepared,trace=n.CompositionalMeaning.Prepare(b,n.ownGUID,j,p,mode.options) end
            local paragraphs
            if mode.id=="baseline" then paragraphs=n.CompositionalMeaning.OriginalCompose(b,n.ownGUID,nil,j,nil,p)
            elseif mode.id=="full" then paragraphs=n.UI.JourneyText.Narrative.Compose(b,n.ownGUID,nil,j,nil,p)
            else paragraphs=n.CompositionalMeaning.OriginalCompose(prepared,n.ownGUID,nil,j,nil,p) end
            local claims,forms,fragments=0,{},{}
            for i,paragraph in ipairs(paragraphs) do
                fragments[i]=paragraph.text
                for _,claim in ipairs(paragraph.claims or {}) do
                    if claim.form:find("^compositional%-") then claims=claims+1;forms[claim.form]=(forms[claim.form] or 0)+1 end
                end
            end
            entry.readings[mode.id]={text=H.Text(paragraphs),paragraphs=fragments,
                compositionalClaims=claims,forms=forms,trace=trace}
        end
        report.cases[#report.cases+1]=entry
    end
end
io.write(Json(report),"\n")
