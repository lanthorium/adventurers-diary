import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, lstatSync, writeFileSync } from "node:fs";
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const driver = join(here, "scenario-driver.lua");
const local = join(here, "Local");
const reviewCases = join(here, "ReviewCases");
const runner = "node Dev/Replay/scenario.mjs";
const help = [
    runner + " generate --level 18 --zone Westfall --activities questing,dungeon",
    runner + " replay trace.sdr [--addon checkout] [--out dir]",
    runner + " compare trace.sdr --before checkout --after checkout [--out dir]",
    runner + " review [case-name] [--main] [--before checkout] [--out dir]",
    "",
    "Generate options:",
    "  --seed N --duration MINUTES --character NAME --class CLASS --faction SIDE",
    "  --group SIZE --prior-outings 0|1 --locale enUS|enGB --utc-offset MINUTES",
    "  --quest NAME_OR_ID --quest-outcome hand-in|complete|unfinished|abandon|unreadable",
    "  --hand-in --dungeon NAME --full-run --raid NAME --allow-unreleased --wipe --level-up",
    "  --crafting-pair adds a second Blacksmithing recipe at the same stop.",
    "  --gathering-stops N (1–8)",
    "  --input-only --out DIR --build 71139",
    "  --lua PATH overrides LuaJIT (also available via LUAJIT).",
    "",
    "Activities: travel, zone-changes, questing, world-pvp, gathering, crafting,",
    "loot, leveling, dungeon, raid, battleground.",
].join("\n");

const generateFlags = new Map([
    ["level", "level"], ["zone", "zone"], ["activities", "activities"], ["seed", "seed"], ["duration", "duration"],
    ["character", "character"], ["class", "class"], ["faction", "faction"], ["group", "group"], ["build", "build"],
    ["prior-outings", "priorOutings"], ["locale", "locale"], ["utc-offset", "utcOffset"], ["quest", "quest"],
    ["quest-outcome", "questOutcome"], ["dungeon", "dungeon"], ["raid", "raid"], ["wipe", "wipe"],
    ["level-up", "levelUp"], ["allow-unreleased", "allowUnreleased"], ["full-run", "fullRun"],
    ["hand-in", "hand-in"], ["input-only", "input-only"], ["crafting-pair", "craftingPair"],
    ["gathering-stops", "gatheringStops"],
]);
const booleanFlags = new Set(["allow-unreleased", "wipe", "level-up", "hand-in", "input-only", "full-run", "crafting-pair", "main"]);

function options(mode, args) {
    const allowed = new Map([["lua", "lua"], ["out", "out"]]);
    if (mode === "generate") for (const [option, key] of generateFlags) allowed.set(option, key);
    if (mode === "replay") allowed.set("addon", "addon");
    if (mode === "compare") {
        allowed.set("before", "before");
        allowed.set("after", "after");
    }
    if (mode === "review") {
        allowed.set("before", "before");
        allowed.set("main", "main");
    }
    const result = {};
    let trace;
    for (let i = 0; i < args.length; i++) {
        const word = args[i];
        if (!word.startsWith("--")) {
            if (mode === "generate" || trace) throw new Error("Unexpected argument " + word);
            trace = mode === "review" ? word : resolve(word);
            continue;
        }
        const option = word.slice(2);
        if (!allowed.has(option)) throw new Error("Unexpected option " + word);
        const key = allowed.get(option);
        if (key in result) throw new Error("Option repeated " + word);
        const value = booleanFlags.has(option) ? "true" : args[++i];
        if (!value || value.startsWith("--")) throw new Error("Missing value for " + word);
        result[key] = value;
    }
    if (["replay", "compare"].includes(mode) && !trace) throw new Error("Supply a saved trace.sdr");
    if (mode === "compare" && !(result.before && result.after)) {
        throw new Error("Compare needs --before and --after checkout paths");
    }
    if (result["hand-in"] && result.questOutcome && result.questOutcome !== "hand-in") {
        throw new Error("--hand-in conflicts with --quest-outcome " + result.questOutcome);
    }
    if (result["hand-in"]) result.questOutcome = "hand-in";
    return { result, trace };
}

function run(program, args, settings = {}) {
    const result = spawnSync(program, args, { windowsHide: true, maxBuffer: 64 * 1024 * 1024, ...settings });
    if (result.error) {
        const message = result.error.code === "ENOENT"
            ? "Cannot find " + program + " on PATH."
            : result.error.message;
        throw new Error(message, { cause: result.error });
    }
    if (result.status !== 0) throw new Error(result.stderr?.toString().trim() || program + " failed");
    return result.stdout;
}

