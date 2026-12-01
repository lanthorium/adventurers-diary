-- A deliberately small opt-in probe for Forever's class learning signal.
-- The existing combat probe covers cast and aura ordering separately.
local _, ns = ...
local Learning = ns.ClassLearning
local frame = CreateFrame("Frame")
local lines, first

local function Note(label, spell)
    if not lines or #lines == 24 then return end
    lines[#lines + 1] = ("%0.3f %s spell=%d known=%s"):format(GetTime() - first,
        label, spell, tostring(Learning.Known(spell)))
end

local function Snapshot(label)
    for spell in pairs(Learning.Abilities()) do Note(label, spell) end
end

frame:SetScript("OnEvent", function(_, event, spellID, line, guild)
    local spell = ns.Plain(spellID)
    if event == "SPELLS_CHANGED" then
        Snapshot(event)
    elseif Learning.Abilities()[spell] then
        local label = ("%s line=%s guild=%s"):format(event, tostring(ns.Plain(line)), tostring(ns.Plain(guild)))
        Note(label, spell)
        local probe = lines
        ns.After(1, function()
            if lines == probe and Learning.Abilities()[spell] then Note("after learning event", spell) end
        end)
    end
end)

ns.Slash.Register("spelllearnprobe", function(rest)
    if rest == "on" then
        lines, first = {}, GetTime()
        for _, event in ipairs({ "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED" }) do
            local ok = pcall(frame.RegisterEvent, frame, event)
            if not ok then ns.Print("%s unavailable", event) end
        end
        Snapshot("baseline")
    elseif rest == "off" then
        frame:UnregisterAllEvents()
        for _, line in ipairs(lines or {}) do ns.Print("%s", line) end
        lines = nil
    elseif rest == "report" then
        for _, line in ipairs(lines or {}) do ns.Print("%s", line) end
        return
    end
    ns.Print("/sd spelllearnprobe on | off | report")
end, "/sd spelllearnprobe on | off | report", { dev = true })
