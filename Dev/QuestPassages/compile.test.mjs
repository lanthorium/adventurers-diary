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

test("an approved ownership decision preserves the competing research claims", t => {
    const { rows, output } = setup(t);
    const inventory = join(output, "..", "inventory.jsonl");
    const approved = join(output, "..", "approved.jsonl");
    const conflict = { record_type: "ownership_conflict", subject_id: 990001, status: "unresolved",
        competing_partitions: ["EK", "SPECIAL"] };
    const collected = rows.filter(row => row.quest_id).map(row => ({ ...row, record_type: "quest" }));
    writeFileSync(inventory, [...collected, conflict].map(row => JSON.stringify(row)).join("\n"));
    const review = { record_type: "ownership_resolution", subject_id: 990001, review_status: "approved",
        owner_partition: "EK", reason: "Both manuscripts refer to the same ferry hand-in.", source_refs: ["fixture:invented"] };
    function audit(input) {
        writeFileSync(approved, input.map(row => JSON.stringify(row)).join("\n"));
        return spawnSync(process.execPath, [compiler, "--coverage", "69893", output, inventory, approved], { encoding: "utf8" });
    }
    assert.match(audit(rows).stderr, /unresolved ownership conflict/);
    assert.match(audit([...rows, { ...review, owner_partition: "SPECIAL" }]).stderr, /ownership decision differs/);
    const result = audit([...rows, review]);
    assert.equal(result.status, 0, result.stderr);
    const [, quest] = readFileSync(output, "utf8").trim().split("\n").map(line => JSON.parse(line));
    assert.equal(quest.status, "enabled");
    assert.equal(quest.owner_partition, "EK");
    assert.deepEqual(quest.competing_partitions, ["EK", "SPECIAL"]);
    assert.equal(quest.ownership_resolution.reason, review.reason);
});

