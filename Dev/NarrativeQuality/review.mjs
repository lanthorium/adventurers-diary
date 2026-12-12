import { spawnSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { mkdirSync, writeFileSync } from "node:fs";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const entry = join(here, "run.lua");
const usage = [
    "node Dev/NarrativeQuality/review.mjs snapshot ADDON OUT [CASE ...]",
    "node Dev/NarrativeQuality/review.mjs blind BEFORE AFTER OUT [CASE ...]",
    "Set LUAJIT to a LuaJIT or texluajit executable, and REVIEW_SEED to reproduce a blind ordering.",
].join("\n");

const defaults = ["main", "count-only", "offer-only", "recipient-conflict", "held-out", "archive"];
const valid = new Set([...defaults, "reverse", "renamed", "other-owner", "routine", "duplicate", "reordered", "extended"]);
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");

function render(addon, name) {
    const candidates = process.env.LUAJIT ? [process.env.LUAJIT] : ["luajit", "texluajit"];
    for (const executable of candidates) {
        const tex = /^texluajit(?:\.exe)?$/i.test(basename(executable));
        const args = [...(tex ? ["--luaonly"] : []), entry, "report", resolve(addon), name];
        const result = spawnSync(executable, args, { cwd: root, maxBuffer: 8 * 1024 * 1024 });
        if (result.error?.code === "ENOENT") continue;
        if (result.error) throw result.error;
        if (result.status !== 0) {
            const detail = result.stderr.toString().trim() || result.stdout.toString().trim()
                || `LuaJIT exited with ${result.signal || result.status}`;
            throw new Error(`${name}: ${detail}`);
        }
        const markdown = result.stdout.toString("utf8").replace(/\r\n/g, "\n").replace(/\n+$/, "\n");
        return Buffer.from(markdown, "utf8");
    }
    throw new Error("LuaJIT was not found. Set LUAJIT to the executable path.");
}

function cases(args) {
    const names = args.length ? args : defaults;
    if (new Set(names).size !== names.length || names.some((name) => !valid.has(name))) {
        throw new Error(`Choose distinct cases from ${[...valid].join(", ")}.`);
    }
    return names;
}

function snapshot(addon, output, names) {
    const files = names.map((name) => [name, render(addon, name)]);
    mkdirSync(output);
    for (const [name, bytes] of files) writeFileSync(join(output, `${name}.md`), bytes, { flag: "wx" });
}

function blind(before, after, output, names) {
    const seed = process.env.REVIEW_SEED || randomBytes(16).toString("hex");
    const key = { seed, before: resolve(before), after: resolve(after), cases: {} };
    const files = names.map((name) => {
        const left = render(before, name);
        const right = render(after, name);
        const flip = parseInt(sha(`${seed}:\0${name}`)[0], 16) % 2 !== 0;
        key.cases[name] = { A: flip ? "after" : "before", B: flip ? "before" : "after",
            sha256: { before: sha(left), after: sha(right) } };
        return [name, flip ? right : left, flip ? left : right];
    });
    mkdirSync(output);
    const packet = join(output, "packet");
    mkdirSync(packet);
    for (const [name, a, b] of files) {
        const directory = join(packet, name);
        mkdirSync(directory);
        writeFileSync(join(directory, "A.md"), a, { flag: "wx" });
        writeFileSync(join(directory, "B.md"), b, { flag: "wx" });
    }
    writeFileSync(join(output, "unblind.json"), `${JSON.stringify(key, null, 2)}\n`, { flag: "wx" });
}

try {
    const [mode, first, second, ...rest] = process.argv.slice(2);
    if (mode === "snapshot" && first && second) snapshot(first, second, cases(rest));
    else if (mode === "blind" && first && second && rest[0]) blind(first, second, rest[0], cases(rest.slice(1)));
    else throw new Error(usage);
} catch (error) {
    console.error(error.message);
    process.exitCode = 1;
}
