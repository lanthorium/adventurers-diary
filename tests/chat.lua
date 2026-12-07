-- Chat capture (Features/Chat/): whispers, /say and party lines, and what
-- chat lockdown leaves of a line.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local Whisper = T.Whisper
local ns = T.Boot()
local Latest = ns._test.LatestInteraction

--------------------------------------------------------------------------
Section("whisper capture (INT-1, INT-3, INT-4)")

local GUID = F.STRANGER.guid

Whisper("CHAT_MSG_WHISPER", "thanks for the help!", "Bram Redfen", 663, GUID)
local row = Latest(GUID, "whisper_in")
Check(row, "an incoming whisper was not recorded")
Eq(row.excerpt, "thanks for the help!", "whisper text not stored")
Eq(row.directContact, "in", "an incoming whisper is a directed contact")
Eq(row.me, F.SELF.guid, "the contact keeps the observing character")
Eq(ns.Recent.Get("whisper"), GUID, "last whisperer not remembered (DIA-3)")
Eq(ns.Characters.FullName(GUID), "Bram Redfen", "the sender was not identified")

Whisper("CHAT_MSG_WHISPER_INFORM", "any time", "Bram Redfen", 664, GUID)
Eq(Latest(GUID, "whisper_out").excerpt, "any time", "outgoing whisper not stored")
Eq(Latest(GUID, "whisper_out").directContact, "out", "the sent whisper is a separate directed receipt")

-- INT-4: under chat lockdown text, sender and guid are all secret. Nothing is
-- stored, but lineID stays plain and the line is counted.
local before = ns._test.RestrictedChatCount()
Whisper("CHAT_MSG_WHISPER", mock.secret("hidden"), mock.secret("Someone"), 670,
    mock.secret(GUID))
Eq(ns._test.RestrictedChatCount(), before + 1, "a restricted whisper was not counted (INT-3)")
Eq(ns.Interactions.Count(GUID), 2, "a restricted whisper was stored (INT-4)")

-- /say is only kept for people already worth keeping. Garrick is on record,
-- which is not enough.
ns.Characters.Observe(F.GARRICK.guid, { first = "Garrick", surname = "Fallow" })
Whisper("CHAT_MSG_SAY", "anyone for Deadmines?", "Garrick Fallow", 671, F.GARRICK.guid)
Eq(ns.Interactions.For(F.GARRICK.guid), nil, "a stranger's /say was stored")

Whisper("CHAT_MSG_SAY", "on my way", "Bram Redfen", 672, GUID)
Eq(Latest(GUID, "say").excerpt, "on my way",
    "/say from a known character was dropped")
Eq(Latest(GUID, "say").directContact, nil, "heard chat is not a directed contact")

--------------------------------------------------------------------------
Section("party chat")

-- Kept for diary entries only, under either party event.
local FRIEND = F.FRIEND.guid
ns.Diary.Add(FRIEND, { source = "test" })
Whisper("CHAT_MSG_PARTY", "do we need to be grouped", "Numa Pompilius", 680, FRIEND)
Eq(Latest(FRIEND, "party").excerpt, "do we need to be grouped", "a diary entry's party line was dropped")
Whisper("CHAT_MSG_PARTY_LEADER", "ok", "Numa Pompilius", 681, FRIEND)
Eq(Latest(FRIEND, "party").excerpt, "ok", "a diary entry's party-leader line was dropped")

-- Bram has rows in the buffer, which is enough for /say but not for party.
local babaRows = ns.Interactions.Count(GUID)
Whisper("CHAT_MSG_PARTY", "lfg?", "Bram Redfen", 682, GUID)
Eq(ns.Interactions.Count(GUID), babaRows, "party chat from a non-diary character was stored")

-- The user's own lines come back on the same event, under their own GUID.
Whisper("CHAT_MSG_PARTY", "sure", "Ulverston Nye", 683, F.SELF.guid)
Eq(ns.Interactions.For(F.SELF.guid), nil, "the user's own party line was stored")

local restricted = ns._test.RestrictedChatCount()
Whisper("CHAT_MSG_PARTY", mock.secret("hidden"), mock.secret("Numa"), 684, mock.secret(FRIEND))
Eq(ns._test.RestrictedChatCount(), restricted + 1, "a restricted party line was not counted")

