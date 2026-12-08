local T = ...
local ns, mock = T.Boot(), T.mock
local Check, Eq, Section = T.Check, T.Eq, T.Section
local UI = ns.UI
local Creatures = UI.Journal.Creatures

local function Creature(id, spawn, name)
    return { guid = ("Creature-0-1-2-3-%d-%s"):format(id, spawn), name = { name }, isPlayer = false }
end

Section("Remember this opens a draft for an unfought creature")
local first = Creature(881, "1", "Saltmire Wisp")
mock.SetUnit("target", first)
AdventurersDiary_Remember()
local editor = _G.AdventurersDiaryCreatureNoteFrame
Check(editor and editor:IsShown(), "the key did not open a note about the targeted creature")
Check(editor.box:HasFocus(), "the note is not ready to write")
local words = "  It flickered by the ford.\nI drew | two trails.  "
editor.box:SetText(words)
local different = Creature(992, "1", "Mire Lantern")
mock.SetUnit("target", different)
AdventurersDiary_Remember()
Eq(editor.title:GetText(), first.name[1], "retargeting changed the subject of an open draft")
Eq(editor.box:GetText(), words, "retargeting discarded a draft")
Check(editor.feedback:GetText():find("Save or cancel", 1, true), "the blocked switch gave no feedback")
mock.SetUnit("target", first)
editor.cancel:Click()
UI.ShowJournal(nil, "creatures")
local page = Creatures.Page()
Eq(#page.index.data, 0, "cancelling the draft remembered the creature")

AdventurersDiary_Remember()
editor.box:SetText(words)
editor.save:Click()
Eq(page.index.data[1].name, "Saltmire Wisp", "the saved creature is missing from Creatures")
Eq(#page.records, 0, "the note invented an encounter")
Eq(ns.history.creatureHistory.profiles[881], nil, "a manual note went into the combat evidence collection")
Check(page.noEncounters:IsShown(), "a newly remembered creature has no empty-history state")
page.noteAction:Click()
Eq(editor.box:GetText(), words, "the note did not reappear verbatim")
editor.cancel:Click()

Section("the same species reopens the note after a reload")
ns.SaveDB()
mock.fire("ADDON_LOADED", ns.addonName)
mock.SetUnit("target", Creature(881, "2", "Saltmire Wisp"))
AdventurersDiary_Remember()
Eq(editor.box:GetText(), words, "a different spawn did not find the saved note")
editor.box:SetText("I came back at dusk.")
editor.save:Click()
Eq(#page.index.data, 1, "a second spawn created another profile")

Section("the Remember this macro can remember a creature without a note")
local second = Creature(992, "1", "Saltmire Wisp")
mock.SetUnit("target", second)
mock.SetUnit("mouseover", Creature(992, "2", "Saltmire Wisp"))
SlashCmdList.ADVENTURERSDIARY("remember")
local picker = _G.AdventurersDiaryPickerFrame
Eq(picker.rows[1].name:GetText(), "Saltmire Wisp", "the picker omitted the targeted creature")
Check(not picker.rows[2]:IsShown(), "the picker offered the same species twice")
mock.SetUnit("target", first)
picker.rows[1]:Click()
Eq(editor.box:GetText(), "", "the picker opened the new target’s note")
editor.save:Click()
Eq(#page.index.data, 2, "the other creature was not remembered without a note")
Creatures.Select(992)
Eq(#page.records, 0, "remembering a creature alone created combat history")
AdventurersDiary_Remember()
mock.SetUnit("target", second)
AdventurersDiary_Remember()
Eq(editor.box:GetText(), "", "switching from an untouched note did not open the newly targeted creature")
editor.cancel:Click()

Section("saving a note does not replace an observed encounter")
mock.fire("PARTY_KILL", ns.ownGUID, first.guid)
Creatures.Select(881)
Check(page.showingStats, "the defeat figures can appear beside a saved note")
page.statsAction:Click()
Eq(#page.records, 1, "the saved note prevented combat capture")
Eq(page.name:GetText(), ns.Style.Upper(first.name[1]), "an untargeted kill lost the remembered name")
page.noteAction:Click()
Eq(editor.box:GetText(), "I came back at dusk.", "combat capture replaced the authored note")
editor.box:SetText("")
editor.save:Click()
Eq(#page.records, 1, "clearing a note removed combat history")

Section("controller reaches creature notes from the picker and the book")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local Pad = UI.Pad
local function Press(frame, key)
    local catcher = Pad.Catcher(frame)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
mock.SetUnit("target", second)
SlashCmdList.ADVENTURERSDIARY("remember")
Eq(Pad.Top().focus:Current().row, picker.rows[1], "the controller skipped the creature in the picker")
Press(picker, "PAD1")
Check(editor:IsShown(), "controller selection did not open the creature’s note")
Eq(Pad.Top().focus:Current().control, editor.box, "the controller did not land on the note field")
Press(editor, "PAD1")
Check(editor.box:HasFocus(), "the controller could not start writing")
Press(editor, "PAD2")
Check(editor:IsShown() and not editor.box:HasFocus(), "the first Back did not stop writing")
Press(editor, "PAD2")
Check(not editor:IsShown(), "the second Back did not close the editor")
local focus = Pad.Scope("creatures").focus
Check(focus:Focus("creature:992", "index"), "the manually remembered creature is missing from controller navigation")
Press(UI.JournalFrame(), "PAD1")
Eq(focus:Current().frame, page.noteAction, "a creature without history did not lead to its note action")
Press(UI.JournalFrame(), "PAD1")
Check(editor:IsShown(), "the profile note action did not open from the controller")
editor.forget:Click()
Check(not editor:IsShown(), "forgetting a creature without a note did not close the sheet")
Eq(#page.index.data, 1, "forgetting removed the wrong creature or left the empty profile behind")
Check(focus:Focus("creature:881", "index"), "the remaining creature is missing")
Press(UI.JournalFrame(), "PAD1")
Eq(focus:Current().group, "stats", "the creature opens in its default statistics")
Press(UI.JournalFrame(), "PADDUP")
Eq(focus:Current().frame, page.noteAction, "the note action is unreachable from the statistics")

Section("restricted and non-creature targets still fall back to the people note")
mock.SetUnit("target", { guid = "Pet-0-1-2-3-77-1", name = { "Gleam" }, isPlayer = false })
AdventurersDiary_Remember()
local quick = _G.AdventurersDiaryNoteFrame
Check(quick and quick:IsShown() and not editor:IsShown(), "a pet was offered as a creature")
quick:Hide()
mock.SetUnit("target", { guid = mock.secret(second.guid), name = mock.secret("Saltmire Wisp"), isPlayer = false })
AdventurersDiary_Remember()
Check(quick:IsShown() and not editor:IsShown(), "a restricted GUID was offered as a creature")
quick:Hide()

Section("each character’s notes stay with that character and follow boss reconciliation")
local History, owner, other = ns.CreatureHistory, ns.ownGUID, T.F.GARRICK.guid
local boss = { key = "encounter:88:3", name = "Ford Keeper" }
History.Record(boss, { time = mock.now, kind = "attempt", me = owner })
local longNote = string.rep("Water. ", 285)
History.Remember(boss, longNote)
local visible = { npcID = 2211, name = "Ford Keeper" }
History.Remember(visible, words)
ns.ownGUID = other
Eq(History.Note(visible.npcID), nil, "another character could see the note")
History.Remember(visible, "I saw it after dark.")
ns.ownGUID = owner
History.Record({ key = boss.key, npcID = visible.npcID, name = visible.name },
    { time = mock.now + 1, kind = "kill", me = owner })
Eq(History.Note(boss.key), longNote .. "\n\n" .. words, "boss reconciliation lost an authored note")
Eq(History.Note(visible.npcID), History.Note(boss.key), "the old boss key and the species found different notes")
Creatures.Select(visible.npcID)
page.noteAction:Click()
Eq(editor.box:GetText(), longNote .. "\n\n" .. words, "a joined note did not reopen in full")
Check(editor.box.recorded.calls.SetMaxLetters[1] >= #editor.box:GetText(), "the editor limit cannot fit the joined note")
editor.save:Click()
ns.ForgetEverywhere(other)
Eq(History.Note(visible.npcID), longNote .. "\n\n" .. words, "forgetting another character deleted the current note")
ns.ownGUID = other
Eq(History.Note(visible.npcID), nil, "forgetting a character retained its creature note")
ns.ownGUID = owner
