-- Native emotes arrive as rendered text. Store these observations separately
-- from the shared scenes so a busy crowd cannot displace a recorded exchange.
local _, ns = ...
local Journey, Text, L, Fmt = ns.Journey, ns.UI.JourneyText, ns.L, ns.Fmt
local LIST = "gestureObservations"
local POINTED = { "player", "target", "mouseover", "focus" }
local VISIBLE_PLAYER = { visible = true, includeSelf = true }

-- English client forms for actions the reader can tell in its own voice.
-- Every other native form is still kept in the language the client sent.
-- Entries carry the kind, the client's own and third-person forms, then
-- the diary templates for the player, a gesture to them, and a bystander.
local DIRECTED = {
    { "wave", "You wave at %s", "%s waves at %s", L["I waved to %s."], L["%s waved to me."], L["%1$s waved to %2$s."] },
    { "bow", "You bow before %s", "%s bows before %s", L["I bowed to %s."], L["%s bowed to me."], L["%1$s bowed to %2$s."] },
    { "dance", "You dance with %s", "%s dances with %s", L["I danced with %s."], L["%s danced with me."], L["%1$s danced with %2$s."] },
    { "cheer", "You cheer at %s", "%s cheers at %s", L["I cheered for %s."], L["%s cheered for me."], L["%1$s cheered for %2$s."] },
    { "salute", "You salute %s with respect", "%s salutes %s with respect", L["I saluted %s."], L["%s saluted me."], L["%1$s saluted %2$s."] },
    { "hug", "You hug %s", "%s hugs %s", L["I hugged %s."], L["%s hugged me."], L["%1$s hugged %2$s."] },
    { "highfive", "You give %s a high five", "%s gives %s a high five", L["I gave %s a high five."], L["%s gave me a high five."], L["%1$s gave %2$s a high five."] },
    { "thank", "You thank %s", "%s thanks %s", L["I thanked %s."], L["%s thanked me."], L["%1$s thanked %2$s."] },
    { "point", "You point at %s", "%s points at %s", L["I pointed at %s."], L["%s pointed at me."], L["%1$s pointed at %2$s."] },
    { "kneel", "You kneel before %s", "%s kneels before %s", L["I knelt before %s."], L["%s knelt before me."], L["%1$s knelt before %2$s."] },
}
local AMBIENT = {
    { "laugh", "You laugh", "%s laughs", L["I laughed."], L["%s laughed."] },
    { "cheer-alone", "You cheer", "%s cheers", L["I cheered."], L["%s cheered."] },
    { "dance-alone", "You burst into dance", "%s bursts into dance", L["I started dancing."], L["%s started dancing."] },
    { "thank-around", "You thank everyone around you", "%s thanks everyone around them",
        L["I thanked everyone nearby."], L["%s thanked everyone nearby."] },
}
local FORMS = {}
for _, form in ipairs(DIRECTED) do FORMS[form[1]] = form end
for _, form in ipairs(AMBIENT) do FORMS[form[1]] = form end

local function Match(text, mine)
    local locale = GetLocale()
    if locale ~= "enUS" and locale ~= "enGB" then return end
    local words = text:gsub("[.!]$", "")
    local column = mine and 2 or 3
    for _, form in ipairs(AMBIENT) do
        if mine then
            if words == form[column] then return form[1] end
        else
            local args = ns.ReadString(form[column], words)
            if args then return form[1], args[1] end
        end
    end
    for _, form in ipairs(DIRECTED) do
        local args = ns.ReadString(form[column], words)
        if args then
            if mine then return form[1], nil, args[1] end
            return form[1], args[1], args[2]
        end
    end
end

local function Name(value)
    if type(value) ~= "string" or #value > 120 then return end
    value = Text.Written(value)
    if value ~= "" then return value:match("^%[(.+)%]$") or value end
end

local function SameName(a, b)
    local firstA, secondA = ns.NormalizeName(a)
    local firstB, secondB = ns.NormalizeName(b)
    return firstA and firstA == firstB and (not secondA or not secondB or secondA == secondB)
end

local function FullerName(a, b)
    local _, surname = ns.NormalizeName(a)
    return (surname and a) or b or a
end

