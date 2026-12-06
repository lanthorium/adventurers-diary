import { createReadStream } from "node:fs";
import { createInterface } from "node:readline";

const CONTACT_GAP = 30_000;
const DEATH_WINDOW = 1_000;
const HOSTILE = 0x40;
const ADVANCED_FIELDS = 19; // Forever combat-log version 22.
const PLAYER_GUID = /^Player-\d+-[\da-f]+$/i;
const DAMAGE = new Set(["SWING_DAMAGE", "SWING_DAMAGE_LANDED", "RANGE_DAMAGE",
    "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "DAMAGE_SHIELD", "DAMAGE_SPLIT"]);
const LOG_LINE = /^(\d{1,2})\/(\d{1,2})\/(\d{4}) (\d{2}):(\d{2}):(\d{2})\.(\d{1,6})  ([A-Z_]+),/;

function fields(payload) {
    // Spell, zone and player names may be quoted. Preserve commas within a name.
    const field = /("(?:[^"\\]|\\.|"")*"|[^,"]*)(?:,|$)/gy;
    const values = [];
    while (field.lastIndex < payload.length) {
        const match = field.exec(payload);
        if (!match) return [];
        const value = match[1];
        values.push(value.startsWith('"') ? value.slice(1, -1).replace(/""|\\"/g, '"') : value);
    }
    return values;
}

function integer(value) {
    return /^-?\d+$/.test(value) && Number.isSafeInteger(Number(value)) ? Number(value) : undefined;
}

function actor(data, offset) {
    return { guid: data[offset], name: data[offset + 1], flags: Number(data[offset + 2]) };
}

function receipt(event) {
    return { at: event.at, line: event.line };
}

function healthAfter(data, info, target) {
    if (data[info] !== target.guid) return;
    const after = integer(data[info + 2]);
    const max = integer(data[info + 3]);
    if (after >= 0 && max > 0 && after <= max) return { after, max };
}

function readDamage(event, data, target, advanced) {
    const swing = event.kind.startsWith("SWING_");
    // Advanced logs have both swing rows. The landed row has the victim's HP.
    if (swing && event.kind !== (advanced ? "SWING_DAMAGE_LANDED" : "SWING_DAMAGE")) return;
    const info = swing ? 8 : 11;
    const suffix = info + (advanced ? ADVANCED_FIELDS : 0);
    const amount = integer(data[suffix]);
    const overkill = integer(data[suffix + 2]);
    if (!(amount > 0)) return;
    const hit = { ...receipt(event), event: event.kind };
    if (!swing && data[9]) hit.spell = data[9];
    if (advanced) {
        const health = healthAfter(data, info, target);
        if (health) {
            const before = health.after + amount - Math.max(overkill, 0);
            if (overkill >= -1 && before > health.after && before <= health.max) health.before = before;
            hit.health = health;
        }
    }
    const lethal = overkill >= 0 && (!hit.health || hit.health.after === 0);
    return { hit, lethal };
}

async function readEncounters(path, player) {
    const input = createReadStream(path, { encoding: "utf8" });
    const lines = createInterface({ input, crlfDelay: Infinity });
    const active = new Map();
    const encounters = [];
    let line = 0;
    let advanced;
    let zone;
    let fatal;
    let previousClock;

    const isPlayer = actor => PLAYER_GUID.test(actor.guid) && (actor.guid === player || actor.name === player);
    function encounter(opponent, event) {
        let current = active.get(opponent.guid);
        if (!current || event.clock - current.clock > CONTACT_GAP
            || (current.record.outcomes.length && event.clock - current.clock > DEATH_WINDOW)) {
            const record = {
                zone, opponent: { guid: opponent.guid, name: opponent.name },
                openingHit: null, hits: 0, outcomes: [],
            };
            current = { record, clock: event.clock };
            active.set(opponent.guid, current);
            encounters.push(record);
        }
        current.clock = event.clock;
        return current.record;
    }

    function reset() {
        active.clear();
        fatal = undefined;
    }

    for await (const raw of lines) {
        line++;
        const match = LOG_LINE.exec(raw.replace(/^\uFEFF/, ""));
        if (!match) continue;
        const [, month, day, year, hour, minute, second, fraction, kind] = match;
        if (kind !== "COMBAT_LOG_VERSION" && kind !== "ZONE_CHANGE" && kind !== "PARTY_KILL"
            && kind !== "UNIT_DIED" && !DAMAGE.has(kind)) continue;
        const clock = Date.UTC(+year, +month - 1, +day, +hour, +minute, +second) + Number("0." + fraction) * 1000;
        const event = { kind, clock, line, at: raw.slice(0, match[0].indexOf("  ")).trim() };
        const data = fields(raw.slice(match[0].length));
        if (previousClock !== undefined && clock < previousClock) reset();
        previousClock = clock;

        if (kind === "COMBAT_LOG_VERSION") {
            if (data[0] !== "22" || data[1] !== "ADVANCED_LOG_ENABLED" || !["0", "1"].includes(data[2])
                || data[5] !== "PROJECT_ID" || data[6] !== "18") {
                throw new Error("Expected a WoW Forever combat log (version 22, project 18) at line " + line);
            }
            reset();
            zone = undefined;
            advanced = data[2] === "1";
            continue;
        }
        if (advanced === undefined) continue;
        if (kind === "ZONE_CHANGE") {
            reset();
            zone = data[2] === "0" && data[1] !== "UNKNOWN AREA" ? data[1] : undefined;
            continue;
        }
        if (!zone) continue;

        const source = actor(data, 0);
        const target = actor(data, 4);
        const incoming = isPlayer(target);
        const outgoing = isPlayer(source);
        if (kind === "UNIT_DIED") {
            if (incoming) {
                const lastHit = fatal;
                reset();
                if (lastHit?.record && clock - lastHit.clock <= DEATH_WINDOW) {
                    const record = lastHit.record;
                    record.outcomes.push({ kind: "death", ...receipt(event), damageLine: lastHit.line });
                    // A reciprocal killing blow may be logged just after our death.
                    active.set(record.opponent.guid, { record, clock });
                }
            } else {
                active.delete(target.guid);
            }
            continue;
        }
        if (incoming === outgoing) continue;
        const opponent = incoming ? source : target;
        const hostilePlayer = PLAYER_GUID.test(opponent.guid) && (opponent.flags & HOSTILE) !== 0;
        if (kind === "PARTY_KILL") {
            if (outgoing && hostilePlayer) {
                const record = encounter(opponent, event);
                if (!record.outcomes.some(outcome => outcome.kind === "kill")) {
                    record.outcomes.push({ kind: "kill", ...receipt(event) });
                }
            }
            continue;
        }

        const damage = readDamage(event, data, target, advanced);
        if (!damage) continue;
        let record;
        if (hostilePlayer) {
            const current = active.get(opponent.guid);
            // PARTY_KILL may precede the damage row for the same killing blow.
            if (current?.record.outcomes.length && (incoming || !damage.lethal)) active.delete(opponent.guid);
            record = encounter(opponent, event);
            const { health, ...hit } = damage.hit;
            if (!record.openingHit) {
                record.openingHit = { ...hit, direction: incoming ? "incoming" : "outgoing" };
                if (incoming && health) record.openingHit.playerHealth = health;
            }
            record.hits++;
        }
        // A later incoming hit from any source supersedes the pending fatal hit.
        if (incoming) fatal = damage.lethal ? { record, clock, line } : undefined;
    }

    if (advanced === undefined) throw new Error("No WoW Forever combat-log header found");
    return encounters;
}

try {
    const [path, flag, player, ...rest] = process.argv.slice(2);
    if (!path || flag !== "--player" || !player || rest.length) {
        throw new Error("Usage: node Dev/Replay/world-pvp.mjs COMBAT_LOG --player FULL_LOG_NAME_OR_GUID");
    }
    const encounters = await readEncounters(path, player);
    console.log(JSON.stringify({ version: 1, source: "wow-combat-log", encounters }, null, 2));
} catch (error) {
    console.error(error.message);
    process.exitCode = 1;
}