function runLua(override, args) {
    const invoke = program => {
        const flags = /(?:^|[\\/])texluajit(?:\.exe)?$/i.test(program) ? ["--luaonly"] : [];
        return run(program, [...flags, driver, ...args], { cwd: root });
    };
    if (override) return invoke(override);
    try {
        return invoke("luajit");
    } catch (error) {
        if (error.cause?.code !== "ENOENT") throw error;
        try {
            return invoke("texluajit");
        } catch (fallbackError) {
            if (fallbackError.cause?.code !== "ENOENT") throw fallbackError;
            throw new Error("Put LuaJIT or TeX Live's texluajit on PATH, or pass --lua with its executable path.");
        }
    }
}

function output(directory, mode) {
    if (!directory) {
        mkdirSync(local, { recursive: true });
        return mkdtempSync(join(local, "scenario-" + mode + "-"));
    }
    const out = resolve(directory);
    mkdirSync(out, { recursive: true });
    if (readdirSync(out).length) throw new Error("Output directory must be empty: " + out);
    return out;
}

const sha256 = content => createHash("sha256").update(content).digest("hex");
const write = (out, file, value) => writeFileSync(join(out, file), JSON.stringify(value, null, 2) + "\n");

const addonInputs = ["AdventurersDiary.toc", "Core", "Capture", "Features", "Locales", "UI", "Vendor", "Libs"];
const toolInputs = ["Dev/Replay", "Dev/QuestPassages", "tests/wowmock.lua", "tests/fixtures.lua"];

function revision(checkout, paths, outputDir) {
    const cwd = resolve(checkout);
    const git = (...args) => run("git", ["-C", cwd, ...args]);
    const commit = git("rev-parse", "HEAD").toString().trim();
    const gitRoot = git("rev-parse", "--show-toplevel").toString().trim();
    const outputPath = outputDir && relative(gitRoot, resolve(outputDir));
    const exclusions = outputPath && outputPath !== ".." && !outputPath.startsWith(".." + sep) && !isAbsolute(outputPath)
        ? [":(top,exclude,literal)" + outputPath.split(sep).join("/")] : [];
    const scope = ["--", ...paths, ...exclusions];
    const status = git("status", "--porcelain=v1", "--untracked-files=all", "-z", ...scope);
    const patch = git("diff", "HEAD", "--binary", "--no-ext-diff", ...scope);
    const untracked = git("ls-files", "--others", "--exclude-standard", "-z", ...scope).toString().split("\0").filter(Boolean);
    const files = untracked.filter(path => /\.(lua|mjs|xml|jsonl|toc)$/.test(path)).map(path => {
        const source = join(gitRoot, path);
        return { path, sha256: lstatSync(source).isFile() ? sha256(readFileSync(source)) : null };
    });
    return { checkout: cwd, commit, dirty: status.length > 0, status: status.toString().split("\0").filter(Boolean),
        trackedDiffSha256: sha256(patch), untracked: files };
}

function bundle(out, path, sourceSettings) {
    const content = readFileSync(path);
    if (resolve(path) !== join(out, "trace.sdr")) writeFileSync(join(out, "trace.sdr"), content);
    if (sourceSettings !== undefined) write(out, "settings.json", sourceSettings);
    return sha256(content);
}

function settingsFor(trace) {
    try {
        const data = JSON.parse(readFileSync(join(dirname(trace), "settings.json"), "utf8"));
        return data.traceSha256 === sha256(readFileSync(trace)) ? data : undefined;
    } catch (error) {
        if (error.code === "ENOENT" || error instanceof SyntaxError) return undefined;
        throw error;
    }
}

function replay(lua, checkout, trace, out, traceSha256, settings, adapter, bundleOut = out) {
    readFileSync(join(resolve(checkout), "AdventurersDiary.toc"));
    const addon = revision(checkout, addonInputs, bundleOut);
    runLua(lua, ["replay", out, trace, addon.checkout]);
    const after = revision(checkout, addonInputs, bundleOut);
    const stable = JSON.stringify(addon) === JSON.stringify(after);
    write(out, "revision.json", { addon, adapter, traceSha256,
        seed: settings?.seed ?? null, stable,
        ...(stable ? {} : { finishedWith: after }) });
    if (!stable) throw new Error("Addon checkout changed during replay; repeat the run against a stable checkout: " + out);
    for (const file of ["diary.txt", "details.txt", "evidence.json", "revision.json"]) console.log(join(out, file));
    return addon;
}