Section("direct contact observes the existing privacy choices")
ns.SetSetting("storeChat", false)
Whisper("CHAT_MSG_WHISPER", "do not store this", "Bram Redfen", 685, GUID)
Eq(Latest(GUID, "whisper_in").excerpt, nil, "disabling excerpts still applies to a directly observed whisper")
Eq(Latest(GUID, "whisper_in").directContact, "in", "the existing contact metadata does not copy message text")
Whisper("CHAT_MSG_WHISPER", mock.secret("hidden"), "Bram Redfen", 686, GUID)
Eq(Latest(GUID, "whisper_in").directContact, nil, "a restricted message cannot attest readable direct contact")
ns.SetSetting("storeChat", true)
Whisper("CHAT_MSG_WHISPER", "kept in my diary", "Numa Pompilius", 687, FRIEND)
mock.now = mock.now + 31 * T.DAY
ns.Interactions.Prune(mock.now)
Eq(ns.Interactions.For(GUID), nil, "identified stranger whispers still expire at the existing limit")
Eq(Latest(FRIEND, "whisper_in").directContact, "in", "a kept person retains their direct contact")
ns.Characters.Forget(FRIEND)
Eq(ns.Interactions.For(FRIEND), nil, "forget erases the contact, including any excerpt")

Section("recognise thank-yous in the People history")
local clientIntl = _G.C_Intl
_G.C_Intl = { ToLower = function(message)
    return (message:gsub("СПАСИБО", "спасибо"):gsub("Спасибо", "спасибо")):lower()
end }
local lineID = 700
local function Words(event, message, sender)
    lineID = lineID + 1
    Whisper(event, message, "Bram Redfen", lineID, sender or GUID)
    local recorded = Latest(sender or GUID)
    return select(2, ns.UI.DescribeItem({ kind = "row", row = recorded, time = recorded.time }, sender or GUID))
end

for _, message in ipairs({
    "  TYVM!!  ", "omg thank you", "ty! inviting", "thank u",
    "Vielen Dank!", "merci beaucoup !", "¡Muchas gracias!", "Muito obrigada!", "Grazie mille!",
    "СПАСИБО!", "감사합니다！", "谢谢你！", "謝謝你。", "Díky!",
}) do
    Eq(Words("CHAT_MSG_WHISPER", message), 'They thanked you: "' .. message .. '"',
        "show the directed thank-you with the original text")
end

for _, message in ipairs({
    "no thanks", "thank you?", "ty? inviting", "thanks for nothing", "thanks everyone!", "thanks, Rowan!",
    "I said thank you", "thanksgiving", "ty for nothing", "Gracias a todos", "gracias por nada!",
    "谢谢大家", '"thank you"',
}) do
    Eq(Words("CHAT_MSG_WHISPER", message), 'They whispered: "' .. message .. '"',
        "ambiguous or third-party wording stays ordinary chat")
end

Eq(Words("CHAT_MSG_WHISPER_INFORM", "thank you"), 'You whispered: "thank you"', "a sent thank-you is not received")
Eq(Words("CHAT_MSG_WHISPER", "thank you", F.SELF.guid), 'They whispered: "thank you"', "a whisper to oneself is not thanks from someone else")
Eq(Words("CHAT_MSG_SAY", "thank you"), 'Said: "thank you"', "nearby speech has no confirmed addressee")
ns.Diary.Add(GUID, { source = "test" })
Eq(Words("CHAT_MSG_PARTY", "merci"), 'Said in party: "merci"', "the party can contain other addressees")
Eq(Words("CHAT_MSG_WHISPER", mock.secret("thank you")), 'They whispered', "restricted text stays unreadable")

Section("a thank-you can say what the player helped with")
local questLink = "|cffffff00|Hquest:9999:15|h[Where Is the Ledger?]|h|r"
for _, message in ipairs({
    "Thanks for helping me with my quest!", "ty for the quest help", "Thanks for your help with my quest!",
    "Thanks for your help with my quest! Can you help with another?",
    "Thanks for your help with my quest. Can you help with another?",
    "thx for helping with " .. questLink .. "!", "thanks for your help with " .. questLink,
    "thanks for helping me finish the quest",
    "Danke für die Hilfe bei meiner Quest!", "Merci pour ton aide avec ma quête !",
    "¡Gracias por ayudarme con mi misión!", "Valeu por me ajudar com a missão!",
    "Grazie per avermi aiutato con la missione!", "Спасибо за помощь с квестом!",
    "퀘스트 도와줘서 감사합니다!", "谢谢你帮我做任务！", "謝謝你幫我解任務！",
    "Dzięki za pomoc z questem!", "Díky za pomoc s úkolem!",
}) do
    Eq(Words("CHAT_MSG_WHISPER", message), 'They thanked you for helping with a quest: "' .. message .. '"',
        "show what kind of help the sender credited to the player")
end
for _, message in ipairs({
    "thanks for the help!", "thanks for your help", "ty for helping me", "¡Gracias por ayudarme!", "谢谢你帮我！",
    "спасибо за помощь!", "Dzięki za pomoc!",
    "thanks for helping me with that elite", "thanks for the help with |Hitem:117|h[Tough Jerky]|h",
    "thanks for helping with ||Hquest:9999:15||h[The Missing Ledger]||h",
}) do
    Eq(Words("CHAT_MSG_WHISPER", message), 'They thanked you for helping: "' .. message .. '"',
        "keep general help general")
