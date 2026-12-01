import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";
import assert from "node:assert/strict";

const compiler = fileURLToPath(new URL("./compile.mjs", import.meta.url));
const fixture = new URL("../../tests/fixtures/QuestPassages.jsonl", import.meta.url);
const expected = new URL("../../tests/fixtures/QuestPassages.lua", import.meta.url);

function setup(t) {
    const folder = mkdtempSync(join(tmpdir(), "social-diary-quests-"));
    t.after(() => rmSync(folder, { recursive: true, force: true }));
    const rows = readFileSync(fixture, "utf8").trim().split("\n").map(line => JSON.parse(line));
    const output = join(folder, "catalog.lua");
    function run(...groups) {
        const files = groups.map((group, index) => {
            const input = join(folder, index + ".jsonl");
            writeFileSync(input, group.map(row => JSON.stringify(row)).join("\n"));
            return input;
        });
        return spawnSync(process.execPath, [compiler, "69893", output, ...files], { encoding: "utf8" });
    }
    return { rows, output, run };
}

test("the combined catalog is deterministic and matches the Lua replay fixture", t => {
    const { rows, output, run } = setup(t);
    const result = run(rows.slice(0, 4).reverse(), rows.slice(4).reverse());
    assert.equal(result.status, 0, result.stderr);
    assert.equal(readFileSync(output, "utf8"), readFileSync(expected, "utf8").replace(/\r\n/g, "\n"));
});

test("invalid evidence leaves the previous catalog untouched", t => {
    const { rows, output, run } = setup(t);
    writeFileSync(output, "previous catalog");
    const passage = rows.find(row => row.passage_id === "quest:bell" && row.variant_id === "keeper");
    passage.excluded_facts = [{ fact: "quest_turned_in", quest_id: 990002 }];
    const result = run(rows);
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stderr, /cannot prove exclusion/);
    assert.equal(readFileSync(output, "utf8"), "previous catalog");
    delete passage.excluded_facts;
    passage.knowledge_requirements = null;
    const missingKnowledge = run(rows);
    assert.equal(missingKnowledge.status, 1);
    assert.match(missingKnowledge.stderr, /knowledge_requirements must be an array/);
    assert.equal(readFileSync(output, "utf8"), "previous catalog");
});

test("combat wording requires a reviewed matching objective", t => {
    const { rows, output, run } = setup(t);
    const quest = rows.find(row => row.quest_id === 990001);
    const passage = rows.find(row => row.passage_id === "quest:bell" && row.variant_id === "ferryman");
    passage.combat_ending = "I spoke to the ferryman.";
    assert.match(run(rows).stderr, /requires a quest completion with a combat_objective/);
    quest.combat_objective = { index: 1, npc_id: 0, count: 10, singular: "wolf", plural: "wolves" };
    assert.match(run(rows).stderr, /requires an NPC ID/);
    quest.combat_objective.npc_id = 42;
    const valid = run(rows);
    assert.equal(valid.status, 0, valid.stderr);
    const generated = readFileSync(output, "utf8");
    assert.match(generated, /words = L\["%s wolf\|%s wolves##plural"\]/);
    assert.match(generated, /combatEnding = L\["I spoke to the ferryman\."\]/);
});

test("unresolved dependencies and duplicate canonical IDs are reported", t => {
    const { rows, run } = setup(t);
    const duplicate = run(rows, [rows.find(row => row.quest_id === 990002)]);
    assert.equal(duplicate.status, 1);
    assert.match(duplicate.stderr, /duplicate quest_id 990002/);
    const duplicateVariant = run(rows, [rows.find(row => row.passage_id === "quest:bell" && row.variant_id === "keeper")]);
    assert.equal(duplicateVariant.status, 1);
    assert.match(duplicateVariant.stderr, /duplicate passage variant quest:bell\/keeper/);
    const missing = run(rows.filter(row => row.quest_id !== 990002));
    assert.equal(missing.status, 1);
    assert.match(missing.stderr, /unresolved quest 990002/);
});


test("research import rejects unresolved subjects and duplicate variants", t => {
    const { rows, output, run } = setup(t);
    const input = join(output, "..", "research.jsonl");
    const start = () => spawnSync(process.execPath, [compiler, "--research", output, input], { encoding: "utf8" });
    const passage = { ...rows.find(row => row.passage_id === "quest:bell"), review_status: "draft" };
    writeFileSync(input, JSON.stringify(passage) + "\n");
    const missing = start();
    assert.equal(missing.status, 1);
    assert.match(missing.stderr, /unresolved quest 990001/);
    const linked = [rows.find(row => row.quest_id === 990001), passage, passage];
    writeFileSync(input, linked.map(row => JSON.stringify(row)).join("\n"));
    const duplicate = start();
    assert.equal(duplicate.status, 1);
    assert.match(duplicate.stderr, /duplicate passage variant/);
});

test("the research input stays disabled in the publishing compiler", t => {
    const { rows, output, run } = setup(t);
    const draft = { ...rows.find(row => row.passage_id === "quest:bell" && row.variant_id === "base"),
        variant_id: "draft", prose: "I found a silver bell beneath the old ferry.", review_status: "draft" };
    const approvedQuest = rows.find(row => row.quest_id === 990001);
    const candidate = run([approvedQuest, draft]);
    assert.equal(candidate.status, 1);
    assert.match(candidate.stderr, /No approved passages/);

    const combined = run(rows, [draft]);
    assert.equal(combined.status, 0, combined.stderr);
    assert.equal(readFileSync(output, "utf8"), readFileSync(expected, "utf8").replace(/\r\n/g, "\n"));
});
