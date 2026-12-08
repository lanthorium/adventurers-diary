-- The addon's globals for the client: the key bindings' names (Bindings.xml
-- declares the bindings, and its handlers call these) and the function the
-- addon compartment calls (the TOC's AddonCompartmentFunc). The client looks
-- them up only when a key is pressed or the compartment clicked, so nothing
-- reads them at load. What they open is elsewhere: the journal
-- (UI/Journal/Book.lua), the page to add someone on (UI/Windows/Entry.lua)
-- and the quick note (UI/Paper/NoteSheet.lua).

local addonName, ns = ...

local L = ns.L

--------------------------------------------------------------------------
-- DIA-2's keybind
--------------------------------------------------------------------------

-- The names the key bindings window shows are the reader's; the binding
-- names themselves (Bindings.xml) stay as they are.
BINDING_HEADER_ADVENTURERS_DIARY = L["Adventurers Diary"]
BINDING_NAME_SOCIALDIARY_REMEMBER = L["Remember this"]

-- With a player targeted who is not in the diary yet, the page to add them
-- on: that is the one-action case, and flow 1 ("helped me with Nagas") lives
-- on it. Anyone else -- nobody targeted, or somebody already in the diary --
-- gets a new note (ns.UI.QuickNote), with them linked on it. Creatures use
-- their own page and note. The picker is /sd remember's.
function AdventurersDiary_Remember()
    -- Only the key comes here (the macro and /sd remember open the picker):
    -- what the "Quickly Add Notes" hints count (Core/Hints.lua).
    ns.Hints.Remembered()
    local target = ns.Plain(UnitGUID("target"))
    local guid = ns.SafeGUID(target)
    if guid and ns.Plain(UnitIsPlayer("target")) and guid ~= ns.ownGUID then
        if ns.Diary.IsDiary(guid) then
            ns.UI.QuickNote(guid)
        else
            ns.UI.Remember(guid, { unit = "target", source = "keybind" })
        end
        return
    end

    local candidate = ns.UnitNoteCandidate("target", target)
    if candidate then ns.UI.Journal.Creatures.OpenNote(candidate.creature) else ns.UI.QuickNote() end
end

--------------------------------------------------------------------------
-- JNL-4's keybind, and the addon compartment
--------------------------------------------------------------------------

BINDING_NAME_SOCIALDIARY_JOURNAL = L["Open the journal"]
BINDING_NAME_SOCIALDIARY_MARK = L["Mark this moment"]
BINDING_NAME_SOCIALDIARY_MARK_PHOTO = L["Mark and take a screenshot"]

function AdventurersDiary_ToggleJournal()
    ns.UI.ToggleJournal()
end

function AdventurersDiary_MarkMoment()
    ns.UI.YourDiary.MarkMoment()
end

function AdventurersDiary_MarkPhoto()
    ns.UI.YourDiary.MarkMoment(true)
end

function AdventurersDiary_OnCompartmentClick()
    ns.UI.ToggleJournal()
end
