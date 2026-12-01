-- One owned sound per presentation. Invalidating the generation also
-- invalidates callbacks already queued in the game timer.
local _, ns = ...

local Audio = {}
ns.UI.MemorableAudio = Audio

local generation, handle = 0

function Audio.Cancel()
    generation = generation + 1
    local old = handle
    handle = nil
    if old and type(StopSound) == "function" then pcall(StopSound, old) end
end

function Audio.Begin(canPlay)
    Audio.Cancel()
    if type(StopSound) ~= "function" or type(GetTime) ~= "function"
        or not (C_Timer and type(C_Timer.After) == "function") then return end
    local current, started = generation, GetTime()
    C_Timer.After(0.12, function()
        if current ~= generation or GetTime() - started > 0.80 or not canPlay() then return end
        if type(PlaySound) ~= "function" or not (SOUNDKIT and type(SOUNDKIT.IG_WRITE_QUEST) == "number") then return end
        local ok, played, owned = pcall(ns.Style.PlaySound, "memoryWrite")
        if ok and played == true and type(owned) == "number" then handle = owned end
    end)
end