test("coverage accounts for every collected quest without counting drafts or arc-only prose as hand-ins", t => {
    const { rows, output } = setup(t);
    const inventory = join(output, "..", "inventory.jsonl");
    const approved = join(output, "..", "approved.jsonl");
    const extra = (quest, availability_status = "unverified") => ({ record_type: "quest", quest_id: quest,
        title: "Quest " + quest, owner_partition: "SPECIAL", availability_status });
    const draft = { record_type: "passage", subject_type: "quest", subject_id: 990005, passage_type: "completion",
        prose: "Draft ending.", source_partition: "SPECIAL" };
    const additionalDraft = { ...draft, subject_id: 990009, passage_id: "quest:harbour", variant_id: "draft",
        review_status: "draft", source_refs: ["fixture:invented"], prose: "I brought the harbour master a lantern." };
    const hold = { record_type: "verification_hold", subject_id: 990009,
        reason: "The current recipient has no matching hand-in record.", source_refs: ["fixture:invented"] };
    const unavailable = { ...hold, subject_id: 990010, unavailable_in_build: 69893 };
    const otherBuild = { ...unavailable, subject_id: 990011, unavailable_in_build: 71139 };
    const collected = rows.filter(row => row.quest_id).map(row => ({ ...row, record_type: "quest" }));
    const conflict = { record_type: "ownership_conflict", subject_id: 990007, status: "unresolved",
        competing_partitions: ["SPECIAL", "EK"] };
    writeFileSync(inventory, [...collected, extra(990005), extra(990006), extra(990007),
        extra(990008, "confirmed_unavailable"), extra(990009), extra(990010), extra(990011), conflict, draft].map(row => JSON.stringify(row)).join("\n"));
    const runtimeRows = rows.filter(row => row.passage_id !== "quest:clapper:base");
    writeFileSync(approved, [...runtimeRows, additionalDraft, hold, unavailable, otherBuild].map(row => JSON.stringify(row)).join("\n"));
    const result = spawnSync(process.execPath, [compiler, "--coverage", "69893", output, inventory, approved], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
    const [summary, ...quests] = readFileSync(output, "utf8").trim().split("\n").map(line => JSON.parse(line));
    assert.equal(summary.total, collected.length + 7);
    const record = quest => quests.find(row => row.quest_id === quest);
    assert.equal(record(990001).status, "enabled");
    assert.equal(record(990005).status, "draft_pending_review");
    assert.equal(record(990009).status, "draft_pending_review");
    assert.equal(record(990009).variants, undefined);
    assert.deepEqual(record(990009).verification_hold, { reason: hold.reason, source_refs: hold.source_refs });
    assert.equal(record(990006).status, "needs_hand_in_prose");
    assert.equal(record(990007).status, "ownership_conflict");
    assert.deepEqual(record(990007).competing_partitions, ["SPECIAL", "EK"]);
    assert.equal(record(990008).status, "confirmed_unavailable");
    assert.equal(record(990003).status, "needs_hand_in_prose");
    assert.equal(record(990010).status, "confirmed_unavailable");
    assert.equal(record(990010).inventory_availability_status, "unverified");
    assert.deepEqual(record(990010).verification_hold, {
        reason: hold.reason, source_refs: hold.source_refs, unavailable_in_build: 69893,
    });
    assert.equal(record(990011).status, "needs_hand_in_prose");

    writeFileSync(approved, [...runtimeRows, { ...unavailable, unavailable_in_build: "69893" }].map(row => JSON.stringify(row)).join("\n"));
    const invalidBuild = spawnSync(process.execPath, [compiler, "--coverage", "69893", output, inventory, approved], { encoding: "utf8" });
    assert.equal(invalidBuild.status, 1);
    assert.match(invalidBuild.stderr, /unavailable_in_build requires a positive integer/);

    writeFileSync(approved, [...runtimeRows, { ...hold, subject_id: 990001 }].map(row => JSON.stringify(row)).join("\n"));
    const conflictingHold = spawnSync(process.execPath, [compiler, "--coverage", "69893", output, inventory, approved], { encoding: "utf8" });
    assert.equal(conflictingHold.status, 1);
    assert.match(conflictingHold.stderr, /approved quest still has a verification hold/);

    rows.find(row => row.quest_id === 990001).owner_partition = "SPECIAL";
    writeFileSync(approved, rows.map(row => JSON.stringify(row)).join("\n"));
    const mismatch = spawnSync(process.execPath, [compiler, "--coverage", "69893", output, inventory, approved], { encoding: "utf8" });
    assert.equal(mismatch.status, 1);
    assert.match(mismatch.stderr, /approved owner partition differs/);
});

function setup(t) {
    const folder = mkdtempSync(join(tmpdir(), "adventurers-diary-quests-"));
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

test("an instance fallback can guard its exact known recipient", t => {
    const { rows, output, run } = setup(t);
    const passage = rows.find(row => row.passage_id === "quest:bell" && row.variant_id === "keeper");
    passage.required_facts = [{ fact: "hand_in_instance", value: 230, recipient: 41 }];
    const result = run(rows);
    assert.equal(result.status, 0, result.stderr);
    assert.match(readFileSync(output, "utf8"), /fact = "hand_in_instance", value = 230, recipient = 41/);
    passage.required_facts[0].recipient = 0;
    assert.match(run(rows).stderr, /recipient requires a positive NPC ID/);
});

test("the runtime compiler refuses to publish a held quest or arc anchor", t => {
    const { rows, run } = setup(t);
    const hold = subject_id => ({ record_type: "verification_hold", subject_id,
        reason: "The current recipient has no matching hand-in record.", source_refs: ["fixture:invented"] });
    const direct = run(rows, [hold(990001)]);
    assert.equal(direct.status, 1);
    assert.match(direct.stderr, /approved quest still has a verification hold/);
    const arcOnly = rows.filter(row => row.passage_id !== "quest:clapper:base");
    const arc = run(arcOnly, [hold(990003)]);
    assert.equal(arc.status, 1);
    assert.match(arc.stderr, /approved quest still has a verification hold/);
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

test("an explicitly enabled quest manuscript publishes on hand-in despite an unresolved hold", t => {
    const { rows, output, run } = setup(t);
    const quest = { ...rows.find(row => row.quest_id === 990001), quest_id: 990012,
        review_status: "draft", availability_status: "unverified" };
    const manuscript = { record_type: "passage", subject_type: "quest", subject_id: quest.quest_id,
        passage_type: "completion", passage_id: "quest:990012:completion", variant_id: "manuscript",
        prose: "I brought the harbour master a lantern.", review_status: "draft",
        publication_status: "enabled_on_recorded_hand_in", source_refs: ["fixture:invented"] };
    const hold = { record_type: "verification_hold", subject_id: quest.quest_id,
        reason: "There is no independent hand-in record.", source_refs: ["fixture:invented"] };
    const enabled = run(rows, [quest, manuscript, hold]);
    assert.equal(enabled.status, 0, enabled.stderr);
    assert.match(readFileSync(output, "utf8"), /I brought the harbour master a lantern/);

    const blocked = run(rows, [quest, manuscript, { ...hold, unavailable_in_build: 69893 }]);
    assert.equal(blocked.status, 1);
    assert.match(blocked.stderr, /quest is unavailable in this build/);
    const arc = rows.find(row => row.subject_type === "arc");
    const arcOverride = run(rows, [{ ...arc, variant_id: "override", review_status: "draft",
        publication_status: manuscript.publication_status }]);
    assert.equal(arcOverride.status, 1);
    assert.match(arcOverride.stderr, /requires a draft quest completion/);
});
