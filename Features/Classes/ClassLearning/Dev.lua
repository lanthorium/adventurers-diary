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

frame:SetScript("OnEvent", function(_, event, spellID, line, guild)
    local spell = Learning.TrackedSpell()
    if not spell then return end
    if event == "SPELLS_CHANGED" then
        Note(event, spell)
    elseif ns.Plain(spellID) == spell then
        local label = ("%s line=%s guild=%s"):format(event, tostring(ns.Plain(line)), tostring(ns.Plain(guild)))
        Note(label, spell)
        local probe = lines
        ns.After(1, function()
            if lines == probe and Learning.TrackedSpell() == spell then Note("after learning event", spell) end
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
        local spell = Learning.TrackedSpell()
        if spell then Note("baseline", spell) end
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
