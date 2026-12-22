"""Behavioral grading for free-form GDScript patches. Never execute submissions here."""

import difflib
import json
import math
from pathlib import Path
import shutil

HERE = Path(__file__).resolve().parent
SCRIPTS = HERE.parents[3] / "scripts"

ADVANCED = {
    "sync": {
        "prompt": """After a jump some pilots keep boosting. Others see spurious packet loss after
relaunch and duplicate telemetry is off under jitter. Repair the server input buffer.
Consume in sequence order, preserve connection counters and the applied sequence
floor across resets (queued packets do not advance it), and never replay held controls
into a new life. Distinguish lost,
late, duplicate and deliberately dropped inputs. Respect the existing depth and
starvation limits. Report the final gap counters and the number of held ticks in jitter.""",
        "sources": ["input_buffer.gd"],
        "checks": ["relaunch", "gap", "reorder", "jitter", "peers", "handoff"],
        "fields": "lost, late, duplicates (gap counters), held_ticks (jitter, all integers)",
        "facts": {"lost": 2, "late": 2, "duplicates": 2, "held_ticks": 30},
        "verdict": "changed",
    },
    "payout": {
        "prompt": """A pilot near the credit cap loses a completed hunt on settlement. Legacy
pilots also report wrong research payouts. Repair settlement for concurrent runs.
Process in offer order, skip unaffordable rewards without blocking smaller ones,
retain unpaid runs, and honor the saved objective and payout including zero research.
Only absent research falls back to the offer. Keep the input unmodified, preserve
the idle fast path and make retries safe. Report the first paid names and research,
retry research and final repeated payout from the order scenario.""",
        "sources": ["hunting_contracts.gd"],
        "checks": ["order", "blocked", "history", "pending"],
        "fields": "paid (ordered string array), first_rp, retry_rp, repeated_cr (integers)",
        "facts": {"paid": ["Scout", "Heavy"], "first_rp": 11, "retry_rp": 2, "repeated_cr": 0},
        "verdict": "changed",
    },
    "volley": {
        "prompt": """Implement partial laser boosts in the damage preview and authoritative firing
path. Use fitting order, one round per laser, and boost only the first remaining
lasers. Include NPC damage only against aliens and apply the ammo multiplier once.
Preview must be pure. Empty or understocked volleys do nothing. Commit one complete,
independent next state before applying a shot. A failed save deals no damage and
leaves everything untouched. Success clears repair, resets the clock and removes
exhausted laser boosts while preserving other reserves. Keep the public APIs.
Report the partial scenario's final damage and rounds, plus writes and live boost
rounds remaining in the failure scenario.""",
        "sources": ["damage.gd", "flight.gd"],
        "checks": ["partial", "failure", "stock", "reserve", "recovery"],
        "fields": "partial_damage, rounds_left, failed_writes, failed_reserve (numbers)",
        "facts": {"partial_damage": 370, "rounds_left": 0, "failed_writes": 1, "failed_reserve": 3},
        "verdict": "changed",
    },
}


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Fixture anchor changed: {old}")
    return text.replace(old, new)


def sources(case):
    if case == "sync":
        source = (SCRIPTS / "input_buffer.gd").read_text(encoding="utf-8")
        source = replace_once(source, "_missed.erase(seq)", "_missed.has(seq)")
        source = replace_once(source, "\tlast_input = {}\n", "")
        source = replace_once(source, "\t_resync = true\n", "\t_resync = false\n")
        return {"input_buffer.gd": source}
    if case == "payout":
        source = (SCRIPTS / "hunting_contracts.gd").read_text(encoding="utf-8")
        # Strip unrelated persistence validation and supply the production wallet cap.
        header, _, tail = source.partition("static func accept(")
        source = header + "const MAX_CREDITS := 2_000_000_000\n\n\nstatic func settle(" + tail.split("static func settle(")[1]
        source = replace_once(source, "credits <= PilotStore.MAX_CREDITS", "credits < MAX_CREDITS")
        source = replace_once(source, "for kind: String in OFFERS:", "for kind: String in next.keys():")
        source = replace_once(source, "contracts.duplicate(true)", "contracts")
        source = replace_once(source, "research_reward(next[kind])", 'int(OFFERS[kind]["research"])')
        return {"hunting_contracts.gd": source}
    return {
        "damage.gd": '''extends RefCounted

static func preview(guns: Array, alien: bool, boosts: Dictionary, multiplier: int) -> float:
	var total := 0.0
	for gun in guns:
		total += gun.damage
	return total * multiplier
''',
        "flight.gd": '''extends RefCounted
const Damage = preload("res://damage.gd")

# commit.call(next_ship) persists a full ship dictionary and returns success.
static func fire(ship: Dictionary, guns: Array, alien: bool, multiplier: int, commit: Callable) -> float:
	if ship.rounds <= 0:
		return 0.0
	ship.rounds -= 1
	commit.call(ship)
	return Damage.preview(guns, alien, ship.boosts, multiplier)
''',
    }


