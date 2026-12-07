-- Chat (INT-1, INT-3, INT-4): whispers, /say, /yell, party lines and targeted
-- thanks, each a row on the person who sent it. A feature in a folder of
-- its own (.claude/skills/new-feature/folder.md), and the
-- first that is a People row and nothing else: no route list, no moment on
-- the plates, no mark, no margin note, no caption words.
--
--   Kind.lua     what a line of chat is to the diary: its row kinds,
--                their words and icons on the timeline, and the bubbles'
--                colours
--   Capture.lua  the chat events listened to, and who is worth a row
--   Dev.lua      its part of /sd testdata: Tester's whispers (never
--                packaged)
--
-- Everything is registered into the core's and the UI's registries, so no
-- file outside this folder names a chat row's kind. Its own names are on
-- ns.Chat, made here, the first of its files the TOC loads.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - chat text as such, driven by a kind's `chat` flag (Core/Rows.lua):
--     the excerpt's cap and TrimExcerpts in Core/Interactions.lua, the
--     storeChat and chatLines settings and their switches in
--     UI/Settings/Sections/Recording.lua;
--   - the chat events' plumbing, ns.OnChat and ns.ChatHandler
--     (Core/Events.lua), and the restricted-chat rule (ns.SafeGUID);
--   - the Nearby engine's own ears, Capture/Sightings.lua's FromChat
--     (people heard in /say and /yell are sightings, whoever they are);
--   - the timeline's activity "chat" and its headline words ("Chatted",
--     "N messages"), keyed by activity, not by row kind
--     (UI/Words/Timeline.lua), and the "talk" bubble they share with a
--     /say;
--   - ns.Recent's "whisper" (Core/Candidates.lua: the picker's "last
--     whisperer"), which Capture.lua sets through ns.Recent.Set.
--
-- This file: the kinds, whole (Core/Rows.lua's spec in one call
-- each, words and icon included), and the whisper and party bubbles.

local addonName, ns = ...

local Chat = {}
ns.Chat = Chat

--------------------------------------------------------------------------
-- The People rows
--------------------------------------------------------------------------
--
-- Spoken lines carry chat text (`chat`: kept only while chat storage is on,
-- and trimmed to the chat lines setting). They leave a "talk" mark on
-- Recently nearby's day and fold into an exchange or a session as chatter.
-- Directed thanks are a gesture with their own line and no excerpt.
--
--   whisper_in, whisper_out  contact from anywhere: never "last seen", never
--                            opens a together session; makes a person matter
--   say                      within earshot: "last seen", opens a session
--                            with a diary entry, makes a person matter
--   yell                     within earshot as /say, but heard across a
--                            camp: it does not make a person matter
--   party                    a grouped conversation; the group itself is
--                            what opened the session
--
-- Their words: 'They thanked you: "ty!"', 'Said in party: "ok"', or
-- the bare verb where the text was not kept.

local Quote = ns.UI.TimelineText.Quote
local L = ns.L

-- The language of a whisper is independent of the client's locale. Match
-- common complete expressions, or a thank-you followed by its reason. A
-- matching word inside a quotation or a mention of someone else is not enough.
local THANKS = {
    ["ty"] = true, ["tyvm"] = true, ["tysm"] = true, ["thx"] = true,
    ["thanks"] = true, ["thank you"] = true, ["thank u"] = true, ["thanks a lot"] = true,
    ["thank you so much"] = true, ["thank you very much"] = true, ["omg thank you"] = true,
    ["danke"] = true, ["danke schön"] = true, ["danke sehr"] = true, ["vielen dank"] = true,
    ["merci"] = true, ["merci beaucoup"] = true, ["merci bien"] = true,
    ["gracias"] = true, ["muchas gracias"] = true, ["muchísimas gracias"] = true,
    ["obrigado"] = true, ["obrigada"] = true, ["muito obrigado"] = true, ["muito obrigada"] = true,
    ["grazie"] = true, ["grazie mille"] = true, ["ti ringrazio"] = true,
    ["спасибо"] = true, ["спс"] = true, ["большое спасибо"] = true, ["благодарю"] = true,
    ["감사합니다"] = true, ["감사해요"] = true, ["고맙습니다"] = true, ["고마워요"] = true, ["고마워"] = true,
    ["谢谢"] = true, ["谢谢你"] = true, ["多谢"] = true, ["感谢"] = true, ["非常感谢"] = true,
    ["謝謝"] = true, ["謝謝你"] = true, ["多謝"] = true, ["感謝"] = true, ["非常感謝"] = true,
    ["dzięki"] = true, ["dzieki"] = true, ["dziękuję"] = true, ["dziekuje"] = true,
    ["díky"] = true, ["diky"] = true, ["děkuji"] = true, ["děkuju"] = true,
}
local THANKS_FOR = {
    "thanks for ", "thank you for ", "thank u for ", "ty for ", "thx for ",
    "danke für ", "vielen dank für ", "merci pour ",
    "gracias por ", "muchas gracias por ", "obrigado por ", "obrigada por ", "valeu por ", "grazie per ", "спасибо за ",
    "dzięki za ", "dziękuję za ", "díky za ", "děkuji za ", "děkuju za ",
}
-- Idiomatic dismissals that use a thank-you form.
local DISMISSALS = {
    ["nothing"] = true, ["nichts"] = true, ["rien"] = true, ["nada"] = true,
    ["niente"] = true, ["nulla"] = true, ["nic"] = true,
}

