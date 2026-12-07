local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section
local bridge = "social_diary"
local note = "Keep this exactly.\n|cffffd100Čas|r"

local function Login(saved, options)
    options = options or {}
    mock.Reset()
    local loads = 0
    local loaded
    AdventurersDiaryDB = options.account
    AdventurersDiaryCharDB = options.character
    AdventurersDiaryCartographyDB = options.cartography
    local metadata = C_AddOns.GetAddOnMetadata
    C_AddOns = setmetatable({}, { __index = C_AddOns })
    C_AddOns.GetAddOnMetadata = function(name, key)
        if name == bridge and key == "X-AdventurersDiary-Migration" then return options.marker end
        return metadata(name, key)
    end
    C_AddOns.IsAddOnLoaded = function(name) return name == bridge and loaded == true end
    C_AddOns.LoadAddOn = function(name)
        Eq(name, bridge, "the migration reads the original addon's save files")
        loads = loads + 1
        if options.disabled then return nil, "DISABLED" end
        SocialDiaryDB, SocialDiaryCharDB, SocialDiaryCartographyDB = saved.account, saved.character, saved.cartography
        loaded = true
        mock.fire("ADDON_LOADED", bridge)
        return true
    end
    local ns = T.Load(true)
    mock.SetUnit("player", T.F.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    return ns, loads
end

local saved = {
    account = { schema = 4, settings = { shareDiary = false }, shared = { savedNote = note } },
    character = { schema = 2, data = { savedNote = note }, readingSources = { [17] = { text = note } } },
    cartography = { schema = 1, preferred = "modern", bindings = {} },
}

Section("the original account and character saves are available at startup")
local ns, loads = Login(saved, { marker = "1", account = {} })
Eq(loads, 1, "load the marked bridge once before opening the diary")
Check(not ns.dbReadOnly, "a compatible source opens through normal schema migration")
Eq(ns.db.savedNote, note, "the active diary retains literal text")
Eq(AdventurersDiaryDB.shared.savedNote, note, "the inactive shared diary is transferred too")
Eq(AdventurersDiaryCharDB.readingSources[17].text, note, "character reading data survives")
Eq(AdventurersDiaryCartographyDB.preferred, "modern", "map settings transfer")
ns.db.savedNote = "New note"
AdventurersDiaryDB.shared.savedNote = "New shared note"
AdventurersDiaryCharDB.readingSources[17].text = "New reading"
AdventurersDiaryCartographyDB.bindings.new = true
ns.SaveDB()
Eq(saved.character.data.savedNote, note, "new writes leave the legacy diary intact")
Eq(saved.account.shared.savedNote, note, "the inactive legacy book is independent")
Eq(saved.character.readingSources[17].text, note, "legacy character settings are independent")
Eq(saved.cartography.bindings.new, nil, "legacy cartography is independent")
Eq(saved.character.schema, 2, "schema migration only changes the new copy")

Section("reloads keep new saves and transfer each alt independently")
local current = {
    marker = "1", account = AdventurersDiaryDB, character = AdventurersDiaryCharDB,
    cartography = AdventurersDiaryCartographyDB,
}
ns, loads = Login(saved, current)
Eq(loads, 0, "an already populated destination does not reimport")
Eq(ns.db.savedNote, "New note", "new writes win after reload")
local alt = { account = saved.account, character = { data = { savedNote = "Alt diary" } } }
ns, loads = Login(alt, { marker = "1", account = current.account, cartography = current.cartography })
Eq(loads, 1, "another character still opens the bridge")
Eq(ns.db.savedNote, "Alt diary", "the alt gets its own diary on first login")
Eq(AdventurersDiaryDB.shared.savedNote, "New shared note", "the later alt cannot overwrite the shared diary")

Section("a blocked or incompatible source cannot create a competing fresh save")
ns = Login(saved, { marker = "1", disabled = true })
Check(ns.dbReadOnly, "recording pauses while an installed bridge cannot load")
Eq(AdventurersDiaryCharDB, nil, "enabling the bridge can retry on next login")
ns = Login({ character = { schema = 999 } }, { marker = "1" })
Check(ns.dbReadOnly, "an unsupported database is preserved for a compatible version")
Eq(AdventurersDiaryCharDB, nil, "an unsupported import never publishes a replacement")
ns, loads = Login(saved, { marker = "unrelated" })
Eq(loads, 0, "the original live addon is never requested as a migration bridge")
Check(not ns.dbReadOnly, "the main addon is standalone when the migration bridge is absent")

Section("a blocked bridge does not replace missing map settings for an existing diary")
local existing = { marker = "1", disabled = true, account = current.account, character = current.character }
ns = Login(saved, existing)
Check(not ns.dbReadOnly, "a missing map preference does not pause an existing diary")
Check(ns.Cartography.Store.Get().readOnly, "defaults remain readable without committing new map preferences")
Eq(AdventurersDiaryCartographyDB, nil, "missing map preferences remain eligible for import")
existing.disabled = false
Eq(ns.Cartography.Store.Get().preferred, "modern", "map settings can import once the bridge is available")

Section("the reopened diary reads the exact authored note through People")
mock.Reset()
ns = T.Boot(true)
local friend = T.F.FRIEND.guid
ns.Diary.Add(friend, { note = note })
ns.SaveDB()
local realSave = { account = AdventurersDiaryDB, character = AdventurersDiaryCharDB }
ns = Login(realSave, { marker = "1" })
Eq(ns.Diary.Get(friend).note, note, "the migrated People entry still reads the original note")
ns.Diary.Get(friend).note = "An edit in Adventurers Diary"
ns.SaveDB()
ns = Login({}, { account = realSave.account, character = realSave.character })
Eq(ns.Diary.Get(friend).note, note, "reopening the old data restores the untouched note")