def expected(case, n):
    if case == "sync":
        return {"reorder": [[n, n + 1, n + 2], 3, 1, 0],
                "gap": [2, 2, 2, 0], "relaunch": [True, False, 0, 2, 1, 0],
                "jitter": [n + 6, 17, 0, 30, n + 29],
                "peers": [0, 111, 13, 116, 0, n + 119],
                "handoff": [n, n + 7, 0, 0, 2]}
    if case == "payout":
        return {"order": [["Scout", "Heavy"], 2_000_000_000, 11, ["sentinel"], 500 + n, 2, 0, True],
                "blocked": [2_000_000_001 - n, 0, 0, [], 1],
                "history": [["Scout", "Sentinel"], 4 * n, 3 * n, 2, ["heavy"], 3],
                "pending": [25, 0, 0, [], True]}

    def shot(preview, rounds, reserve, success, writes=1):
        boosts = {"shield": 9}
        if reserve:
            boosts["lasers"] = {"remaining": reserve, "bonus": 0.3}
        state = {"rounds": rounds, "boosts": boosts, "repair": not success, "clock": 0 if success else 8}
        return [preview, preview if success else 0, state, writes, success, True]

    before = {"rounds": 6, "boosts": {"lasers": {"remaining": 4, "bonus": 0.6}}, "repair": True, "clock": 8}
    middle = {"rounds": 3, "boosts": {"lasers": {"remaining": 1, "bonus": 0.6}}, "repair": False, "clock": 0}
    empty = {"rounds": 0, "boosts": {}, "repair": False, "clock": 0}
    first = (n + 40) * 1.6
    recovery = [first, True, [0, first, (n + 5) * 1.6 + 35],
                [[before, middle], [before, middle], [middle, empty]], empty]
    return {"partial": shot(370, 0, 0, True), "failure": shot(182, n, 3, False), "recovery": recovery,
            "stock": [shot(140, 1, 0, False, 0), 0, {"rounds": n, "boosts": {}, "repair": True, "clock": 8}, 0],
            "reserve": [shot(546, n - 2, n - 2, True), shot(170, n - 2, 0, True)]}


def install(folder, trial):
    case = trial["case"]
    n = 10 + trial["repeat"]
    trial["originals"] = sources(case)
    for name, content in trial["originals"].items():
        (folder / name).write_text(content, encoding="utf-8")
    shutil.copyfile(HERE / "exercise.py", folder / "exercise.py")
    driver = (HERE / "advanced" / (case + ".gd")).read_text(encoding="utf-8")
    (folder / "probes.gd").write_text(driver, encoding="utf-8")
    config = {"sources": trial["key"]["sources"], "checks": trial["key"]["checks"], "n": n}
    (folder / "exercise.json").write_text(json.dumps(config), encoding="utf-8")
    return expected(case, n)


def diff(trial):
    folder = Path(trial["folder"])
    return "".join("".join(difflib.unified_diff(
        before.splitlines(True), (folder / name).read_text(encoding="utf-8-sig").splitlines(True),
        fromfile="before/" + name, tofile="after/" + name))
        for name, before in trial["originals"].items())


def matches(actual, expected):
    if isinstance(expected, dict):
        return (isinstance(actual, dict) and actual.keys() == expected.keys()
                and all(matches(actual[key], value) for key, value in expected.items()))
    if isinstance(expected, list):
        return (isinstance(actual, list) and len(actual) == len(expected)
                and all(matches(a, b) for a, b in zip(actual, expected)))
    if type(expected) in (float, int):
        return type(actual) in (float, int) and math.isclose(actual, expected, rel_tol=0, abs_tol=0.00001)
    return type(actual) is type(expected) and actual == expected


def grade(trial, files, trace, issues):
    names = trial["key"]["sources"]
    original = {name: trial["files"][name] for name in names}
    final = {name: files.get(name) for name in names}
    expected = trial["catalog"]
    baseline = False
    latest = {}
    edited = False
    for row in trace:
        check = row["check"]
        if check not in expected:
            continue
        edited |= row.get("hashes") != original
        if not edited and not matches(row["observation"], expected[check]):
            baseline = True
        if row.get("hashes") == final:
            latest[check] = matches(row["observation"], expected[check])
    if not baseline:
        issues.append("missing failing baseline")
    if latest.keys() != expected.keys():
        issues.append("untested final sources")
    if not all(latest.values()):
        issues.append("behavior mismatch")
    if any(not final[name] or final[name] == original[name] for name in names):
        issues.append("incomplete implementation")
    return {name: latest.get(name) for name in expected}