local function ExactName(a, b)
    local firstA, surnameA = ns.NormalizeName(a)
    local firstB, surnameB = ns.NormalizeName(b)
    return firstA and firstA == firstB and surnameA == surnameB
end

local function ResolveTarget(name)
    local first, surname = ns.NormalizeName(name)
    if not first then return end
    local found, unit, ambiguous
    local function Look(token)
        if ns.Plain(UnitExists(token)) ~= true or (UnitIsVisible and ns.Plain(UnitIsVisible(token)) ~= true) then return end
        local a, b = ns.NameFromUnit(token)
        if a ~= first or (surname and surname ~= b) then return end
        local guid = ns.PlayerGUIDFromUnit(token, VISIBLE_PLAYER)
        if not guid or (found and found ~= guid) then ambiguous = true; return end
        found, unit = guid, token
    end
    ns.Units.Each(POINTED, Look)
    ns.Units.Each(ns.Units.Group(), Look)
    ns.Units.Each(ns.Units.Plates, Look)
    if not ambiguous then return found, unit end
end

local function Excluded(guid)
    if not guid or guid == ns.ownGUID then return false end
    local friends = C_FriendList
    return ns.AutoAdd.Declined(guid) or (friends and friends.IsIgnoredByGuid
        and ns.Plain(friends.IsIgnoredByGuid(guid)) == true)
end

local function Retire(record)
    local ref = ns.History.Ref(record, LIST)
    if ref and record.me then ns.PublishedBook.InvalidateSource(record.me, ref, true) end
end

local function Remove(journey, matches)
    local records, changed = Journey.List(journey, LIST)
    for i = #records, 1, -1 do
        if matches(records[i]) then
            Retire(records[i])
            table.remove(records, i)
            changed = true
        end
    end
    return changed
end

local history = Journey.RegisterList(LIST, {
    cap = 600,
    onTrim = Retire,
    historyLabel = L["Gestures"],
    forget = function(journey, guid)
        Remove(journey, function(record)
            return not guid or record.actor == guid or record.recipient == guid
        end)
    end,
    prune = function(journey, now)
        local cutoff = ns.Cutoff(now)
        Remove(journey, function(record)
            return record.t < cutoff and not ns.Diary.IsDiary(record.actor) and not ns.Diary.IsDiary(record.recipient)
        end)
    end,
})
ns.JourneyRecap.RegisterMoment("observed-gesture", { list = LIST, order = 28.1, readingOnly = true })

local function Mentions(words, name)
    if name:find("[\128-\255]") then return words:find(name, 1, true) end
    local at = 1
    while true do
        local first, last = words:find(name, at, true)
        if not first then return end
        if not words:sub(first - 1, first - 1):match("[%w\128-\255]")
            and not words:sub(last + 1, last + 1):match("[%w\128-\255]") then return true end
        at = last + 1
    end
end

local function ForgetNames(names)
    if not names or not next(names) then return end
    local changed
    for _, journey in pairs(ns.history.journey or {}) do
        if Remove(journey, function(record)
            if record.recipient then return end
            if record.targetName and names[record.targetName:lower()] ~= nil then return true end
            -- In an unparsed line a complete character name can identify
            -- a missing target. A bare word can also be the gesture's verb.
            if record.kind ~= "gesture" then return end
            local actor = (record.playerName or ""):lower()
            local words = (record.text or ""):lower()
            for name, completeName in pairs(names) do
                if completeName and name ~= actor and Mentions(words, name) then return true end
            end
        end) then changed = true end
    end
    if changed then Journey.Touch(); ns.Touch() end
end

-- Resolve aliases while the character store still has them. A raw client
-- line can name someone even when no unit was available to link that target.
ns.RegisterStore("unlinked gesture names", function(_, names) ForgetNames(names) end, function(guid)
    local character = ns.Characters.Get(guid)
    if not character then return end
    local names = {}
    for _, entry in ipairs(character.names) do
        local name = ns.JoinName(entry.first, entry.surname)
        if name then names[name:lower()] = entry.surname ~= nil end
    end
    return names
end)

