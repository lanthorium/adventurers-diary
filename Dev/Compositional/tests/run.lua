local root, baseline = arg[1] or ".", arg[2] or "../baseline"
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local passed, failed = 0, 0
local function Test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("PASS " .. name)
    else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function Env(locale)
    local ns = H.New(root, baseline, locale)
    local j, phase, stop = H.Environment()
    return ns, j, phase, stop
end
local function Facts(ns, j, phase, beats)
    local prepared, trace = ns.CompositionalMeaning.Prepare(beats, ns.ownGUID, j, phase)
    return prepared, trace
end
local function Read(ns, j, phase, beats)
    return ns.UI.JourneyText.Narrative.Compose(beats, ns.ownGUID, nil, j, nil, phase)
end
local function Triplet(ns)
    return { H.Beat(ns, "herbalism", 20000, "Silverleaf"), H.Beat(ns, "craft", 20020, "Linen Bandage"), (H.Beat(ns, "level", 20040, "12")) }
end
local function Contains(s, n) assert(s:find(n, 1, true), "missing " .. n .. " in " .. s) end

Test("three actual-schema domain adapters share one discourse plan", function()
    local n,j,p = Env(); local ps = Read(n,j,p,Triplet(n)); assert(#ps == 1 and #ps[1].group == 3 and #ps[1].claims == 3)
    Contains(ps[1].text, "After picking Silverleaf and making one Linen Bandage")
end)
Test("unchanged production compositor exhibits the constructed regression", function()
    local n,j,p = Env(); assert(#n.CompositionalMeaning.OriginalCompose(Triplet(n),n.ownGUID,nil,j,nil,p)==3)
end)
Test("first-person coordination needs no participant inference", function()
    local n,j,p = Env(); local b = Triplet(n); b[1].records[1].party = { "Player-Other" }
    local s=H.Text(Read(n,j,p,b)); assert(not s:find("We ") and not s:find("together")); Contains(s,"I reached")
end)
Test("source tables are not mutated by projection or planning", function()
    local n,j,p = Env(); local b=Triplet(n); local r=b[1].records[1]; local prior={}
    for k,v in pairs(r) do prior[k]=v end
    Facts(n,j,p,b); for k,v in pairs(r) do assert(prior[k]==v) end; for k,v in pairs(prior) do assert(r[k]==v) end
end)
Test("set aggregation preserves all source assertions without tap counts", function()
    local n,j,p=Env();local b={}
    for i=1,5 do b[i]=H.Beat(n,"herbalism",20000+i,"Silverleaf") end
    local ps=Read(n,j,p,b);assert(#ps==1 and #ps[1].claims==5);assert(select(2,ps[1].text:gsub("Silverleaf",""))==1)
end)
Test("exact product quantities add without inventing provenance", function()
    local n,j,p=Env(); local a=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2,itemID=1})
    local b=H.Beat(n,"craft",20010,"Linen Bandage",{quantity=3,itemID=1})
    local s=H.Text(Read(n,j,p,{a,b})); Contains(s,"five Linen Bandages");assert(not s:find("from "))
end)
Test("same name and different product identity are not summed", function()
    local n,j,p=Env(); local a=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2,itemID=1})
    local b=H.Beat(n,"craft",20010,"Linen Bandage",{quantity=3,itemID=2})
    local s=H.Text(Read(n,j,p,{a,b}));assert(not s:find("five Linen")); Contains(s,"two Linen"); Contains(s,"three Linen")
end)
Test("exact duplicated assertions are not counted twice", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2})
    local level = H.Beat(n, "level", 20040, "12")
    local ps = Read(n, j, p, { b, H.Copy(b), level })
    assert(#ps[1].claims == 2)
    Contains(ps[1].text, "two Linen")
end)
Test("conflicting identity rejects a rich composition", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2});local c=H.Copy(b);c.records[1].quantity=7
    local _,trace=Facts(n,j,p,{b,c});assert(trace.transformed==0);assert(trace.rejected[1].reason=="conflicting-identity")
