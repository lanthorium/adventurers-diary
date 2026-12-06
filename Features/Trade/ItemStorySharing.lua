-- Both clients confirm the same exchange from opposite sides. The request
-- carries only a receipt fingerprint; an acknowledged private offer carries
-- bounded facts for the corresponding incoming trade slot.
local _, ns = ...
local Trade = ns.Trade
local Facts = Trade.ItemStoryFacts
local Read = Facts.Read
local PREFIX, LIFE, SKEW, LIMIT = "SDTradeStory1", 15, 5, 12
local MAX_CHAPTERS = 256
local registered, generation, sequence = false, 0, 0
local exchanges = {}

local function Enabled()
    return registered and ns.db and ns.ownGUID and not ns.dbReadOnly
        and ns.SharingEnabled("shareTradeItemStories")
end

local function Allowed(guid)
    return guid ~= ns.ownGUID and not ns.AutoAdd.Declined(guid)
        and not (C_FriendList and Read(C_FriendList.IsIgnoredByGuid, guid) == true)
end

local function Send(message, target)
    local chat = C_ChatInfo
    if not chat or (chat.AreOutgoingAddonChatMessagesRestricted
        and Read(chat.AreOutgoingAddonChatMessagesRestricted) ~= false)
        or (chat.InChatMessagingLockdown and Read(chat.InChatMessagingLockdown) ~= false) then return end
    local codes = Enum and Enum.SendAddonMessageResult
    local result = Read(chat.SendAddonMessage, PREFIX, message, "WHISPER", target)
    return result == true or result == (codes and codes.Success or 0)
end

local function Token()
    sequence = sequence + 1
    return ("%09d%05d"):format(math.random(1, 999999999), sequence % 100000)
end

local function Fingerprint(context, ourSide)
    local function Side(items, money)
        local slots, words = {}, {}
        for _, item in ipairs(items or {}) do
            local key = ns.Upgrades.Key(item.link)
            if not key then return end
            slots[item.slot] = key .. "," .. item.count
        end
        for i = 1, (MAX_TRADE_ITEMS or 7) - 1 do words[i] = slots[i] or "" end
        return (money or 0) .. "/" .. table.concat(words, "/")
    end
    local given, received = Side(context.given, context.moneyGiven), Side(context.received, context.moneyReceived)
    if not (given and received) then return end
    local receipt = ourSide and (given .. "|" .. received) or (received .. "|" .. given)
    local hash = 0
    for i = 1, #receipt do hash = (hash * 131 + receipt:byte(i)) % 2147483647 end
    return tostring(hash)
end

local function Current(state)
    return state.generation == generation and Enabled() and Allowed(state.guid)
end

function Trade.OpenItemSharing(guid)
    if not (Enabled() and Allowed(guid)) then return end
    local name = ns.JoinName(ns.NameFromUnit("NPC"))
    if not name or #name > 100 or name:find("[%c%-]") then return end
    local rawName = Read(UnitName, "NPC")
    local realm = type(rawName) == "string" and rawName:match("^[^-]+%-(.+)$")
    if realm and not ns.IsRealmName(realm) then return end
    return { generation = generation, name = name, guid = guid, before = Facts.Held() }
end

function Trade.AcceptItemSharing(state, contents)
    if not (state and Current(state)) then return end
    local offers = {}
    for slot, item in pairs(Facts.Legs(contents.given)) do
        local held = state.before and state.before[item.id]
        local exact = contents.exact and contents.exact[slot]
        local copy = exact or held and held.key == item.key and held.guid
        if copy and held ~= false then
            local now = ns.Now()
            local payload, prior = Facts.ForCopy(copy, item.key, now), Facts.Onward(copy, item.key, now)
            if payload or prior then
                offers[slot] = { payload = payload, prior = prior, bagID = not exact and item.id or nil }
            end
        end
    end
    return next(offers) and offers or nil
end

local function Live(state)
    if not (Current(state) and state.row.me == ns.ownGUID and ns.Now() - state.row.time <= LIFE) then return end
    for _, row in ipairs(ns.Interactions.For(state.guid) or {}) do
        if row == state.row and ns.Custom.Read(row) == row then return true end
    end
end

