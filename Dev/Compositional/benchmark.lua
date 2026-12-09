local root, baseline = arg[1] or ".", arg[2] or "../baseline"
local H = assert(loadfile(root .. "/tests/fixtures/CompositionalHarness.lua"))()
local function percentile(a,q) table.sort(a);return a[math.max(1,math.ceil(#a*q))] end
print("mode,beats,repetitions,median_ms,p95_ms,max_ms,uncollected_peak_delta_kib,post_gc_delta_kib,max_candidates_per_run,max_states")
for _,count in ipairs({3,8,64,256,257,4096}) do
    local ns=H.New(root,baseline);local M=ns.CompositionalMeaning
    local j,p,stop=H.Environment();stop.to=100000;p.to=100000
    local beats={}
    for i=1,count do
        local kind=({"herbalism","craft","fish","quest"})[(i-1)%4+1]
        local label=({"Silverleaf","Linen Bandage","Raw Longjaw Mud Snapper","A Small Delivery"})[(i-1)%4+1]
        beats[i]=H.Beat(ns,kind,20000+i,label)
    end
    local runs=count<=64 and 120 or 40
    for _,mode in ipairs({"prepare","compose"}) do
        -- The large fallback cost belongs to the established writer; measure it
        -- as well, rather than describing only our constant-time budget guard.
        local samples,peak,candidates,states={},0,0,0
        collectgarbage("collect");local before=collectgarbage("count")
        for rep=1,runs do
            collectgarbage("collect");local floor=collectgarbage("count")
            local t=os.clock();local out,trace
            if mode=="prepare" then out,trace=M.Prepare(beats,ns.ownGUID,j,p)
            else out=ns.UI.JourneyText.Narrative.Compose(beats,ns.ownGUID,nil,j,nil,p) end
            samples[#samples+1]=(os.clock()-t)*1000
            peak=math.max(peak,collectgarbage("count")-floor)
            for _,g in ipairs(trace and trace.groups or {}) do
                candidates=math.max(candidates,g.candidates);states=math.max(states,g.beamPeak)
            end
        end
        local maximum=0;for _,v in ipairs(samples) do maximum=math.max(maximum,v) end
        collectgarbage("collect");local after=collectgarbage("count")
        print(string.format("%s,%d,%d,%.6f,%.6f,%.6f,%.3f,%.3f,%d,%d",mode,count,runs,
            percentile(samples,.5),percentile(samples,.95),maximum,peak,after-before,candidates,states))
    end
end
print("# CPU clock; Lua 5.3 texlua; mocked client boundary. KiB is Lua allocator accounting, not process RSS or native-client peak.")
