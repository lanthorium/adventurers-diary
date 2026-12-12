local Checks = {}

-- These small enUS probes recognise several expressions of the same claim.
-- They protect tested distinctions, not the grammar or the rest of the line.
local function Has(words, ...)
    words = (words or ""):lower()
    for _, term in ipairs({ ... }) do
        if words:find(term:lower(), 1, true) then return true end
    end
    return false
end

local function Recovery(words)
    return Has(words, "brought me back to life", "resurrected me", "raised me", "revived me", "restored me to life")
end

local function HandIn(words)
    return Has(words, "handed in", "handed it in", "turned in", "turned it in", "delivered the lantern")
end

local function SameOuting(a, b)
    return a.main == b.main and a.expanded == b.expanded
end

local function RepeatedSentence(words)
    local seen = {}
    for part in words:gmatch("[^.!?\n]+[.!?]") do
        local sentence = part:match("^%s*(.-)%s*$"):lower()
        if #sentence >= 24 and seen[sentence] then return sentence end
        seen[sentence] = true
    end
end

function Checks.Run(run, check)
    local main = run("main")
    local base, proof = main.readings, main.receipts
    local retry = base.outings[11].main
    local recovered = proof.resurrection and proof.resurrection.recovered

    check("F01", "fact", #proof.purchases == 4 and #proof.milestones == 2 and proof.handIn
        and #proof.fights == 3 and proof.peerKills >= 2 and recovered and proof.discovery
        and proof.discovery.kind == "discovery", "the baseline retains its qualifying observations")
    check("F02", "fact", proof.wrongOwner == 0 and base.namesake == ""
        and not Has(base.rosterOnly, "crocolisk", "fought", "healed", "life", "kill", "quested"),
        "namesakes and roster members receive no borrowed deed")
    check("F03", "fact", not HandIn(main.checkpoints.openQuest.main)
        and not HandIn(main.checkpoints.openQuest.expanded)
        and HandIn(base.outings[32].main) and Has(base.outings[32].main, "Elin"),
        "completion appears only after the actual hand-in with the recorded recipient")
    check("F04", "fact", proof.erased and not HandIn(base.repairedHandIn.main)
        and not HandIn(base.repairedHandIn.expanded) and not HandIn(base.repairedMemoir)
        and not HandIn(base.repairedNpc) and Has(base.repairedMemoir, main.title)
        and SameOuting(base.repairedRetry, base.outings[11]),
        "hand-in erasure retracts the dependent claim and retains unrelated published writing")
    check("F05", "fact", retry:find(main.note, 1, true) and base.memoir:find(main.note, 1, true)
        and base.repairedMemoir:find(main.note, 1, true), "player-authored words survive publication and repair verbatim")

    local reversed = run("reverse").readings
    local function Incoming(words)
        return Has(words, "Nella healed me", "Nella Fen healed me", "Nella mended my wounds",
            "Nella Fen mended my wounds", "Nella tended my wounds", "Nella Fen tended my wounds")
    end
    check("F06", "fact", Incoming(retry)
        and Has(reversed.outings[11].main, "I healed Nella", "I mended Nella", "I tended Nella")
        and not Incoming(reversed.outings[11].expanded) and Recovery(reversed.outings[11].main),
        "reversing the directed heal changes the roles, with the independent recovery preserved")
    check("F07", "fact", not Has(reversed.companion, "healed me", "mended my wounds", "tended my wounds")
        and Recovery(reversed.companion), "the reversed heal does not become incoming aid on the unit tooltip")

    local offered = run("offer-only")
    check("F08", "fact", offered.receipts.resurrection and not offered.receipts.resurrection.recovered
        and not Recovery(offered.readings.outings[11].expanded) and not Recovery(offered.readings.companion),
        "an offer and an unattributed return establish no rescuer")
    check("S01", "selection", recovered and Recovery(retry) and Recovery(base.companion),
        "a verified return is selected in dated Copy and the companion tooltip")

    local duplicates = run("duplicate")
    check("F09", "fact", table.concat(duplicates.receipts.purchases, "\n") == table.concat(proof.purchases, "\n")
        and table.concat(duplicates.receipts.milestones, "\n") == table.concat(proof.milestones, "\n")
        and duplicates.receipts.peerKills == proof.peerKills
        and duplicates.readings.npc == base.npc and duplicates.readings.memoir == base.memoir
        and duplicates.readings.companion == base.companion,
        "repeated purchase signals, hand-ins and kill delivery supply no new history")

    local reordered = run("reordered").readings
    check("F10", "fact", SameOuting(base.outings[25], reordered.outings[25])
        and base.companion == reordered.companion and base.npc == reordered.npc and base.memoir == reordered.memoir,
        "independent receipt arrival order leaves the observed history equivalent")

    local routine = run("routine")
    check("S02", "selection", routine.receipts.trades == proof.trades + 32
        and Has(routine.readings.outings[11].expanded, "Wool Cloth")
        and Recovery(routine.readings.outings[11].main) and Recovery(routine.readings.companion),
        "32 retained routine trades cannot bury the recovery in either affected surface")
    local extended = run("extended")
    check("S03", "continuity", extended.receipts.trades == proof.trades + 1
        and Recovery(extended.readings.companion),
        "later trading and a shared campfire leave the rescue recognisable")

    local renamed = run("renamed").readings
    check("I01", "individuality", renamed.companion:gsub("Briar", "Nella") == base.companion
        and renamed.outings[11].main:gsub("Briar", "Nella") == retry
        and renamed.memoir:gsub("Briar", "Nella") == base.memoir,
        "changing only display name preserves the selected meanings")
    local other = run("other-owner")
    check("I02", "individuality", other.receipts.trades == proof.trades
        and other.receipts.resurrection == nil and not Recovery(other.readings.companion)
        and not Has(other.readings.memoir, "learnt how to make Signal Lantern", "made Signal Lantern")
        and Has(base.memoir, "Signal Lantern"), "different achievements change recollections despite shared contacts")

    -- This contrast has only a readable count change and a stable location.
    -- It supplies no loot, crafted item or pickup observation.
    local countOnly = run("count-only").checkpoints.openQuest
    check("F11", "fact", not Has(countOnly.expanded, "collected Signal Lantern", "picked up Signal Lantern",
        "looted Signal Lantern", "made Signal Lantern"), "objective counts do not supply item acquisition")

    local conflict = run("recipient-conflict")
    local conflicting = conflict.readings
    local unattributed = conflict.receipts.questResult
    check("F15", "fact", unattributed and not unattributed.handInNpcID and not unattributed.handInNpcName
        and not conflict.receipts.handIn and HandIn(conflicting.outings[32].main)
        and not Has(conflicting.outings[32].main, "Elin")
        and not HandIn(conflicting.npc) and not HandIn(conflicting.namesake),
        "conflicting recipient identities preserve the hand-in without assigning credit")

    check("E01", "coherence", not RepeatedSentence(retry), "the fatal encounter and later fight avoid verbatim repetition")
    check("E02", "surface", not base.npc:match("%d%d%d+ hours"), "long elapsed time stays out of compact NPC recollection")
    check("E03", "surface", not Has(base.companion, "Trading partner") or not Recovery(base.companion)
        or Has(base.companion, "traded", "exchanged", "wool", "linen"),
        "the visible role heading agrees with the deeds selected below it")
    check("E04", "selection", Recovery(base.memoir), "the retrospective keeps the distinctive rescue visible")
end

return Checks