-- Match what the sender explicitly credits to the recipient. A quest mentioned
-- elsewhere in a whisper (or a bare quest share) does not identify the help.
local HELP_REASONS = {
    ["the help"] = "help", ["your help"] = "help", ["helping"] = "help", ["helping me"] = "help",
    ["the quest help"] = "quest", ["helping me with my quest"] = "quest",
    ["helping me with the quest"] = "quest", ["helping with my quest"] = "quest",
    ["helping with the quest"] = "quest", ["helping with that quest"] = "quest",
    ["the help with my quest"] = "quest", ["the help with the quest"] = "quest",
    ["your help with my quest"] = "quest", ["your help with the quest"] = "quest",
    ["helping me finish my quest"] = "quest", ["helping me finish the quest"] = "quest",
    ["helping me complete my quest"] = "quest", ["helping me complete the quest"] = "quest",
    ["die hilfe"] = "help", ["deine hilfe"] = "help", ["die hilfe bei meiner quest"] = "quest",
    ["die hilfe bei der quest"] = "quest", ["deine hilfe bei der quest"] = "quest",
    ["ton aide"] = "help", ["le coup de main"] = "help", ["ton aide avec ma quête"] = "quest",
    ["ton aide pour la quête"] = "quest", ["m'avoir aidé avec ma quête"] = "quest",
    ["ayudarme"] = "help", ["la ayuda"] = "help", ["ayudarme con mi misión"] = "quest",
    ["ayudarme con la misión"] = "quest", ["ayudarme con la quest"] = "quest",
    ["me ajudar"] = "help", ["ajudar"] = "help", ["me ajudar com a missão"] = "quest",
    ["me ajudar com minha missão"] = "quest", ["ajudar com a quest"] = "quest",
    ["l'aiuto"] = "help", ["avermi aiutato"] = "help", ["avermi aiutato con la missione"] = "quest",
    ["помощь"] = "help", ["помощь с квестом"] = "quest", ["помощь с заданием"] = "quest",
    ["pomoc"] = "help", ["pomoc z questem"] = "quest", ["pomoc w queście"] = "quest",
    ["pomoc s úkolem"] = "quest", ["pomoc s questem"] = "quest",
}
local DIRECT_HELP = {
    ["도와줘서 감사합니다"] = "help", ["도와줘서 고마워요"] = "help",
    ["퀘스트 도와줘서 감사합니다"] = "quest", ["퀘스트 도와줘서 고마워요"] = "quest",
    ["谢谢你帮我"] = "help", ["谢谢你帮我做任务"] = "quest", ["谢谢你帮我完成任务"] = "quest",
    ["謝謝你幫我"] = "help", ["謝謝你幫我解任務"] = "quest", ["謝謝你幫我做任務"] = "quest",
}
local HELP_WITH = {
    "helping me with ", "helping with ", "the help with ", "your help with ",
    "helping me finish ", "helping me complete ",
    "die hilfe bei ", "deine hilfe bei ", "ton aide avec ", "ton aide pour ",
    "ayudarme con ", "me ajudar com ", "avermi aiutato con ", "помощь с ", "pomoc z ", "pomoc s ",
}

local function BeginsDismissal(words)
    return DISMISSALS[words:match("^[^%s,.!]+")]
end