local function Offers(state)
    local after
    for _, item in pairs(state.offers or {}) do
        if not item.chainDone and (not item.sent or item.nextChapter) then
            if not item.bagID then return true end
            if after == nil then after = Facts.Held() or false end
            if after and after[item.bagID] == nil then return true end
        end
    end
end

local function Request(state)
    if Live(state) and Offers(state) then
        if Send(("Q|%s|%d|%s"):format(state.token, state.row.time, state.given), state.name) then
            state.requested = true
        end
    end
end

function Trade.CompleteItemSharing(state, contents, row)
    if not (state and contents and row and Current(state)) then return end
    for i = #exchanges, 1, -1 do
        if not Live(exchanges[i]) then table.remove(exchanges, i) end
    end
    state.row, state.offers = row, contents.itemStoryOffers
    state.given = state.offers and Fingerprint(row.context, true)
    state.incoming = Facts.Legs(row.context.received)
    local after = state.before and next(state.incoming) and Facts.Held()
    for slot, item in pairs(state.incoming) do
        if state.before and state.before[item.id] ~= nil then
            state.incoming[slot] = nil
        else
            local copy = after and after[item.id]
            if copy and copy.key == item.key then item.copy = copy.guid end
        end
    end
    state.received = next(state.incoming) and Fingerprint(row.context, false)
    if not (state.given or state.received) then return end
    if #exchanges >= LIMIT then table.remove(exchanges, 1) end
    exchanges[#exchanges + 1] = state
    if state.given then
        state.token = Token()
        Request(state)
        ns.After(2, function() Request(state) end)
        ns.After(5, function() Request(state) end)
    end
end

local function Partner(state, sender)
    if sender == state.name then return true end
    local name, realm = sender:match("^([^-]+)%-(.+)$")
    return name == state.name and ns.IsRealmName(realm)
end

local function Match(sender, matches)
    local found
    for _, state in ipairs(exchanges) do
        if Partner(state, sender) and Live(state) and matches(state) then
            if found then return end
            found = state
        end
    end
    return found
end

local function Grant(sender, token, arguments)
    local at, fingerprint = arguments:match("^(%d+)|(%d+)$")
    at = tonumber(at)
    if not at then return end
    local state = Match(sender, function(entry)
        return fingerprint == entry.received and math.abs(at - entry.row.time) <= SKEW
    end)
    if not state or (state.grant and state.grant.token ~= token) then return end
    local grant = state.grant or { token = token, challenge = Token() }
    local now = ns.Now()
    if not grant.replied or now > grant.replied then
        local chapterReady = Send(("A|%s|%s|2"):format(token, grant.challenge), sender)
        if Send(("A|%s|%s"):format(token, grant.challenge), sender) or chapterReady then
            grant.replied, state.grant = now, grant
        end
    end
end

local function ShareHistory(state, item, sender, token, challenge, slot)
    if item.chainDone then return end
    local prior = item.prior or {}
    local total = #prior + 1
    if total > MAX_CHAPTERS then return end
    local prefix = ("C|%s|%s|%d|"):format(token, challenge, slot)
    local messages = {}
    for index = 1, total do
        local chapter = prior[index]
        local onward = chapter or ns.Setting("shareTradeItemHistoryOnward") == true
        local message = prefix .. ("%d|%d|%d|%d|%s|%s"):format(index, total,
            chapter and chapter.time or state.row.time, onward and 1 or 0,
            chapter and chapter.author or "", chapter and chapter.payload or item.payload or "")
        if #message > 240 then return end
        messages[index] = message
    end
    local nextChapter = item.nextChapter or 1
    while nextChapter <= total and Send(messages[nextChapter], sender) do nextChapter = nextChapter + 1 end
    item.nextChapter, item.chainDone = nextChapter, nextChapter > total
end

local function Share(sender, token, arguments)
    local challenge = arguments:match("^(%d+)|2$")
    local chain = challenge ~= nil
    challenge = challenge or arguments
    if not challenge:match("^%d+$") or #challenge > 15 then return end
    local state = Match(sender, function(entry) return entry.requested and token == entry.token end)
    if not state then return end
    -- Check every fallback against the settled bags, including copies not
    -- ready when the offer first went out.
    local after = Facts.Held()
    for slot, item in pairs(state.offers) do
        if not item.bagID or after and after[item.bagID] == nil then
            if chain then
                ShareHistory(state, item, sender, token, challenge, slot)
            elseif item.payload and not (item.sent or item.chainDone) then
                item.sent = Send(("D|%s|%s|%d|%s"):format(token, challenge, slot, item.payload), sender)
            end
        end
    end
end

local function Incoming(sender, token, challenge, slot)
    local state = Match(sender, function(entry)
        local grant = entry.grant
        return grant and token == grant.token and challenge == grant.challenge
    end)
    local item = state and state.incoming[tonumber(slot)]
    if not item then return end
    local ref = ns.History.TradeLineRef(state.row, "received", item.leg.slot)
    if not ref or ns.History.IsErased(state.row.me, ref) then return end
    return state, item
end

local function Record(state, item)
    if not item.leg.itemGUID then item.leg.itemGUID = item.copy end
    ns.History.RecordRevision(state.row.me, state.row, "interactions", { counterpart = state.guid })
    ns.Touch()
    if ns.UI.JournalShowing("journey") then
        ns.UI.RefreshJourneyPage(false)
    else
        ns.UI.RefreshTimeline()
    end
end

local function Import(sender, token, arguments)
    local challenge, slot, payload = arguments:match("^(%d+)|(%d)|(.+)$")
    if not challenge then return end
    local state, item = Incoming(sender, token, challenge, slot)
    if not item or item.leg.itemStory or item.leg.itemHistory then return end
    local facts = Facts.Decode(payload, state.row.time)
    if not facts then return end
    item.leg.itemStory = facts
    Record(state, item)
end

local function ImportChapter(sender, token, arguments)
    local challenge, slot, index, total, at, onward, author, payload =
        arguments:match("^(%d+)|(%d)|(%d+)|(%d+)|(%d+)|([01])|([^|]*)|(.*)$")
    if not challenge then return end
    index, total, at = tonumber(index), tonumber(total), ns.JourneyID(tonumber(at))
    if not at or index < 1 or index > total or total > MAX_CHAPTERS then return end
    local state, item = Incoming(sender, token, challenge, slot)
    if not item or item.leg.itemHistory then return end
    local direct = index == total
    if direct then
        if author ~= "" or math.abs(at - state.row.time) > SKEW then return end
        author = state.name
    elseif onward ~= "1" or not Facts.Author(author) or at > state.row.time then
        return
    end
    local facts = payload == "" and {} or Facts.Decode(payload, math.min(at, state.row.time))
    if not facts or (total == 1 and #facts == 0) then return end
    local batches = item.chapters or { total = total, count = 0, parts = {} }
    if batches.total ~= total or batches.parts[index] then return end
    batches.parts[index] = { author = author, time = direct and state.row.time or at, onward = onward == "1", facts = facts }
    batches.count, item.chapters = batches.count + 1, batches
    if batches.count ~= total then return end
    for i = 2, total do
        if batches.parts[i].time < batches.parts[i - 1].time then return end
    end
    item.leg.itemHistory = batches.parts
    Record(state, item)
end

ns.On("PLAYER_LOGIN", function()
    local codes = Enum and Enum.RegisterAddonMessagePrefixResult
    local result = C_ChatInfo and Read(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    registered = result == true or result == (codes and codes.Success or 0)
        or result == (codes and codes.DuplicatePrefix or 1)
end)

local commands = { Q = Grant, A = Share, D = Import, C = ImportChapter }
ns.On("CHAT_MSG_ADDON", function(_, prefix, message, channel, sender)
    if ns.Plain(prefix) ~= PREFIX or ns.Plain(channel) ~= "WHISPER" or not Enabled() then return end
    message, sender = ns.Plain(message), ns.Plain(sender)
    if type(message) ~= "string" or #message > 240 or type(sender) ~= "string" or #sender > 120 then return end
    local command, token, arguments = message:match("^([QADC])|(%d+)|(.+)$")
    if token and #token <= 15 then commands[command](sender, token, arguments) end
end)

local function Clear()
    exchanges = {}
    generation = generation + 1
end
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "shareWithPlayers" or key == "shareTradeItemStories" or key == "shareTradeItemHistoryOnward" then Clear() end
end)
ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("SD_DIARY_CHANGED", Clear)