const reviewRoles = ["original", "comparable", "contrast"];
const copyFilename = /^(?:outing-\d+-)?(?:diary|details)\.txt$/;
const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const sameRevision = (a, b) => JSON.stringify(a) === JSON.stringify(b);

function checkReading(out, name, role, rule, failures) {
    const { outings } = readJson(join(out, "evidence.json"));
    const minimum = rule.minimumOutings ?? 1;
    if (!Number.isInteger(minimum) || minimum < 1) throw new Error("Invalid minimumOutings for " + name + "/" + role);
    if (outings.length < minimum) {
        failures.push(`${name}/${role}: expected at least ${minimum} dated selections, found ${outings.length}`);
    }
    for (const [field, shouldContain] of [["required", true], ["forbidden", false]]) {
        for (const [file, fragments] of Object.entries(rule[field] ?? {})) {
            if (!copyFilename.test(file) || !Array.isArray(fragments)
                || fragments.some(fragment => typeof fragment !== "string" || !fragment.trim())) {
                throw new Error(`Invalid ${field} Copy checks for ${name}/${role}`);
            }
            let reading;
            try {
                reading = readFileSync(join(out, file), "utf8");
            } catch (error) {
                if (error.code !== "ENOENT") throw error;
                failures.push(`${name}/${role}/${file}: Copy file missing`);
                continue;
            }
            for (const fragment of fragments) {
                if (reading.includes(fragment) !== shouldContain) {
                    failures.push(`${name}/${role}/${file}: ${shouldContain ? "missing" : "unexpected"} ${JSON.stringify(fragment)}`);
                }
            }
        }
    }
    return outings.length;
}

function review(lua, name, out, before, requireMain) {
    const adapter = revision(root, toolInputs, out);
    const addon = revision(root, addonInputs, out);
    const baseline = before && revision(before, addonInputs, out);
    const replayAt = (expected, input, target, traceSha256) => {
        mkdirSync(target);
        const actual = replay(lua, expected.checkout, input, target, traceSha256, undefined, adapter, out);
        if (!sameRevision(expected, actual)) throw new Error("Addon revision or inputs changed between review outings: " + target);
    };
    const mainCommit = () => run("git", ["-C", root, "rev-parse", "--verify", "refs/heads/main"]).toString().trim();
    if (requireMain && (addon.commit !== mainCommit() || addon.dirty || adapter.dirty)) {
        throw new Error("--main needs the current local main commit with clean addon and replay inputs.");
    }
    const tracked = requireMain && new Set(run("git", ["-C", root, "ls-tree", "-r", "--name-only", addon.commit,
        "--", "Dev/Replay/ReviewCases"]).toString().trim().split(/\r?\n/));
    const names = name ? [name] : readdirSync(reviewCases, { withFileTypes: true })
        .filter(entry => entry.isDirectory()).map(entry => entry.name).sort();
    if (!names.length) throw new Error("No replay review cases found.");
    const cases = [], failures = [];
    const report = ["# Diary replay for player review", "", `Revision \`${addon.commit}\`${requireMain ? " on local main" : ""}.`,
        ...(baseline ? [`Baseline \`${baseline.commit}\`${baseline.dirty ? " (modified inputs)" : ""}.`] : []),
        "", "Read the full main diary in sequence before opening Details and checking the evidence.",
        "Automated Copy checks cover selected fragments. Use the complete readings for the editorial verdict.", ""];
    for (const caseName of names) {
        if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(caseName)) throw new Error("Invalid review case name: " + caseName);
        const casePath = join(reviewCases, caseName);
        if (tracked && ["case.json", ...reviewRoles.map(role => role + ".sdr")]
            .some(file => !tracked.has(`Dev/Replay/ReviewCases/${caseName}/${file}`))) {
            throw new Error("Commit the fictional review case and all three traces before running --main: " + caseName);
        }
        const spec = readJson(join(casePath, "case.json"));
        if (typeof spec.rule !== "string" || !spec.rule.trim()) throw new Error("Missing shared rule for " + caseName);
        const readings = [];
        report.push(`## ${caseName}`, "", spec.rule, "");
        for (const role of reviewRoles) {
            const rule = spec[role];
            if (typeof rule?.expect !== "string" || !rule.expect.trim()) {
                throw new Error(`Missing reading expectation for ${caseName}/${role}`);
            }
            const bundlePath = join(out, caseName, role);
            mkdirSync(bundlePath, { recursive: true });
            const trace = join(casePath, role + ".sdr");
            const traceSha256 = bundle(bundlePath, trace);
            if (readings.some(reading => reading.traceSha256 === traceSha256)) {
                throw new Error("The review roles need distinct trace inputs: " + caseName);
            }
            const input = join(bundlePath, "trace.sdr");
            const afterPath = join(bundlePath, "after");
            replayAt(addon, input, afterPath, traceSha256);
            const links = [`[Main diary](${caseName}/${role}/after/diary.txt)`, `[Details](${caseName}/${role}/after/details.txt)`,
                `[Evidence](${caseName}/${role}/after/evidence.json)`, `[Trace](${caseName}/${role}/trace.sdr)`];
            if (baseline) {
                replayAt(baseline, input, join(bundlePath, "before"), traceSha256);
                links.push(`[Baseline diary](${caseName}/${role}/before/diary.txt)`,
                    `[Baseline Details](${caseName}/${role}/before/details.txt)`,
                    `[Baseline evidence](${caseName}/${role}/before/evidence.json)`);
            }
            const outings = checkReading(afterPath, caseName, role, rule, failures);
            readings.push({ role, traceSha256, outings });
            report.push(`- **${role}** (${outings} dated selections). ${rule.expect} ${links.join(" · ")}`);
        }
        cases.push({ name: caseName, rule: spec.rule, readings });
        report.push("");
    }
    if (!(sameRevision(addon, revision(root, addonInputs, out))
        && sameRevision(adapter, revision(root, toolInputs, out))
        && (!baseline || sameRevision(baseline, revision(before, addonInputs, out)))
        && (!requireMain || mainCommit() === addon.commit))) {
        throw new Error("Revision or replay inputs changed during review. Repeat the run against stable inputs.");
    }
    write(out, "review.json", { addon, adapter, baseline, main: Boolean(requireMain), cases, failures });
    if (failures.length) report.push("## Failed Copy checks", "", ...failures.map(failure => "- " + failure), "");
    writeFileSync(join(out, "review.md"), report.join("\n"));
    console.log(join(out, "review.md"));
    if (failures.length) throw new Error(failures.join("\n"));
}

