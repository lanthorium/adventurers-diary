import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, lstatSync, writeFileSync } from "node:fs";
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const driver = join(here, "scenario-driver.lua");
const local = join(here, "Local");
const runner = "node Dev/Replay/scenario.mjs";
const help = [
    runner + " generate --level 18 --zone Westfall --activities questing,dungeon",
    runner + " replay trace.sdr [--addon checkout] [--out dir]",
    runner + " compare trace.sdr --before checkout --after checkout [--out dir]",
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
const booleanFlags = new Set(["allow-unreleased", "wipe", "level-up", "hand-in", "input-only", "full-run", "crafting-pair"]);

function options(mode, args) {
    const allowed = new Map([["lua", "lua"], ["out", "out"]]);
    if (mode === "generate") for (const [option, key] of generateFlags) allowed.set(option, key);
    if (mode === "replay") allowed.set("addon", "addon");
    if (mode === "compare") {
        allowed.set("before", "before");
        allowed.set("after", "after");
    }
    const result = {};
    let trace;
    for (let i = 0; i < args.length; i++) {
        const word = args[i];
        if (!word.startsWith("--")) {
            if (mode === "generate" || trace) throw new Error("Unexpected argument " + word);
            trace = resolve(word);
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
    if (mode !== "generate" && !trace) throw new Error("Supply a saved trace.sdr");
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

function replay(lua, checkout, trace, out, traceSha256, settings, adapter) {
    readFileSync(join(resolve(checkout), "AdventurersDiary.toc"));
    const addon = revision(checkout, addonInputs, out);
    runLua(lua, ["replay", out, trace, addon.checkout]);
    const after = revision(checkout, addonInputs, out);
    const stable = JSON.stringify(addon) === JSON.stringify(after);
    write(out, "revision.json", { addon, adapter, traceSha256,
        seed: settings?.seed ?? null, stable,
        ...(stable ? {} : { finishedWith: after }) });
    if (!stable) throw new Error("Addon checkout changed during replay; repeat the run against a stable checkout: " + out);
    for (const file of ["diary.txt", "details.txt", "evidence.json", "revision.json"]) console.log(join(out, file));
}

function main() {
    const [mode, ...rest] = process.argv.slice(2);
    if (!mode || mode === "--help" || rest.includes("--help")) {
        console.log(help);
        return;
    }
    if (!["generate", "replay", "compare"].includes(mode)) throw new Error("Choose generate, replay or compare");
    const { result, trace } = options(mode, rest);
    const { lua = process.env.LUAJIT, out: directory, addon = root, before, after,
        "input-only": inputOnly, "hand-in": _handIn, ...raw } = result;
    const adapter = revision(root, toolInputs, directory);
    const out = output(directory, mode);
    console.log("Output " + out);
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
