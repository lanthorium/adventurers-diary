import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const runner = fileURLToPath(new URL("./scenario.mjs", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "diary-scenario-"));
const read = (dir, file) => readFileSync(join(root, dir, file), "utf8");
const json = (dir, file) => JSON.parse(read(dir, file));
function run(dir, ...args) {
    const result = spawnSync(process.execPath, [runner, ...args, "--out", join(root, dir)], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
}
const westfall = ["--level", "18", "--zone", "Westfall", "--quest", "12"];

try {
    run("raid-retry", "generate", "--level", "60", "--zone", "Stranglethorn Vale",
        "--activities", "raid,loot", "--allow-unreleased", "--wipe", "--seed", "51809");
    const raidReading = read("raid-retry", "diary.txt");
    const raidDetails = read("raid-retry", "details.txt");
    const raidScene = raidReading.split("\n\n").find(paragraph => paragraph.includes("I died"));
    assert.match(raidScene, /I died in Zul'Gurub during the fight with High Priestess Jeklik\. By the end, the whole raid was down\./);
    assert.match(raidScene, /back on our feet.*Jeklik fell.*Jeklik's Crusher.*Venoxis fell/);
    assert.equal((raidReading.match(/I died/g) || []).length, 1);
    assert.doesNotMatch(raidReading, /last boss|every boss|I went on to face/);
    assert.match(raidDetails, /I was alive again at \d{2}:\d{2}\.\s+I received Jeklik's Crusher\.\s+[^\n]*received Fang of Venoxis\./);
    const raidEvidence = json("raid-retry", "evidence.json");
    const raidDeath = raidEvidence.retained.deaths[0];
    const [firstRaidReceipt, secondRaidReceipt] = raidEvidence.retained.instanceLoot;
    assert.ok(raidDeath.t < raidDeath.aliveAt && raidDeath.aliveAt < firstRaidReceipt.time
        && firstRaidReceipt.time < secondRaidReceipt.time);

    // One slot changes identity before the next pull. Keep the original death and pull outcomes.
    const raidTrace = read("raid-retry", "trace.sdr");
    const [, recoveredAt] = raidTrace.match(/^E\|(\d+)\|PLAYER_UNGHOST\|/m);
    const recoveryRoster = new RegExp(`(^G\\|${recoveredAt}\\|[^\\n]*\\n(?:M\\|[^\\n]*\\n){17}M\\|18\\|)17\\|`, "m");
    assert.match(raidTrace, recoveryRoster);
    const changedRoster = raidTrace.replace(recoveryRoster, (_, prefix) => prefix + "99|");
    const changedRosterPath = join(root, "raid-changed-roster.sdr");
    writeFileSync(changedRosterPath, changedRoster);
    run("raid-changed-roster", "replay", changedRosterPath);
    const personalRecovery = read("raid-changed-roster", "diary.txt");
    assert.match(personalRecovery, /the whole raid was down\. I got back on my feet, and this time High Priestess Jeklik fell\./);
    assert.doesNotMatch(personalRecovery, /We got back on our feet/);

    const missingRecoveryPath = join(root, "raid-missing-recovery.sdr");
    writeFileSync(missingRecoveryPath, changedRoster.replace(/^E\|\d+\|PLAYER_UNGHOST\|[^\n]*\n/m, ""));
    run("raid-missing-recovery", "replay", missingRecoveryPath);
    assert.match(read("raid-missing-recovery", "diary.txt"), /the whole raid was down\. High Priestess Jeklik fell on the retry\./);
    assert.doesNotMatch(read("raid-missing-recovery", "details.txt"), /back on .* feet|I was alive again/);
    for (const contrast of ["raid-changed-roster", "raid-missing-recovery"]) {
        assert.deepEqual(json(contrast, "evidence.json").retained.instanceLoot, raidEvidence.retained.instanceLoot);
    }

    run("road-only", "generate", "--level", "1", "--zone", "Dun Morogh", "--activities", "travel",
        "--duration", "13", "--seed", "61001", "--class", "HUNTER");
    assert.match(read("road-only", "diary.txt"), /I went from Kharanos to South Gate Outpost and back\./);
    assert.equal((read("road-only", "details.txt").match(/South Gate Outpost/g) ?? []).length, 1,
        "expanded Copy keeps the named return in the account once");
    const legs = json("road-only", "evidence.json").retained.travels;
    assert.deepEqual(legs.map(({ origin, arrival }) => [origin.name, arrival.name]),
        [["Kharanos", "South Gate Outpost"], ["South Gate Outpost", "Kharanos"]]);
    assert.ok(legs[0].to <= legs[1].from, "the retained legs establish the order");

    run("local-road", "generate", "--level", "17", "--zone", "Westfall", "--activities", "travel", "--seed", "62803");
    const localLine = "I went from Sentinel Hill to The Jansen Stead";
    assert.ok(read("local-road", "diary.txt").includes(localLine + " and back."));
    const localRows = read("local-road", "trace.sdr").trimEnd().split("\n");
    const awayAt = localRows.findIndex(row => /^E\|\d+\|ZONE_CHANGED\|/.test(row));
    assert.ok(awayAt > 0);
    const away = localRows[awayAt - 1].split("|");
    const awayTime = Number(away[1]);
    const oneWay = join(root, "one-way.sdr");
    writeFileSync(oneWay, [...localRows.slice(0, awayAt + 1), `END|${awayTime + 25000}|manual|ok`].join("\n") + "\n");
    run("one-way", "replay", oneWay);
    assert.ok(read("one-way", "diary.txt").includes(localLine + "."));
    assert.doesNotMatch(read("one-way", "details.txt"), /and back/);

    const interrupted = join(root, "interrupted.sdr");
    const gapStarts = awayTime + 30000;
    writeFileSync(interrupted, localRows.map(row => {
        const fields = row.split("|");
        if (fields[0] === "S" && Number(fields[1]) >= gapStarts && Number(fields[1]) < gapStarts + 20000) {
            fields[18] = "1"; // AFK during the return leg.
        }
        return fields.join("|");
    }).join("\n") + "\n");
    run("interrupted", "replay", interrupted);
    assert.doesNotMatch(read("interrupted", "details.txt"), /and back/);
    const interruptedLegs = json("interrupted", "evidence.json").retained.travels;
    assert.ok(interruptedLegs.some(({ origin, arrival }) => origin.name === "Sentinel Hill" && arrival.name === "The Jansen Stead"));
    assert.ok(interruptedLegs.every(({ continues }) => continues === undefined));

    const stationary = join(root, "stationary.sdr");
    const home = localRows.find(row => row.startsWith("S|0|")).split("|");
    writeFileSync(stationary, localRows.map(row => {
        const fields = row.split("|");
        if (fields[0] === "S") fields.splice(2, 6, ...home.slice(2, 8));
        return fields.join("|");
    }).join("\n") + "\n");
    run("stationary", "replay", stationary);
    assert.doesNotMatch(read("stationary", "diary.txt"), /I went from|I took the road/);
    assert.deepEqual(json("stationary", "evidence.json").retained.travels, []);

    const unnamed = join(root, "unnamed.sdr");
    writeFileSync(unnamed, readFileSync(oneWay, "utf8").trimEnd().split("\n").map(row => {
        const fields = row.split("|");
        if (fields[0] === "S") fields[9] = "~";
        return fields.join("|");
    }).join("\n") + "\n");
    run("unnamed", "replay", unnamed);
    assert.match(read("unnamed", "diary.txt"), /I took the road through Westfall\./);
    assert.deepEqual(json("unnamed", "evidence.json").retained.travels, []);

    run("road-return", "generate", "--level", "29", "--zone", "Wetlands",
        "--activities", "travel,zone-changes,gathering,crafting,leveling", "--duration", "42", "--seed", "61291");
    const roadReturn = read("road-return", "diary.txt");
    assert.match(roadReturn, /I took the road from Wetlands into Loch Modan and back\.[\s\S]*I made[\s\S]*I reached level 30/);
    assert.doesNotMatch(roadReturn, /at Dun Algaz.*Loch Modan/, "the return comes from the route, without a guessed landmark");

    run("clean-run", "generate", "--level", "18", "--zone", "Westfall", "--quest", "102",
        "--activities", "questing,dungeon,loot,leveling", "--seed", "109");
    const clean = read("clean-run", "outing-02-diary.txt");
    const cleanDetails = read("clean-run", "outing-02-details.txt");
    assert.match(clean, /The Deadmines[^\n]*[\s\S]*Rhahk'Zor[^\n]*Sneed/);
    assert.doesNotMatch(clean, /last boss|every boss|received/);
    assert.equal((cleanDetails.match(/Sneed/g) || []).length, 1);
    assert.match(cleanDetails, /I received Rhahk'Zor's Hammer\.\s+Marelda received Taskmaster Axe\./);

    run("quiet-fight", "generate", "--level", "19", "--zone", "Westfall",
        "--activities", "travel,world-pvp", "--seed", "42709");
    const quietFight = read("quiet-fight", "diary.txt");
    assert.match(quietFight, /I beat Rivalthornm at Sentinel Hill\./);
    assert.doesNotMatch(quietFight, /I fought briefly/);
    assert.equal((read("quiet-fight", "details.txt").match(/I beat Rivalthornm at Sentinel Hill\./g) || []).length, 1);

    run("quiet-quest", "generate", "--level", "19", "--zone", "The Barrens", "--quest", "867",
        "--activities", "questing,world-pvp,gathering", "--quest-outcome", "unreadable", "--seed", "20507");
    const quietQuest = read("quiet-quest", "diary.txt");
    assert.match(quietQuest, /At The Dry Hills, I had some of the Witchwing Talons I needed for “Harpy Raiders”\./);
    const quietEvidence = json("quiet-quest", "evidence.json");
    assert.ok(quietEvidence.retained.questObjectiveObservations.some(row =>
        row.changes.some(change => change.key === "Witchwing Talon" && change.from < change.to && !change.done)));
    assert.doesNotMatch(quietQuest, /I grouped with|I fought briefly|I beat|I turned in|I handed/);

    run("mixed", "generate", ...westfall, "--activities", "questing,dungeon", "--seed", "71", "--wipe");
    run("repeat", "generate", ...westfall, "--activities", "questing,dungeon", "--seed", "71", "--wipe", "--input-only");
    run("varied", "generate", ...westfall, "--activities", "questing,dungeon", "--seed", "101", "--wipe", "--input-only");
    assert.equal(read("mixed", "trace.sdr"), read("repeat", "trace.sdr"));
    const eventRows = text => text.split("\n").filter(line => line.startsWith("E|"));
    assert.notDeepEqual(eventRows(read("mixed", "trace.sdr")), eventRows(read("varied", "trace.sdr")));
    const mixed = json("mixed", "evidence.json");
    assert.ok(mixed.retained.quests.some(row => row.questID === 12 && row.state === "turnedIn"));
    assert.ok(mixed.retained.instances.some(row => row.name === "The Deadmines" && row.defeats > 0 && row.successes > 0));
    assert.ok(mixed.retained.groups.length && mixed.outings.some(row => row.main && row.expanded));
    const recovery = "I was alive again";
    assert.ok(!read("mixed", "diary.txt").includes(recovery), "another outing's Details state must not open dungeon Details");
    assert.ok(read("mixed", "details.txt").includes(recovery), "expanded dungeon Copy includes the recovery time");

    run("story-first", "generate", ...westfall,
        "--activities", "questing,dungeon,loot,gathering,crafting,travel", "--prior-outings", "1",
        "--hand-in", "--wipe", "--level-up", "--seed", "71");
    const story = read("story-first", "diary.txt");
    const detail = read("story-first", "outing-02-details.txt");
    assert.match(story, /At The Molsen Farm, I finished hunting Defias Trappers and Defias Smugglers for “The People's Militia”\./);
    assert.match(story, /returned to Gryan Stoutmantle[^\n]+Defias trappers and smugglers/);
    const comeback = read("story-first", "outing-03-diary.txt").split("\n\n").slice(1);
    assert.equal(comeback.length, 1);
    assert.match(comeback[0], /^I died in The Deadmines during the fight with Rhahk'Zor\. By the end, [^.]+ were down too\./);
    assert.ok(comeback[0].endsWith("We got back on our feet, and this time Rhahk'Zor fell. "
        + "I got Rhahk'Zor's Hammer before going on to face Sneed, who fell too."));
    assert.match(read("story-first", "outing-03-details.txt"), /I was alive again at 06:25/);
    assert.match(read("story-first", "outing-03-details.txt"), /Marelca received Taskmaster Axe/);
    assert.doesNotMatch(story, /Taskmaster Axe/);
    assert.deepEqual(read("story-first", "outing-04-diary.txt").split("\n\n").slice(1),
        ["After leaving The Deadmines, I reached level 19 at Moonbrook."]);
    assert.match(read("story-first", "outing-04-details.txt"), /I fought briefly there/);
    assert.doesNotMatch(story, /I mined|Rough Sharpening Stone|I grouped with Marelaa, Marelba/,
        "unrelated work should not follow the militia hand-in in the main diary");
    const mining = detail.match(/I came away with 6 × Copper Ore from mining \(3 at \d\d:\d\d and 3 at \d\d:\d\d\)\./g);
    assert.equal(mining?.length, 1, "Details states the total once and keeps both three-ore receipts with their times");
    const storyEvidence = json("story-first", "evidence.json");
    const miningClaims = storyEvidence.outings[1].expandedClaims.find(row => row.text === mining[0])?.claims;
    assert.equal(miningClaims?.filter(claim => claim.bound && claim.predicate === "gathering.harvested").length, 2,
        "both mining receipts retain their own bound evidence");
    assert.match(detail, /4 × Rough Sharpening Stone/);
    assert.match(detail, /I grouped with Marelaa\./, "the arrival of the group remains available in Details");
    const workTrace = storyEvidence.outings[1].decisionTrace;
    const stones = workTrace.moments.find(moment => moment.title === "Rough Sharpening Stone");
    assert.equal(stones.destination, "details");
    assert.equal(stones.reason, "stronger-subject");
    assert.ok([...stones.lines, ...(stones.sourceLines || [])].some(index => {
        const row = workTrace.lines[index - 1];
        return row.section === "details" && row.copied && row.text.includes("4 × Rough Sharpening Stone");
    }), "the trace points to the exact receipt in expanded Copy");
    const runTrace = storyEvidence.outings[2].decisionTrace;
    const hammer = runTrace.moments.find(moment => moment.title === "Rhahk'Zor's Hammer");
    const axe = runTrace.moments.find(moment => moment.title === "Taskmaster Axe");
    assert.equal(hammer.destination, "main", "the comeback tells the exact personal receipt");
    assert.ok(hammer.lines.some(index => runTrace.lines[index - 1].text.includes("I got Rhahk'Zor's Hammer")));
    assert.equal(axe.destination, "details", "a shared visit does not move a companion's receipt into main");
    const priorTrace = storyEvidence.outings[0].decisionTrace;
    assert.ok(priorTrace.lines.some(line => line.section === "main" && line.settled && line.copied),
        "the trace follows the actual settled reading");

    // Keep the dungeon and Moonbrook stop, but reach the level five minutes later.
    const trace = read("story-first", "trace.sdr");
    const levelTime = trace.match(/^E\|(\d+)\|PLAYER_LEVEL_UP\|/m)[1];
    const later = String(Number(levelTime) + 300_000);
    const delayed = join(root, "delayed-level.sdr");
    writeFileSync(delayed, trace.replace(new RegExp(`^([SEX]\\|)${levelTime}\\|`, "gm"), (_, kind) => `${kind}${later}|`));
    run("delayed-level", "replay", delayed);
    assert.deepEqual(read("delayed-level", "outing-04-diary.txt").split("\n\n").slice(1),
        ["I reached level 19 at Moonbrook."]);

    run("caverns-comeback", "generate", "--level", "18", "--zone", "The Barrens",
        "--activities", "dungeon,leveling", "--wipe", "--seed", "71");
    const caverns = read("caverns-comeback", "diary.txt");
    assert.equal(caverns.match(/^\d+ [A-Z][a-z]{2} \d{4}$/gm)?.length, 1,
        "a dungeon and level-up in a single sitting share one date heading");
    assert.match(caverns, /in Wailing Caverns during the fight with [^\n]+\. By the end, [^.]+ were down too\. We got back on our feet, and this time [^\n]+ fell\./);
    assert.match(caverns, /I reached level 19 once I was outside Wailing Caverns\./);
    assert.equal(caverns.match(/I (?:was in a group|grouped) with [^.]+\./g)?.length, 1,
        "an encounter with the same companions does not introduce them again after the approach");

    run("full-first-run", "generate", ...westfall,
        "--activities", "questing,dungeon,loot,gathering,crafting,travel", "--prior-outings", "1",
        "--hand-in", "--wipe", "--level-up", "--seed", "71", "--full-run", "--input-only");
    run("return-run", "generate", "--level", "19", "--zone", "Westfall",
        "--activities", "dungeon,loot", "--seed", "77", "--full-run", "--input-only");
    // Continue the same character's diary after logout, so the first day's
    // quest copy is settled when the party returns to the dungeon.
    const firstRows = read("full-first-run", "trace.sdr").trimEnd().split("\n");
    const lastFirst = Number(firstRows.pop().split("|")[1]);
    const restart = 18 * 3600_000;
    assert.ok(lastFirst < restart);
    const [opening, ...returnRows] = read("return-run", "trace.sdr").trimEnd().split("\n").slice(2)
        .filter(row => !/^X\|\d+\|identity\|/.test(row))
        .map(row => row.replace(/^((?:S|Q|G|E|X|W|P|C|D|T|END)\|)(\d+)\|/,
            (_, tag, at) => `${tag}${Number(at) + restart}|`));
    const bothVisits = join(root, "both-visits.sdr");
    writeFileSync(bothVisits, [...firstRows, `E|${lastFirst}|PLAYER_LEAVING_WORLD|~|~|~|~`, opening,
        `E|${restart}|PLAYER_ENTERING_WORLD|~|~|~|~`, ...returnRows].join("\n") + "\n");
    run("both-visits", "replay", bothVisits);
    const bothEvidence = json("both-visits", "evidence.json");
    assert.deepEqual(bothEvidence.retained.instances.map(row => [row.name, row.successes, row.defeats]),
        [["The Deadmines", 7, 1], ["The Deadmines", 7, 0]]);
    const mainClaims = bothEvidence.outings[1].mainClaims.flatMap(block => block.claims);
    assert.ok(mainClaims.some(claim => claim.bound && claim.predicate === "quest.objectives-met"
        && claim.words.includes("Defias Trappers and Defias Smugglers")),
        "the named hunt remains bound to the archived objective evidence");
    const firstReading = read("both-visits", "diary.txt");
    assert.deepEqual(firstReading.match(/^\d+ Nov 2026$/gm), ["29 Nov 2026", "30 Nov 2026"]);
    assert.doesNotMatch(firstReading, /^.*\b\d{2}:\d{2}/m, "the story does not open every short chapter with a clock");
    assert.match(firstReading, /Cookie was the last boss to fall\.\n\nAfter leaving The Deadmines, I reached level 19 at Moonbrook\./);
    assert.match(firstReading, /I reached level 19 at Moonbrook\.\n\n\nI grouped with/,
        "the separate sitting has more space without another timestamp");
    assert.match(read("both-visits", "outing-03-diary.txt"), /^30 Nov 2026\n\nThe Deadmines\n\n/);
    assert.match(read("both-visits", "outing-03-details.txt"), /^30 Nov 2026, 06:22\n\n/);
    assert.match(firstReading, /At Jangolode Mine, I hunted Defias Trappers and Defias Smugglers for “The People's Militia”\./);
    const progressClaims = bothEvidence.outings[0].mainClaims.flatMap(block => block.claims);
    assert.ok(progressClaims.some(claim => claim.bound && claim.predicate === "quest.progressed"
        && claim.words.includes("At Jangolode Mine, I hunted")), "the first outing binds the named hunt to retained evidence");
    assert.match(firstReading, /I died in The Deadmines[^\n]+ By the end, Marelaa, Marelba, Marelca and Marelda were down too\./);
    assert.match(firstReading, /We got back on our feet, and this time Rhahk'Zor fell\. I got Rhahk'Zor's Hammer\./);
    const victories = firstRows.flatMap(row => {
        const encounter = row.match(/^X\|(\d+)\|encounter\|\d+\|([^|]+)\|[^|]*\|[^|]*\|success$/);
        return encounter ? [{ at: Number(encounter[1]), boss: decodeURIComponent(encounter[2]) }] : [];
    }).sort((a, b) => a.at - b.at);
    const [penultimate, finale] = victories.slice(-2);
    assert.deepEqual([penultimate.boss, finale.boss], ["Edwin VanCleef", "Cookie"]);
    const moonbrookLevel = firstRows.find(row => /^E\|\d+\|PLAYER_LEVEL_UP\|19\|/.test(row));
    assert.ok(penultimate.at < finale.at && finale.at < Number(moonbrookLevel.split("|")[1]),
        "the first run records VanCleef, Cookie, then the level-up in timestamp order");
    assert.doesNotMatch(read("both-visits", "outing-03-diary.txt"), /Sneed|Gilnid|Mr\. Smite|Captain Greenskin|Edwin VanCleef/);
    const fullDetails = read("both-visits", "outing-03-details.txt");
    for (const [index, victory] of victories.slice(1, -1).entries()) {
        const at = fullDetails.indexOf(victory.boss);
        assert.ok(at >= 0 && (index === 0 || fullDetails.indexOf(victories[index].boss) < at),
            "Details keeps the routine victories in encounter order");
    }
    assert.match(firstReading, /Cookie was the last boss to fall\.[\s\S]*After leaving The Deadmines, I reached level 19 at Moonbrook\.[\s\S]*We ran The Deadmines again\./);
    assert.doesNotMatch(firstReading, /The encounter with .* ended in victory|Taskmaster Axe/);

    const partialPath = join(root, "partial-long.sdr");
    writeFileSync(partialPath, read("full-first-run", "trace.sdr").replace(/^X\|\d+\|encounter\|2746\|[^\n]*\n/gm, ""));
    run("partial-long", "replay", partialPath);
    const partial = read("partial-long", "outing-03-diary.txt");
    assert.match(partial, /I got Rhahk'Zor's Hammer\.[\s\S]*Edwin VanCleef fell\./);
    assert.doesNotMatch(partial, /Sneed|Gilnid|Mr\. Smite|Captain Greenskin|Cookie|last boss/);
    assert.match(read("partial-long", "outing-03-details.txt"), /Sneed fell\.[\s\S]*Captain Greenskin fell\./);

    run("quiet-work", "generate", "--level", "18", "--zone", "Westfall", "--activities", "crafting");
    assert.match(read("quiet-work", "diary.txt"), /I made[^\n]+Rough Sharpening Stone/,
        "ordinary work can carry its own outing");
    assert.doesNotMatch(read("quiet-work", "diary.txt"), /I took the road/, "stationary work does not suggest a journey");
    assert.doesNotMatch(read("quiet-work", "diary.txt"), /\d+ × Rough Sharpening Stone/);
    assert.match(read("quiet-work", "details.txt"), /\d+ × Rough Sharpening Stone/);

    run("crafting-pair", "generate", "--level", "12", "--zone", "Orgrimmar", "--activities", "crafting",
        "--crafting-pair", "--prior-outings", "1", "--seed", "61123");
    const pairedWork = json("crafting-pair", "evidence.json");
    const [prior, sharpening, weightstone] = pairedWork.retained.workmanship;
    assert.ok(prior.first && sharpening.first && !weightstone.first);
    assert.equal(weightstone.recipeID, prior.recipeID);
    assert.notEqual(weightstone.diaryRecordID, prior.diaryRecordID);
    assert.match(read("crafting-pair", "outing-02-diary.txt"),
        /I made Rough Sharpening Stones and Rough Weightstones at Valley of Strength\./);
    const receipts = pairedWork.outings[1].expandedClaims.flatMap(row => row.claims);
    for (const batch of [sharpening, weightstone]) {
        assert.ok(receipts.some(claim => claim.bound && claim.predicate === "work.made"
            && claim.words === `I made ${batch.quantity} × ${batch.name}.`));
    }

    const craftReceiptTrace = fileURLToPath(new URL("./ReviewCases/crafting-receipts/original.sdr", import.meta.url));
    run("late-craft-receipt", "replay", craftReceiptTrace);
    const lateCraft = json("late-craft-receipt", "evidence.json");
    const [unknownRecipe, repeatRecipe] = lateCraft.retained.workmanship;
    assert.deepEqual(lateCraft.retained.workmanship.map(row => row.quantity), [2, 3]);
    assert.ok(unknownRecipe.firstProduct && !unknownRecipe.firstRecipe && !unknownRecipe.recipeID);
    assert.ok(repeatRecipe.firstRecipe && repeatRecipe.recipeID && !repeatRecipe.firstProduct && !repeatRecipe.first);
    const repeatDecision = lateCraft.outings[1].decisionTrace;
    const workMoments = repeatDecision.moments.filter(row => row.kind === "workmanship");
    assert.deepEqual(workMoments.map(row => [row.at, row.destination]), [[repeatRecipe.t, "main"]]);
    assert.equal((read("late-craft-receipt", "outing-02-details.txt").match(/3 × Rough Weightstone/g) || []).length, 1);

    run("unfinished-handin", "generate", ...westfall, "--activities", "questing", "--quest-outcome", "complete");
    const complete = json("unfinished-handin", "evidence.json");
    assert.ok(complete.retained.quests.some(row => row.state === "objectivesMet"));
    assert.ok(!complete.retained.quests.some(row => row.state === "turnedIn"));

    run("history", "generate", ...westfall, "--activities", "questing", "--prior-outings", "1", "--quest-outcome", "hand-in");
    const history = json("history", "evidence.json");
    assert.ok(history.outings.length >= 2);
    assert.ok(history.retained.quests.some(row => row.state === "turnedIn"));
    assert.ok(history.outings[1].timestamp - history.outings[0].timestamp > 3600);
    const start = history.retained.quests.filter(row => row.state === "accepted");
    assert.equal(start.length, 1);
    const handIn = history.retained.quests.find(row => row.state === "turnedIn");
    assert.equal(handIn.handInNpcID, 234);
    assert.ok(history.retained.quests.some(row => row.state === "progress" && row.t < history.outings[1].timestamp));
    // A real world gap breaks the addon's quest continuity. The same fictional
    // quest still carries across the two dates without a second acceptance.
    assert.notEqual(handIn.cycle, start[0].cycle);
    const firstDay = read("history", "outing-01-diary.txt");
    const secondDay = read("history", "outing-02-diary.txt");
    assert.match(firstDay, /^29 Nov 2026\n\n/);
    assert.doesNotMatch(firstDay, /Gryan Stoutmantle|30 November/);
    assert.match(secondDay, /^30 Nov 2026\n\n[\s\S]+Gryan Stoutmantle/);
    assert.doesNotMatch(secondDay, /29 November/);

    run("revision", "replay", join(root, "repeat", "trace.sdr"));
    assert.equal(read("mixed", "diary.txt"), read("revision", "diary.txt"));
    assert.equal(read("mixed", "details.txt"), read("revision", "details.txt"));

    run("outdoors", "generate", "--level", "18", "--zone", "Westfall", "--group", "2", "--seed", "41",
        "--activities", "travel,zone-changes,world-pvp,gathering,crafting,loot,battleground,leveling");
    const outdoors = json("outdoors", "evidence.json");
    assert.ok(outdoors.retained.route.some(row => row.kind === "road"));
    assert.ok(outdoors.input.zones.includes("Elwynn Forest"));
    assert.ok(outdoors.retained.gathering.some(row => row.yield.some(item => item.itemID === 2770)));
    assert.ok(outdoors.retained.workmanship.length && outdoors.retained.worldPvP.length);
    assert.ok(outdoors.retained.matches.some(row => row.id === 489 && row.state === "noboard" && row.winner !== undefined));
    assert.ok(outdoors.retained.creatures.some(row => row.receipts > 0) && outdoors.retained.levels.some(row => row.level === 19));
    assert.match(read("outdoors", "diary.txt"), /My side won in Warsong Gulch\./);
    assert.doesNotMatch(read("outdoors", "diary.txt"), /I mined|Rough Sharpening Stone/);
    assert.match(read("outdoors", "details.txt"), /× Rough Sharpening Stone/);

    const customOut = mkdtempSync(fileURLToPath(new URL("../../Core/scenario-test-", import.meta.url)));
    try {
        const custom = spawnSync(process.execPath, [runner, "replay", join(root, "repeat", "trace.sdr"),
            "--out", customOut], { encoding: "utf8" });
        assert.equal(custom.status, 0, custom.stderr);
        assert.equal(readFileSync(join(customOut, "diary.txt"), "utf8"), read("mixed", "diary.txt"));
    } finally {
        rmSync(customOut, { force: true, recursive: true });
    }

    const invalid = spawnSync(process.execPath, [runner, "generate", "--level", "4", "--zone", "Westfall",
        "--activities", "dungeon", "--input-only", "--out", join(root, "invalid")], { encoding: "utf8" });
    assert.equal(invalid.status, 1);
    assert.match(invalid.stderr, /Deadmines/i);
    console.log("Scenario CLI regression checks passed.");
} finally {
    rmSync(root, { force: true, recursive: true });
}
