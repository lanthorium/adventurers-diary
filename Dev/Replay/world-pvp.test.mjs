import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const cli = fileURLToPath(new URL("./world-pvp.mjs", import.meta.url));
const me = ['Player-10-00000001', '"Rowan-Oak-Normal-EU"', '0x511', '0x80000000'];
const attacker = ['Player-10-00000002', '"Bracken-Ash-Normal-EU"', '0x10548', '0x80000000'];
const other = ['Player-10-00000003', '"Fern-Ash-Normal-EU"', '0x10548', '0x80000000'];
const creature = ['Creature-0-1-0-2-3-0000000004', '"Boar"', '0xa48', '0x80000000'];
const nobody = ['0000000000000000', 'nil', '0x80000000', '0x80000000'];
const header = "COMBAT_LOG_VERSION,22,ADVANCED_LOG_ENABLED,1,BUILD_VERSION,1.60.1,PROJECT_ID,18";
const outdoors = 'ZONE_CHANGE,0,"Elwynn Forest",0';
const row = (event, source, target, ...data) => [event, ...source, ...target, ...data].join(",");
const snapshot = (unit, hp) =>
    [unit[0], nobody[0], hp, 1000, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1429, 0, 20];
const damage = (event, source, target, hp, amount, overkill = -1) =>
    row(event, source, target, ...(event.startsWith("SWING") ? [] : [123, '"Arrow, Barbed"', '0x1']),
        ...snapshot(event === "SWING_DAMAGE" ? source : target, hp), amount, amount, overkill, 1, 0, 0, 0);

function run(entries) {
    const root = mkdtempSync(join(tmpdir(), "diary-world-pvp-"));
    try {
        const path = join(root, "WoWCombatLog.txt");
        const lines = entries.map(([time, event]) => `12/6/2026 ${time}  ${event}`);
        writeFileSync(path, lines.join("\r\n") + "\r\n");
        const result = spawnSync(process.execPath, [cli, path, "--player", "Rowan-Oak-Normal-EU"], { encoding: "utf8" });
        assert.equal(result.status, 0, result.stderr);
        return JSON.parse(result.stdout).encounters;
    } finally {
        rmSync(root, { recursive: true, force: true });
    }
}

test("keeps a low-health attacker separate from the player the character killed", () => {
    const [attack, win, repeated] = run([
        ["21:04:00.0000", header], ["21:04:00.0001", outdoors],
        ["21:04:20.0000", damage("SPELL_DAMAGE", creature, me, 280, 100)],
        ["21:04:39.0000", damage("RANGE_DAMAGE", attacker, me, 140, 150)],
        ["21:04:40.0000", damage("SWING_DAMAGE", attacker, me, 950, 30)],
        ["21:04:40.0000", damage("SWING_DAMAGE_LANDED", attacker, me, 110, 30)],
        ["21:04:46.0000", damage("SPELL_DAMAGE", me, other, 30, 50)],
        ["21:04:50.0000", row("PARTY_KILL", me, other, 0)],
        ["21:04:50.0001", damage("SPELL_DAMAGE", me, other, 0, 40, 10)],
        ["21:04:50.0002", row("UNIT_DIED", nobody, other, 0)],
        ["21:05:12.0000", damage("SPELL_DAMAGE", attacker, me, 600, 50)],
    ]);
    assert.equal(attack.opponent.name, "Bracken-Ash-Normal-EU");
    assert.equal(attack.openingHit.direction, "incoming");
    assert.equal(attack.openingHit.spell, "Arrow, Barbed");
    assert.equal(attack.openingHit.line, 4);
    assert.deepEqual(attack.openingHit.playerHealth, { before: 290, after: 140, max: 1000 });
    assert.equal(attack.hits, 2);
    assert.deepEqual(attack.outcomes, []);
    assert.equal(win.opponent.name, "Fern-Ash-Normal-EU");
    assert.equal(win.openingHit.direction, "outgoing");
    assert.equal(win.hits, 2);
    assert.deepEqual(win.outcomes, [{ kind: "kill", at: "12/6/2026 21:04:50.0000", line: 8 }]);
    assert.equal(repeated.openingHit.line, 11);
});

test("requires direct evidence for a loss and keeps a kill with no observed opener", () => {
    const [loss, kill, unknown] = run([
        ["21:00:00.0000", header], ["21:00:00.0001", outdoors],
        ["21:00:01.0000", damage("SPELL_DAMAGE", attacker, me, 0, 210, 10)],
        ["21:00:01.0010", row("UNIT_DIED", nobody, me, 0)],
        ["21:10:01.0000", row("PARTY_KILL", me, other, 0)],
        ["21:10:03.0000", row("UNIT_DIED", nobody, other, 0)],
        ["21:10:08.0000", damage("SPELL_DAMAGE", attacker, me, 900, 50)],
        ["21:10:09.0000", damage("SPELL_DAMAGE", creature, me, 0, 1000, 100)],
        ["21:10:09.0010", row("UNIT_DIED", nobody, me, 0)],
    ]);
    assert.equal(loss.openingHit.playerHealth.before, 200);
    assert.deepEqual(loss.outcomes, [{ kind: "death", at: "12/6/2026 21:00:01.0010", line: 4, damageLine: 3 }]);
    assert.equal(kill.openingHit, null);
    assert.equal(kill.outcomes[0].kind, "kill");
    assert.deepEqual(unknown.outcomes, []);
});

test("retains sparse evidence and keeps instances and zone boundaries out of an encounter", () => {
    const ordinary = header.replace("ENABLED,1", "ENABLED,0");
    const friendly = attacker.map((field, index) => index === 2 ? "0x518" : field);
    const [first, second] = run([
        ["21:00:00.0000", ordinary], ["21:00:00.0001", outdoors],
        ["21:00:01.0000", row("SWING_DAMAGE", attacker, me, 85, 100, -1, 1, 0, 0, 0)],
        ["21:00:02.0000", 'ZONE_CHANGE,34,"The Stockade",1'],
        ["21:00:03.0000", row("PARTY_KILL", me, attacker, 0)],
        ["21:00:04.0000", outdoors],
        ["21:00:05.0000", row("SWING_DAMAGE", friendly, me, 85, 100, -1, 1, 0, 0, 0)],
        ["21:00:06.0000", row("PARTY_KILL", me, attacker, 0)],
    ]);
    assert.equal(first.hits, 1);
    assert.equal(first.openingHit.playerHealth, undefined);
    assert.deepEqual(first.outcomes, []);
    assert.equal(second.hits, 0);
    assert.equal(second.outcomes[0].line, 8);
});

test("keeps both confirmed outcomes when the two players kill each other", () => {
    const kill = [
        row("PARTY_KILL", me, attacker, 0),
        damage("SPELL_PERIODIC_DAMAGE", me, attacker, 0, 35, 10),
        row("UNIT_DIED", nobody, attacker, 0),
    ];
    const death = row("UNIT_DIED", nobody, me, 0);
    for (const [ends, order] of [
        [[...kill, death], ["kill", "death"]],
        [[death, ...kill], ["death", "kill"]],
    ]) {
        const encounters = run([
            ["21:00:00.0000", header], ["21:00:00.0001", outdoors],
            ["21:00:01.0000", damage("SPELL_DAMAGE", attacker, me, 0, 90, 10)],
            ...ends.map((event, index) => ["21:00:01.000" + (index + 1), event]),
        ]);
        assert.equal(encounters.length, 1);
        assert.deepEqual(encounters[0].outcomes.map(outcome => outcome.kind), order);
        assert.equal(encounters[0].outcomes.find(outcome => outcome.kind === "death").damageLine, 3);
    }
});
