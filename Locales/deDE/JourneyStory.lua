-- German (deDE): Your Diary, a match's story (UI/Journey/MatchStory.lua, UI/Journey/Text/MatchStory.lua).
-- Voice: .claude/skills/translate/voices/deDE.md
local addonName, ns = ...
if not ns.Locale.Is("deDE") then return end

ns.Locale.Add("deDE", {
    -- UI/Journey/MatchStory.lua
    -- A name in these arrives as "Du" (L["You"]) as often as "Koko": no
    -- verb agrees with it, so the lines are ledger, a bare participle.
    ["Back to the match"] = "Zurück zur Partie",
    ["A fight, %1$s into the match##story"] = "Ein Kampf, %1$s nach Spielbeginn",
    ["%1$d of us against %2$d of them##story"] = "%1$d von uns gegen %2$d von ihnen",
    ["%1$s fell at %2$s##story"] = "%1$s um %2$s gefallen",
    -- The killer may be "du" (nominative), so it follows a colon.
    ["%1$s fell to %3$s at %2$s##story"] = "%1$s um %2$s gefallen, Todesstoß: %3$s",
    ["%1$s carried their flag##story"] = "%1$s mit ihrer Flagge unterwegs",
    ["%1$s carried our flag##story"] = "%1$s mit unserer Flagge unterwegs",
    ["Brought home at %1$s##story"] = "Um %1$s heimgebracht",
    ["Brought back at %1$s##story"] = "Um %1$s zurückgebracht",
    ["Still out when the match ended##story"] = "Bei Spielende noch unterwegs",
    ["you##story"] = "du",
    ["One of ours##story"] = "Einer von uns",
    ["one of ours##story"] = "einer von uns",
    ["One of theirs##story"] = "Einer von ihnen",
    ["one of theirs##story"] = "einer von ihnen",
    ["Someone##story"] = "Jemand",
    ["someone##story"] = "jemand",

    -- UI/Journey/Text/MatchStory.lua
    ["%1$s against %2$s##outnumbered"] = "%1$s gegen %2$s",
    -- "zum dritten Mal": the ordinal after "zum" (past twelve, "zum 13. Mal").
    ["first##time"] = "ersten",
    ["fourth##time"] = "vierten",
    ["second##time"] = "zweiten",
    ["third##time"] = "dritten",
    ["eighth##time"] = "achten",
    ["fifth##time"] = "fünften",
    ["ninth##time"] = "neunten",
    ["seventh##time"] = "siebten",
    ["sixth##time"] = "sechsten",
    ["eleventh##time"] = "elften",
    ["tenth##time"] = "zehnten",
    ["twelfth##time"] = "zwölften",
    ["%d s"] = "%d Sek.",
    ["%1$d min %2$d s"] = "%1$d Min. %2$d Sek.",
    ["VICTORY"] = "SIEG",
    ["DEFEAT"] = "NIEDERLAGE",
    ["Won in a minute|Won in %s minutes##plural"] = "In einer Minute gewonnen|In %s Minuten gewonnen",
    ["Lost in a minute|Lost in %s minutes##plural"] = "In einer Minute verloren|In %s Minuten verloren",
    ["See the board"] = "Zur Punktetafel",
    ["The opening"] = "Der Auftakt",
    ["The last flag"] = "Die letzte Flagge",
    ["The long stand-off"] = "Das lange Patt",
    ["Level again"] = "Wieder Gleichstand",
    ["Both flags out"] = "Beide Flaggen unterwegs",
    ["A carry broken"] = "Ein Lauf gestoppt",
    ["We broke in"] = "Wir brachen durch",
    ["They broke in"] = "Sie brachen durch",
    ["The Zerg"] = "Der Zerg",
    ["%1$d of ours fell, %2$d of theirs|%1$d of ours fell, %2$d of theirs##plural"] =
        "%1$d von uns gefallen, %2$d von ihnen|%1$d von uns gefallen, %2$d von ihnen",
    ["%d of theirs fell, none of ours|%d of theirs fell, none of ours##plural"] =
        "%d von ihnen gefallen, keiner von uns|%d von ihnen gefallen, keiner von uns",
    ["%d of ours fell|%d of ours fell##plural"] = "%d von uns gefallen|%d von uns gefallen",
    ["no one fell##zerg"] = "keiner gefallen",
    ["%1$s, a %2$s time"] = "%1$s, zum %2$s Mal",
    -- the count arrives as a word ("ein", "sieben"): "eine Minute"
    ["%s minute, no flag out|%s minutes, no flag out##plural"] =
        "%s<f> Minute, keine Flagge unterwegs|%s Minuten, keine Flagge unterwegs",
    ["%1$s, again"] = "%1$s, schon wieder",
    -- the ordinal is first##match ("dritte"), before a feminine noun
    ["%1$s killed %2$s"] = "%1$s hat %2$s getötet",
    ["One of ours killed %1$s"] = "Einer von uns hat %1$s getötet",
    -- "%1$s against %2$s##outnumbered": left in English (one of us arrives
    -- as "ein": "Ein gegen vier" needs "Einer", no plural key to give it).
    ["the flag came home"] = "die Flagge kam heim",
    ["in the same second"] = "in derselben Sekunde",
    ["%s second apart|%s seconds apart##plural"] = "%s<f> Sekunde auseinander|%s Sekunden auseinander",
})