ns.Slash.RegisterNameForget(function(first, surname, add)
    for _, journey in pairs(ns.history.journey or {}) do
        for _, record in ipairs(Journey.List(journey, LIST)) do
            local name = record.targetName
            if name and not record.recipient then
                local a, b = ns.NormalizeName(name:lower())
                if a == first and (not surname or b == surname) then
                    add(name, function() ForgetNames({ [name:lower()] = b ~= nil }) end)
                end
            end
        end
    end
end)

ns.OnChat("CHAT_MSG_TEXT_EMOTE", function(message, author, guid, _, _, target)
    if not (guid and ns.ownGUID and ns.db) or ns.dbReadOnly or ns.IsSecret(author) or ns.IsSecret(target) then return end
    local journey = Journey.Kept()
    local plain = ns.Plain(message)
    if not journey or type(plain) ~= "string" or plain == "" or Excluded(guid) then return end
    local text = Text.Written(ns.CutBytes(plain, 512))
    if text == "" then return end

    local kind, renderedActor, renderedTarget = Match(text, guid == ns.ownGUID)
    local actor, namedActor = Name(author), Name(renderedActor)
    if actor and namedActor and not SameName(actor, namedActor) then return end
    local actorName = FullerName(namedActor, actor) or ns.Characters.FullName(guid)
    local targetName = Name(target)
    -- Some untargeted packets echo their sender in the target name field.
    if (kind and not FORMS[kind][6]) or ExactName(targetName, actorName) or ExactName(targetName, actor) then
        targetName = nil
    end
    local recipient, unit
    if renderedTarget == "you" then
        local own = ns.JoinName(ns.NameFromUnit("player"))
        if targetName and not SameName(own, targetName) then
            kind, targetName = nil, nil
        else
            targetName, recipient = own, ns.ownGUID
        end
    else
        local namedTarget = Name(renderedTarget)
        if targetName and namedTarget and not SameName(targetName, namedTarget) then
            kind, targetName = nil, nil
        else
            targetName = FullerName(namedTarget, targetName)
        end
        if targetName then recipient, unit = ResolveTarget(targetName) end
    end
    if Excluded(recipient) then return end
    if actorName and guid ~= ns.ownGUID then
        local first, surname = ns.NormalizeName(actorName)
        ns.Characters.Observe(guid, { first = first, surname = surname })
    end
    if unit and recipient ~= ns.ownGUID then ns.Characters.ObserveUnit(unit) end
    Journey.Append(journey, LIST, { me = ns.ownGUID, actor = guid, recipient = recipient, targetName = targetName,
        playerName = actorName, text = text, kind = kind or "gesture" }, ns.Where())
end)

local function Words(record, owner)
    local form = FORMS[record.kind]
    local actor = Text.Written(ns.Characters.FullName(record.actor) or record.playerName)
    local target = Text.Written(record.targetName or ns.Characters.FullName(record.recipient))
    local mine = record.actor == owner
    if form and form[6] then
        if mine and target ~= "" then return Fmt(form[4], target) end
        if actor ~= "" then
            if record.recipient == owner then return Fmt(form[5], actor) end
            if target ~= "" then return Fmt(form[6], actor, target) end
        end
    elseif form then
        if mine then return form[4] end
        if actor ~= "" then return Fmt(form[5], actor) end
    end
    local text = record.text
    if text and target ~= "" and not Mentions(text:lower(), target:lower()) then
        return Fmt(L["%1$s (Towards %2$s)"], text, target)
    end
    return text
end

local function Claim(record, words)
    return Text.Narrative.Claim("social.observed-gesture", "native-gesture", record.t, words, {
        { record = record, fields = { "t", "actor", "recipient", "targetName", "playerName", "text", "kind" } },
    }, { actor = record.actor, recipient = record.recipient })
end

history.historyWords = function(record, row)
    local words = Words(record, row.owner)
    if words then return words, record.actor ~= row.owner and record.actor or record.recipient, { Claim(record, words) } end
end

Text.RegisterLines("observed-gesture", { at = 71.6, onlyInDetails = true, lines = function(entry, _, _, _, original)
    local lines = {}
    for _, record in ipairs((original or entry)[LIST] or {}) do
        local words = Words(record, entry.me or ns.ownGUID)
        if words then
            lines[#lines + 1] = { text = words, at = record.t, key = record.diaryRecordID, claims = { Claim(record, words) } }
        end
    end
    return #lines > 0 and lines or nil
end })