local function HelpReason(reason)
    if HELP_REASONS[reason] then return HELP_REASONS[reason] end
    for _, prefix in ipairs(HELP_WITH) do
        if reason:sub(1, #prefix) == prefix then
            local subject = reason:sub(#prefix + 1)
            if BeginsDismissal(subject) then return end
            -- The hyperlink must be the thing they say they received help with.
            local link = subject:gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("^|cn[%w_]+:", ""):gsub("|r$", "")
            return link:match("^|hquest:[1-9]%d*:[^|]+|h%[[^|]+%]|h$") and "quest" or "help"
        end
    end
end

local function ThanksKind(excerpt)
    if not excerpt then return end
    local lower = C_Intl and C_Intl.ToLower or string.lower
    local message = (lower(excerpt) or excerpt):gsub("！", "!"):gsub("。", "."):gsub("%s+", " ")
    message = message:match("^%s*(.-)[.!%s]*$"):gsub("^¡%s*", "")
    -- In chat a complete "ty!" can precede a second thought in the same line.
    local opening = message:match("^([^!]-) *!+ ")
    local statement = message:match("^([^!.]-) *%. ") or opening
    local direct = DIRECT_HELP[message] or DIRECT_HELP[statement]
    if direct then return direct end
    if THANKS[message] or THANKS[opening] then return "thanks" end
    for _, prefix in ipairs(THANKS_FOR) do
        if message:sub(1, #prefix) == prefix then
            local stated = statement and HELP_REASONS[statement:sub(#prefix + 1)]
            if stated then return stated end
            local reason = message:sub(#prefix + 1)
            if reason:match("^[^%s,.!]") and not BeginsDismissal(reason) then
                -- A question mark inside a link title does not make the whisper a question.
                local wording = reason:gsub("|h[^|]+|h%[[^|]+%]|h", "")
                if not wording:find("?", 1, true) and not wording:find("？", 1, true) then
                    return HelpReason(reason) or "thanks"
                end
            end
            return
        end
    end
end

local THANKS_LABEL = {
    thanks = L["They thanked {you}"],
    help = L["They thanked {you} for helping"],
    quest = L["They thanked {you} for helping with a quest"],
}

local function GestureThanks(row)
    return ns.UI.Format.You(row.me, THANKS_LABEL.thanks)
end

ns.Rows.Register("thank_emote", { plate = 7, icon = "talk", reason = GestureThanks, text = GestureThanks,
    moment = function() return true end })

local function IncomingWords(row, guid)
    local kind = row.me and row.me ~= guid and ThanksKind(row.excerpt)
    local label = kind and ns.UI.Format.You(row.me, THANKS_LABEL[kind]) or L["They whispered"]
    return Quote(row.excerpt, label)
end

ns.Rows.Register("whisper_in", { chat = true, plate = 7, dealt = "talk", matters = true, activity = "chat",
    directContact = "in",
    text = IncomingWords,
    icon = "whisper" })
ns.Rows.Register("whisper_out", { chat = true, plate = 7, dealt = "talk", matters = true, activity = "chat",
    directContact = "out",
    text = function(row) return Quote(row.excerpt, ns.UI.Format.You(row.me, L["{You} whispered"])) end,
    icon = "whisper" })
ns.Rows.Register("say", { chat = true, plate = 7, proximity = true, opens = true, dealt = "talk", matters = true,
    activity = "chat",
    text = function(row) return Quote(row.excerpt, L["Said"]) end,
    icon = "talk" })
ns.Rows.Register("yell", { chat = true, plate = 7, proximity = true, opens = true, dealt = "talk", activity = "chat",
    text = function(row) return Quote(row.excerpt, L["Yelled"]) end,
    icon = "talk" })
ns.Rows.Register("party", { chat = true, plate = 7, dealt = "talk", activity = "chat",
    text = function(row) return Quote(row.excerpt, L["Said in party"]) end,
    icon = "party" })

--------------------------------------------------------------------------
-- The bubbles
--------------------------------------------------------------------------
--
-- A /say is the plain bubble ("talk", the core's: the chat activity's
-- icon too). A whisper and a party line are the same bubble in the chat's
-- own colour for them, so a player who changed it sees theirs; the
-- fallback is the client's default.

-- A tint (Style.AddArt's third argument) that reads `chatType`'s colour off
-- the client's chat settings each time it is asked, falling back to r, g, b.
function Chat.Colour(chatType, r, g, b)
    return function()
        local info = ChatTypeInfo and ChatTypeInfo[chatType]
        if info and info.r then return info.r, info.g, info.b end
        return r, g, b
    end
end

ns.Style.AddArt("whisper", { "Interface\\GossipFrame\\GossipGossipIcon" }, Chat.Colour("WHISPER", 1, 0.5, 1))
ns.Style.AddArt("party", { "Interface\\GossipFrame\\GossipGossipIcon" }, Chat.Colour("PARTY", 0.667, 0.667, 1))
