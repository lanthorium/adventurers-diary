local root, baseline = arg[1] or ".", arg[2] or "../baseline"
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local passed=0
local function Setup(rows)
    local n=H.New(root,baseline);local sources,erased={},{}
    n.db={publishedBook={owners={}}};n.Touch=function() end;n.Fire=function() end;n.RegisterStore=function() end
    n.History={Resolver=function() return function(ref) return sources[ref] end end,
        Version=function(_,ref) if sources[ref] then return "v1","k1" end end,
        ResolveAt=function(_,ref) return sources[ref] end,
        IsErased=function(_,ref) return erased[ref] end,
        EraseRevision=function(_,ref) erased[ref],sources[ref]=true,nil end}
    n.Load(root.."/Core/PublishedBook.lua")
    local j,p,stop=H.Environment();local beats={}
    for i,row in ipairs(rows) do
        local b,r=H.Beat(n,row.kind,20000+i*20,row.label,row.extra);beats[i]=b
        sources[r.diaryRecordID]={record=r,level=b.levelMilestone and b.levelMilestone.level}
    end
    sources[stop.diaryRecordID]={record=stop}
    local B=n.PublishedBook;local paragraph=n.UI.JourneyText.Narrative.Compose(beats,n.ownGUID,nil,j,nil,p)[1]
    local refs={stop.diaryRecordID};for _,b in ipairs(beats) do refs[#refs+1]=b.records[1].diaryRecordID end
    local support,people=B.Dependencies(n.ownGUID,refs)
    local claims,complete=B.Claims(n.ownGUID,paragraph.text,paragraph.claims,support,function(r)return r.diaryRecordID end,nil,p.to)
    assert(complete)
    local block={text=paragraph.text,at=paragraph.startAt,key="block",support=support,people=people,claims=claims,claimsComplete=true,stories={}}
    local edition={title="Fictional",through=p.to,parts={{from=p.from,to=p.to,blocks={block}}}}
    assert(B.Write(n.ownGUID,"day",edition))
    return n,B,beats,edition,sources,stop
end
local function Test(name,fn) fn();passed=passed+1;print("PASS "..name) end
local products={{kind="craft",label="Linen Bandage",extra={quantity=2,itemID=1}},
    {kind="craft",label="Linen Bandage",extra={quantity=3,itemID=1}}}
local function Remaining(n,B) return B.Get(n.ownGUID,"day").parts[1].blocks end
Test("erasure recomputes an aggregate quantity from surviving receipts",function()
    local n,B,b=Setup(products);assert(Remaining(n,B)[1].text:find("five Linen",1,true))
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true)
    local rest=Remaining(n,B);assert(#rest==1 and rest[1].text:find("three Linen",1,true) and #rest[1].claims==1)
end)
Test("erasure keeps a kind summary with independent surviving evidence",function()
    local n,B,b=Setup({{kind="herbalism",label="Silverleaf"},{kind="herbalism",label="Silverleaf"}})
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true)
    assert(#Remaining(n,B)==1 and #Remaining(n,B)[1].claims==1)
end)
Test("ordinary invalidation does not use explicit source erasure repair", function()
    local n, B, beats = Setup(products)
    local ref = beats[1].records[1].diaryRecordID
    B.InvalidateSource(n.ownGUID, ref)
    assert(not n.History.IsErased(n.ownGUID, ref) and #Remaining(n, B) == 0)
end)
Test("changed survivor cannot introduce fresh evidence during forgetting",function()
    local n,B,b=Setup(products);b[2].records[1].quantity=99
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true);assert(#Remaining(n,B)==0)
end)
Test("unavailable survivor fails closed instead of guessing archive content",function()
    local n,B,b,e,s=Setup(products);s[b[2].records[1].diaryRecordID]=nil
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true);assert(#Remaining(n,B)==0)
end)
Test("unknown capsule versions use conservative original removal",function()
    local n,B,b,e=Setup(products);e.parts[1].blocks[1].claims[2].arguments.cmVersion=900
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true);assert(#Remaining(n,B)==0)
end)
Test("a repair exception cannot block erasure",function()
    local n,B,b=Setup(products);n.CompositionalMeaning.ForgetBlock=function()error("injected failure")end
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true);assert(#Remaining(n,B)==0)
end)
Test("erasing the shared stop removes all dependent prose",function()
    local n,B,b,e,s,stop=Setup(products)
    B.InvalidateSource(n.ownGUID,stop.diaryRecordID,true);assert(#Remaining(n,B)==0)
end)
Test("explicit erasure does not revise an unrelated owner's book",function()
    local n,B,b,e=Setup(products);local other=H.Copy(e)
    n.db.publishedBook.owners.Other={editions={day=other}}
    B.InvalidateSource(n.ownGUID,b[1].records[1].diaryRecordID,true)
    assert(n.db.publishedBook.owners.Other.editions.day==other)
end)
Test("publication does not retain ephemeral semantic graphs",function()
    local n,B,b,e=Setup(products)
    for _,c in ipairs(e.parts[1].blocks[1].claims) do
        for k,v in pairs(c.arguments) do assert(type(v)~="table" and type(v)~="function") end
        assert(c.beat==nil and c.unit==nil and c.span==nil)
    end
end)
print("RESULT "..passed.." publication edge cases passed (actual PublishedBook, mocked history resolver)")