end
for _, message in ipairs({
    "thanks for the quest", "thanks for linking " .. questLink, "thanks for letting me help with your quest",
    "thanks for helping Bram with his quest", "thanks for helping me with nothing",
}) do
    Eq(Words("CHAT_MSG_WHISPER", message), 'They thanked you: "' .. message .. '"',
        "mentions, third parties and other links do not establish quest help for the sender")
end
local request = "can you help me with my quest?"
Eq(Words("CHAT_MSG_WHISPER", request), 'They whispered: "' .. request .. '"', "a request is not an outcome")
local question = "thanks for helping with " .. questLink .. "?"
Eq(Words("CHAT_MSG_WHISPER", question), 'They whispered: "' .. question .. '"',
    "distinguish a question about help from punctuation inside a quest title")
local reverse = "thanks for helping me with my quest!"
Eq(Words("CHAT_MSG_WHISPER_INFORM", reverse), 'You whispered: "' .. reverse .. '"', "do not reverse who helped")

mock.now = mock.now + 3 * 60 * 60
Words("CHAT_MSG_WHISPER", "merci pour le coup de main !")
mock.now = mock.now + 30
Words("CHAT_MSG_WHISPER_INFORM", "de rien")
mock.now = mock.now + 30
Words("CHAT_MSG_WHISPER", "à bientôt")
local exchange = ns.Timeline.For(GUID)[1]
Eq(exchange.kind, "exchange", "the thank-you and reply remain part of a conversation")
local thanked = exchange.all[1]
Eq(select(2, ns.UI.DescribeItem(thanked, GUID)), 'They thanked you for helping: "merci pour le coup de main !"',
    "expanding the exchange shows who thanked whom and the original words")
ns.SetSetting("chatLines", 1)
ns.Interactions.TrimChat()
Eq(select(2, ns.UI.DescribeItem(thanked, GUID)), "They whispered", "the label expires with the excerpt")

ns.SetSetting("storeChat", false)
Eq(Words("CHAT_MSG_WHISPER", "thank you"), 'They whispered', "the label needs a retained excerpt")
_G.C_Intl = clientIntl

Section("a built-in thank-you gesture is addressed to this character")
local thanker = F.PUG.guid
local function Gesture(text, guid, event, author)
    lineID = lineID + 1
    Whisper(event or "CHAT_MSG_TEXT_EMOTE", text, author or "", lineID, guid or thanker)
end

Gesture("Norwood Sparks thanks you.")
local gratitude = Latest(thanker)
Check(gratitude, "the targeted built-in gesture reaches People history with an empty author field")
Eq(gratitude.me, F.SELF.guid, "the player's character owns the receipt")
Eq(gratitude.excerpt, nil, "the gesture is kept without chat text")
Eq(ns.Characters.FullName(thanker), "Norwood Sparks", "the client line identifies the player with that GUID")
ns.Diary.Add(thanker, { quiet = true })
local gestureWords
for _, item in ipairs(ns.Timeline.For(thanker)) do
    if item.row == gratitude then gestureWords = select(2, ns.UI.DescribeItem(item, thanker)) end
end
Eq(gestureWords, "They thanked you", "the gesture is readable when opening this person's history")

Gesture("Norwood Sparks thanks everyone around them.")
Gesture("Norwood Sparks thanks Bram Redfen.")
Gesture("Norwood Sparks bows before you.")
Gesture("Norwood Sparks thanks you.", thanker, "CHAT_MSG_EMOTE")
Gesture("Norwood Sparks thanks you.", thanker, nil, "Different Player")
Gesture("Norwood Sparks thanks you.", thanker, nil, mock.secret("Norwood Sparks"))
Gesture(mock.secret("Norwood Sparks thanks you."))
Gesture("Norwood Sparks thanks you.", mock.secret(thanker))
Gesture("You thank Norwood Sparks.", F.SELF.guid)
Eq(ns.Interactions.Count(thanker), 1, "untargeted, third-party, custom and restricted gestures add no thanks")
Eq(Latest(F.SELF.guid, "thank_emote"), nil, "the player's own gesture is not incoming thanks")

mock.now = mock.now + 120
Gesture("Norwood Sparks thanks you.", thanker, nil, "Norwood Sparks")
Eq(ns.Interactions.Count(thanker), 2, "a separate gesture can thank the player again")

ns.AutoAdd.Decline(F.GARRICK.guid)
Gesture("Garrick Fallow thanks you.", F.GARRICK.guid)
Eq(ns.Interactions.Count(F.GARRICK.guid), 0, "a declined character's gesture is not kept")
