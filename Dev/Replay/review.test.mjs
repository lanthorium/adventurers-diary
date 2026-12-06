import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const runner = fileURLToPath(new URL("./scenario.mjs", import.meta.url));
const out = mkdtempSync(join(tmpdir(), "diary-review-test-"));
try {
    const result = spawnSync(process.execPath, [runner, "review", "--out", out], { encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
    const proof = JSON.parse(readFileSync(join(out, "review.json"), "utf8"));
    const crafting = proof.cases.find(entry => entry.name === "same-stop-crafting");
    const readings = crafting.readings;
    assert.deepEqual(readings.map(reading => reading.role), ["original", "comparable", "contrast"]);
    assert.equal(new Set(readings.map(reading => reading.traceSha256)).size, 3);
    assert.ok(readings[0].outings >= 2);
    assert.deepEqual(proof.failures, []);
    for (const reading of readings) {
        const bundle = join(out, crafting.name, reading.role, "after");
        const metadata = JSON.parse(readFileSync(join(bundle, "revision.json"), "utf8"));
        assert.equal(metadata.addon.commit, proof.addon.commit);
        assert.equal(metadata.traceSha256, reading.traceSha256);
        assert.ok(readFileSync(join(bundle, "diary.txt"), "utf8").length);
        assert.ok(readFileSync(join(bundle, "details.txt"), "utf8").length);
    }
    console.log("Diary review bundle and the tracked Copy checks passed.");
} finally {
    rmSync(out, { recursive: true, force: true });
}