function main() {
    const [mode, ...rest] = process.argv.slice(2);
    if (!mode || mode === "--help" || rest.includes("--help")) {
        console.log(help);
        return;
    }
    if (!["generate", "replay", "compare", "review"].includes(mode)) throw new Error("Choose generate, replay, compare or review");
    const { result, trace } = options(mode, rest);
    const { lua = process.env.LUAJIT, out: directory, addon = root, before, after,
        main: requireMain, "input-only": inputOnly, "hand-in": _handIn, ...raw } = result;
    const out = output(directory, mode);
    console.log("Output " + out);
    if (mode === "review") {
        review(lua, trace, out, before, requireMain);
        return;
    }
    const adapter = revision(root, toolInputs, out);
    if (mode === "generate") {
        runLua(lua, ["generate", out, ...Object.entries(raw).flat()]);
        const path = join(out, "trace.sdr");
        const traceSha256 = sha256(readFileSync(path));
        const settings = { ...JSON.parse(readFileSync(join(out, "settings.json"), "utf8")), traceSha256 };
        write(out, "settings.json", settings);
        console.log(JSON.stringify(settings, null, 2));
        console.log(path);
        console.log(join(out, "settings.json"));
        if (inputOnly) {
            write(out, "revision.json", { addon: revision(root, addonInputs, out), adapter,
                traceSha256, seed: settings.seed, replayed: false });
            console.log(join(out, "revision.json"));
        } else replay(lua, addon, path, out, traceSha256, settings, adapter);
        return;
    }
    const settings = settingsFor(trace);
    const traceSha256 = bundle(out, trace, settings);
    console.log(join(out, "trace.sdr"));
    if (settings) {
        console.log(JSON.stringify(settings, null, 2));
        console.log(join(out, "settings.json"));
    }
    // Both targets consume the same copied bytes, simulator and trace-owned calendar.
    const input = join(out, "trace.sdr");
    if (mode === "replay") replay(lua, addon, input, out, traceSha256, settings, adapter);
    else {
        for (const [label, checkout] of [["before", before], ["after", after]]) {
            const target = join(out, label);
            mkdirSync(target);
            replay(lua, checkout, input, target, traceSha256, settings, adapter);
        }
        const same = {};
        for (const file of ["diary.txt", "details.txt"]) {
            same[file] = readFileSync(join(out, "before", file)).equals(readFileSync(join(out, "after", file)));
        }
        write(out, "comparison.json", { traceSha256, input: basename(input), identicalCopy: same });
        console.log(join(out, "comparison.json"));
    }
}

try {
    main();
} catch (error) {
    console.error(error.message);
    process.exitCode = 1;
}