end)
Test("failed harvest retains the established writer", function()
    local n,j,p=Env();local b=H.Beat(n,"herbalism",20000,"Silverleaf",{outcome="interrupted"})
    local out,t=Facts(n,j,p,{b});assert(out[1]==b and t.transformed==0)
end)
Test("notable gathering cannot be flattened into routine work", function()
    local n,j,p=Env();local b=H.Beat(n,"mining",20000,"Copper Vein",{yield={{notable=true}}})
    assert(select(2,Facts(n,j,p,{b})).transformed==0)
end)
Test("item-copy biography is left with its existing domain writer", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Copper Bracers",{itemGUID="Item-Copy-1"})
    assert(select(2,Facts(n,j,p,{b})).transformed==0)
end)
Test("historical first-use and returned catch remain specialized", function()
    for _,extra in ipairs({{first=true},{firstRecipe=true},{returned="moved"}}) do
        local n,j,p=Env();local b=H.Beat(n,"fish",20000,"Raw Longjaw Mud Snapper",extra)
        assert(select(2,Facts(n,j,p,{b})).transformed==0)
    end
end)
Test("foreign actor is not projected into first person", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Linen Bandage",{me="Player-Other"})
    local _,t=Facts(n,j,p,{b}); assert(t.transformed==0 and t.rejected[1].reason=="identity")
end)
Test("shared-book scope cannot be silently changed", function()
    local n,j,p=Env();p.me="Player-Other"; assert(select(2,Facts(n,j,p,Triplet(n))).reason=="missing-reading-scope")
end)
Test("unknown observations are discourse barriers, not discarded", function()
    local n,j,p=Env();local b=Triplet(n);table.insert(b,2,(H.Beat(n,"unknown",20010,"Mira joined the party.")))
    local ps=Read(n,j,p,b);assert(#ps==3);Contains(H.Text(ps),"Mira joined the party.")
end)
Test("player-authored passage is verbatim and isolated", function()
    local n,j,p=Env();local b=Triplet(n);b[2].authored=true;b[2].text="I wanted a quiet evening."
    local ps=Read(n,j,p,b);assert(#ps==3 and ps[2].text==b[2].text)
end)
Test("record-level custom material never becomes automatic semantics", function()
    for _,flag in ipairs({"custom","inserted","customOf"}) do
        local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Linen Bandage",{[flag]=true})
        assert(select(2,Facts(n,j,p,{b})).transformed==0)
    end
end)
Test("encounter annotation protects an existing beat", function()
    local n,j,p=Env();local b=Triplet(n); n.notesByID={[b[2].id]={at=20020}}
    assert(#Read(n,j,p,b)==3)
end)
Test("intervening note prevents cross-note fusion", function()
    local n,j,p=Env();n.notes={{at=20015}};assert(#Read(n,j,p,Triplet(n))==2)
end)
Test("same location without a retained stop is insufficient", function()
    local n,j,p=Env();j.stops={};local b=Triplet(n);assert(select(2,Facts(n,j,p,b)).transformed==0)
end)
Test("two visits to the same named place remain independent", function()
    local n,j,p,stop=Env();stop.to=20015
    j.stops[2]={kind="stop",from=20015,to=22000,mapID=1,subZone="Sentinel Hill"}
    assert(#Read(n,j,p,Triplet(n))==2)
end)
Test("different known subzones are not silently merged", function()
    local n,j,p=Env();local b=Triplet(n);b[2].records[1].subZone="The Crossroads";assert(#Read(n,j,p,b)==3)
end)
Test("arrival stays outside a certified new sentence span", function()
    local n,j,p=Env();local b=Triplet(n)
    table.insert(b,1,{id="arrival",at=19999,order=0,priority=20,text="I reached Sentinel Hill.",arrival={mapID=1,t=19999},records={}})
    local ps=Read(n,j,p,b);assert(#ps==2);assert(ps[2].claims[1].words==ps[2].text and ps[2].claims[1].span==nil)
end)
Test("equal timestamps do not license after", function()
    local n,j,p=Env();local a=H.Beat(n,"craft",20000,"Linen Bandage");local b=H.Beat(n,"level",20000,"12")
    local s=H.Text(Read(n,j,p,{a,b}));assert(not s:find("After"));Contains(s,"and reached")
end)
Test("overlapping action intervals cannot imply a sequence", function()
    local n,j,p=Env();local a=H.Beat(n,"craft",20000,"Linen Bandage",{endedAt=20030});local b=H.Beat(n,"level",20020,"12")
    assert(#Read(n,j,p,{a,b})==2)
end)
Test("exclusive end boundary excludes a new semantic assertion", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",p.to,"Linen Bandage")
    local _,t=Facts(n,j,p,{b});assert(t.transformed==0 and t.rejected[1].reason=="time")
end)
Test("05:00 date ownership is not crossed by a composition", function()
    local n=H.New(root,baseline);local j,p,stop=H.Environment(18000)
    stop.from=17000;stop.to=19000;p.from=17000;p.to=19000
    local a=H.Beat(n,"craft",17999,"Linen Bandage");local b=H.Beat(n,"level",18000,"12")
    assert(#Read(n,j,p,{a,b})==2)
end)
Test("optional knowledge cutoff rejects future observed assertions", function()
    local n,j,p=Env();p.knowledgeAt=20100;local b=H.Beat(n,"craft",20000,"Linen Bandage",{observedAt=20200})
    local _,t=Facts(n,j,p,{b});assert(t.transformed==0 and t.rejected[1].reason=="future-knowledge")
end)
Test("ordinary repeated actions do not invent milestones or emotions", function()
    local n,j,p=Env();local b={};for i=1,7 do b[i]=H.Beat(n,"craft",20000+i*10,"Linen Bandage",{itemID=1}) end
    local s=H.Text(Read(n,j,p,b)):lower()
    for _,word in ipairs({"finally","because","together","again","first","proud","decided","prepared"}) do assert(not s:find(word,1,true)) end
end)
Test("every composed assertion binds its shared location context", function()
    local n,j,p,stop=Env();local ps=Read(n,j,p,Triplet(n))
    for _,c in ipairs(ps[1].claims) do assert(c.sources[#c.sources].record==stop) end
end)
Test("all coordinated facts share the exact same span object", function()
    local n,j,p=Env();local ps=Facts(n,j,p,Triplet(n));local s=ps[1].claims[1].span
    for _,c in ipairs(ps[1].claims) do assert(c.span==s and ps[1].text:sub(s.first,s.last)==c.words) end
end)
Test("UTF-8 labels have byte-accurate binding ranges", function()
    local n,j,p=Env();local a=H.Beat(n,"quest",20000,"Échos du passé");local b=H.Beat(n,"level",20020,"12")
    local ps=Facts(n,j,p,{a,b});for _,c in ipairs(ps[1].claims) do assert(c.span.text:sub(c.span.first,c.span.last)==c.words) end
end)
Test("unsupported rich morphology falls back without dropping the beat", function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,string.rep("long-name-",21))
    local out,t=Facts(n,j,p,{b});assert(out[1]==b and t.transformed==0)
end)
Test("beat budget degrades to the original input, not a truncated diary", function()
    local n,j,p=Env();local b={};for i=1,257 do b[i]=H.Beat(n,"craft",20000+i,"Linen Bandage") end
    local out,t=Facts(n,j,p,b);assert(out==b and #out==257 and t.reason=="beat-budget")
end)
Test("local work is bounded by the assertion and candidate caps", function()
    local n,j,p=Env();local b={};for i=1,24 do b[i]=H.Beat(n,i%2==0 and "craft" or "herbalism",20000+i*5,i%2==0 and "Linen Bandage" or "Silverleaf") end
    local out,t=Facts(n,j,p,b);assert(#out>=3)
    for _,g in ipairs(t.groups) do assert(g.assertions<=8 and g.candidates<=96 and g.beamPeak<=4) end
end)
Test("deterministic replays ignore unrelated table allocation", function()
    local n,j,p=Env();local b=Triplet(n);local first=H.Text(Read(n,j,p,H.Copy(b)))
    for i=1,40 do local unused={i=i};assert(H.Text(Read(n,j,p,H.Copy(b)))==first) end
end)
Test("reading order has no persistent discourse side effects", function()
    local n,j,p=Env();local a=Triplet(n);local before=H.Text(Read(n,j,p,H.Copy(a)))
    Read(n,j,p,{(H.Beat(n,"quest",20100,"A New Errand"))});assert(H.Text(Read(n,j,p,H.Copy(a)))==before)
end)
Test("generation change fences in-flight preparation", function()
    local n,j,p=Env();n.CompositionalMeaning.Register("invalidation-probe",function(b)
        if b.invalidate then n.wipeGeneration=n.wipeGeneration+1 end
    end)
    local b={(H.Beat(n,"unknown",20000,"An independent observation."))};b[1].invalidate=true
    local out,t=Facts(n,j,p,b);assert(out==nil and t.reason=="invalidated")
end)
Test("a new domain needs lexical and fact contracts, not a pairwise writer", function()
    local n,j,p=Env();local M=n.CompositionalMeaning
    M.English.Register("test.repair",{past="repaired %s",ing="repairing %s"})
    M.Register("heldout-repair",function(b,scope)
        if not b.repair then return end
        local r=b.records[1]
        return {{id=r.diaryRecordID,predicate="equipment.repaired",verb="test.repair",actor=scope.owner,startAt=r.t,at=r.t,
            location=r,object={id="equipment",label="my equipment"},salience=30,sources={{record=r,fields={"t","mapID","subZone"}}}}}
    end)
    local a=H.Beat(n,"unknown",20000,"I repaired my equipment.");a.repair=true
    local b=H.Beat(n,"herbalism",20010,"Silverleaf");local c=H.Beat(n,"level",20020,"12")
    local ps=Read(n,j,p,{a,b,c});assert(#ps==1 and #ps[1].claims==3);Contains(ps[1].text,"repairing my equipment")
end)
Test("aggregation ablation keeps quantities separate",function()
    local n,j,p=Env();local a=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2,itemID=1});local b=H.Beat(n,"craft",20010,"Linen Bandage",{quantity=3,itemID=1})
    local out=n.CompositionalMeaning.Prepare({a,b},n.ownGUID,j,p,{noAggregation=true});assert(not out[1].text:find("five Linen"))
end)
Test("realization ablation retains separate finite clauses",function()
    local n,j,p=Env();local out=n.CompositionalMeaning.Prepare(Triplet(n),n.ownGUID,j,p,{noFusion=true});assert(select(2,out[1].text:gsub("%.",""))==3)
end)
for _,locale in ipairs({"deDE","frFR","esES","itIT","ruRU","ptBR","zhCN","zhTW","plPL","koKR"}) do
    Test("unchanged fallback path: "..locale,function()
        local n,j,p=Env(locale);local b=Triplet(n)
        local old=n.CompositionalMeaning.OriginalCompose(H.Copy(b),n.ownGUID,nil,j,nil,p)
        assert(H.Text(Read(n,j,p,H.Copy(b)))==H.Text(old))
    end)
end
Test("explicit disable preserves original composition",function()
    local n,j,p=Env();n.CompositionalMeaning.enabled=false;assert(#Read(n,j,p,Triplet(n))==3)
end)
Test("publisher can bind immutable units after later context is added",function()
    local n,j,p=Env();local ps=Read(n,j,p,Triplet(n));local c=ps[1].claims
    assert(c[1].span==nil and c[1].unit==c[2].unit and c[2].unit==c[3].unit)
end)
Test("an optional provider failure falls back to the original writer",function()
    local n,j,p=Env();n.CompositionalMeaning.Register("bad-provider",function() error("deliberate test") end)
    local stop = H.Beat(n, "unknown", 20000, "I stopped at Sentinel Hill.")
    local level = H.Beat(n, "level", 20040, "12")
    local b = { stop, level }
    assert(H.Text(Read(n,j,p,b))==H.Text(n.CompositionalMeaning.OriginalCompose(b,n.ownGUID,nil,j,nil,p)))
    assert(n.CompositionalMeaning.failures==1)
end)
Test("plain native hand-in contract participates without a special pair",function()
    local n,j,p=Env();local a=H.Beat(n,"quest",20000,"A Small Delivery");local b=H.Beat(n,"craft",20020,"Linen Bandage")
    local ps=Read(n,j,p,{a,b});assert(#ps==1 and #ps[1].claims==2)
end)
Test("retry, recipient and witnessed hand-ins keep their established meanings",function()
    for _,flag in ipairs({"retryCount","handInNpcID","handInNpcName"}) do
        local n,j,p=Env();local b=H.Beat(n,"quest",20000,"A Small Delivery",{[flag]=1})
        assert(select(2,Facts(n,j,p,{b})).transformed==0)
    end
end)
Test("unknown quest construction cannot be silently reduced",function()
    local n,j,p=Env();local b=H.Beat(n,"quest",20000,"A Small Delivery");b.claims[1].form="unrecognized-rich-claim"
    assert(select(2,Facts(n,j,p,{b})).transformed==0)
end)
Test("paired item names receive a countable measure",function()
    local n,j,p=Env();local b=H.Beat(n,"craft",20000,"Copper Bracers")
    local level = H.Beat(n, "level", 20040, "9")
    local words = H.Text(Read(n, j, p, { b, level }))
    Contains(words, "one pair of Copper Bracers")
    Contains(words, "I reached level 9")
end)
Test("mining names receive an article without counting repeated nodes",function()
    local n,j,p=Env();local b=H.Beat(n,"mining",20000,"Copper Vein")
    local level = H.Beat(n, "level", 20040, "12")
    Contains(H.Text(Read(n, j, p, { b, level })), "mining a Copper Vein")
end)
Test("untyped skinning subjects retain the domain writer",function()
    local n,j,p=Env();local b=H.Beat(n,"skinning",20000,"A Named Beast")
    assert(select(2,Facts(n,j,p,{b})).transformed==0)
end)
Test("later-added context is ordered before the composition decision", function()
    local n, j, p = Env()
    local a = H.Beat(n, "craft", 20000, "Linen Bandage")
    local b = H.Beat(n, "level", 20040, "12")
    local context = H.Beat(n, "unknown", 20020, "I spoke to the innkeeper.")
    local paragraphs = Read(n, j, p, { a, b, context })
    assert(#paragraphs == 3 and paragraphs[2].text == context.text)
end)
Test("composition preserves an existing feature pair at the boundary", function()
    local n, j, p = Env()
    local first = H.Beat(n, "craft", 20000, "Rough Weightstone", { first = true })
    local repeatCraft = H.Beat(n, "craft", 20020, "Rough Sharpening Stone")
    local level = H.Beat(n, "level", 20040, "12")
    local function ComposeCrafts() return "I made both kinds at Sentinel Hill." end
    first.compose, repeatCraft.compose = ComposeCrafts, ComposeCrafts
    first.join = function() return true end
    local paragraphs = Read(n, j, p, { first, repeatCraft, level })
    assert(#paragraphs == 2 and paragraphs[1].text == "I made both kinds at Sentinel Hill.")
end)
Test("dense passages defer additional composition without losing evidence",function()
    local n,j,p=Env();local b={}
    for i=1,64 do b[i]=H.Beat(n,i%2==0 and "craft" or "herbalism",20000+i,i%2==0 and "Linen Bandage" or "Silverleaf") end
    local out,t=Facts(n,j,p,b);assert(t.attemptedAssertions<=16 and t.deferred==48)
    local seen={}
    for _,beat in ipairs(out) do for _,member in ipairs(beat.members or {beat}) do seen[member.id]=true end end
    for _,beat in ipairs(b) do assert(seen[beat.id],"no original beat discarded") end
end)
Test("default planner keeps one prefix state; wider search remains explicit",function()
    local n,j,p=Env();local prepared,t=n.CompositionalMeaning.Prepare(Triplet(n),n.ownGUID,j,p)
    assert(t.groups[1].beamPeak==1 and t.groups[1].search=="single-state-prefix")
    local other,w=n.CompositionalMeaning.Prepare(Triplet(n),n.ownGUID,j,p,{fullSearch=true})
    assert(w.groups[1].search=="last-form-dp" and prepared[1].text==other[1].text)
end)
Test("temporal subordination cannot share a foreign subject",function()
    local n=H.New(root,baseline)
    local licenses=n.CompositionalMeaning.Licenses({{actor="A",startAt=1,at=1},{actor="B",startAt=2,at=2}}, {})
    assert(not licenses.coordinate and not licenses.after)
end)
Test("native batch-craft certificate participates without losing its predicate", function()
    local n,j,p=Env();local a,r=H.Beat(n,"craft",20000,"Linen Bandage",{quantity=2,itemID=1})
    a.claims[1].form="recorded-craft-at-place"
    a.craftPlace="at Sentinel Hill";a.compose=function() error("old pair must not rewrite a new unit") end
    local b=H.Beat(n,"level",20020,"12")
    local ps=Read(n,j,p,{a,b});assert(#ps==1 and ps[1].claims[1].predicate=="work.made")
    Contains(ps[1].text,"making two Linen Bandages")
end)
Test("native recipe-learning certificate preserves recipe.learned", function()
    local n,j,p=Env();local a=H.Beat(n,"learn",20000,"Linen Bandage")
    a.claims[1].predicate="recipe.learned";a.claims[1].form="recorded-recipe-learning"
    local b=H.Beat(n,"craft",20020,"Linen Bandage")
    local ps=Read(n,j,p,{a,b});assert(#ps==1 and ps[1].claims[1].predicate=="recipe.learned")
end)
Test("native generic fishing activity is not relabelled as an exact catch", function()
    local n,j,p=Env();local a=H.Beat(n,"fish",20000,"Raw Brilliant Smallfish")
    a.claims[1].predicate="fishing.activity";a.claims[1].form="recorded-fishing"
    assert(select(2,Facts(n,j,p,{a})).transformed==0)
end)
Test("workmanship certificate must cover the exact beat and source", function()
    for _,change in ipairs({"words","record","collection"}) do
        local n,j,p=Env();local a=H.Beat(n,"craft",20000,"Linen Bandage")
        if change=="words" then a.claims[1].words="I made something else."
        elseif change=="record" then a.claims[1].sources[1].record={}
        else a.claims[1].sources[1].collection="nested" end
        assert(select(2,Facts(n,j,p,{a})).transformed==0)
    end
end)
print(string.format("RESULT %d passed; %d failed (%s host; mocked client boundary)",passed,failed,_VERSION))
if failed>0 then os.exit(1) end
