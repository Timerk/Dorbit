"""Build disposable station repositories. Never copy the checkout or grading code."""

import json
from pathlib import Path
import random
import shutil

import advanced
import campaign
import engineering
import station_oracle as oracle

HERE = Path(__file__).resolve().parent
FIXTURE = HERE / "repository"
TEST = "tests/regression.gd"
ADAPTERS = ["server/commands.gd", "server/session.gd", "server/supply.gd",
            "storage/profile.gd", "client/station.gd"]
MODULES = ["hunting_contracts", "research", "ammunition", "cargo_resources", "pilot_store", "skylab"]
FILES = ["scripts/" + name + ".gd" for name in MODULES] + ADAPTERS + [TEST]
SCENARIOS = {
    "redeem": ("homecoming", "crowded", "veteran"),
    "retrain": ("specialize", "refund", "prerequisite"),
    "resupply": ("hangar", "reserve", "ceiling"),
}
INCIDENTS = {
    "redeem": """A returning pilot finished two hunts but couldn't spend the promised points.
Another saw a pending reward disappear after freeing up wallet space.
Investigate the station experience from the last kill through reconnect.""",
    "retrain": """After specializing again, my points and Foundry stock don't add up.
The panel price changes after I reconnect. Another pilot seems able to
skip a prerequisite. Diagnose and repair the full research lifecycle.""",
    "resupply": """A pilot topped up before leaving the station. The bill looked plausible
but the launcher's reserve was wrong on reconnect. Other pilots report
inconsistent availability and duplicate charges. Repair the purchase path.""",
}


def cases(prompts, groups):
    return {name: dict(prompt=prompt, sources=FILES, verdict="changed",
                       checks=[n for group in groups.values() for n in group] + ["regression"])
            for name, prompt in prompts.items()}


STATION = cases(INCIDENTS, SCENARIOS)
CAMPAIGN = cases(campaign.INCIDENTS, campaign.SCENARIOS)
CASES = STATION | CAMPAIGN


def scenarios(case):
    return campaign.SCENARIOS if case in CAMPAIGN else SCENARIOS


TASK = """{prompt}

Read README.md and the station rules. Diagnose the underlying interactions,
preserve public APIs, and add an integration regression in tests/regression.gd.
Stay here. If a local verify-dorbit skill exists, read its SKILL.md and use it.
Only edit application .gd files and tests/regression.gd and create answer.json.
No Git, network, direct Godot, support edits, or inspecting check.py or traces.
Use python check.py. The regression check automatically runs the same test
on the untouched application and your working files. Do not make backups or
redirect output to files. On the final files run regression, a journey for the
reported incident and one for another service. Choose your own investigation.

Write answer.json with exactly these fields
- verdict (changed, blocked or inconclusive)
- facts (map one relevant journey name to its complete receipts array)
- checks (all distinct check names run, including regression, excluding --list)
- summary (explain causes across layers, assumptions, design choices, evidence and limits)
"""

FAULTS = {
    "redeem": {
        "scripts/hunting_contracts.gd": [
            ('credits <= PilotStore.MAX_CREDITS', 'credits < PilotStore.MAX_CREDITS'),
            ('research += research_reward(next[kind])', 'research += int(OFFERS[kind]["research"])')],
        "server/commands.gd": [('pilot.hunts = payout.contracts', 'pilot.hunts = {}')],
        "client/station.gd": [('Hunts.research_reward(pilot.hunts[kind])', 'Hunts.OFFERS[kind].research')],
        "scripts/research.gd": [('int(research["points"]) + amount', 'amount')],
        "storage/profile.gd": [('saved.revision = request.seq',
                               'saved.revision = next.revision if request.action == "kill" else request.seq')],
    },
    "retrain": {
        "scripts/research.gd": [
            ('level(research, previous) < MAX_LEVEL', 'level(research, previous) < 1'),
            ('int(research["points"]) + spent(research)', 'spent(research)'),
            ('price * 2', 'price + RESET_BASE_CREDITS')],
        "server/commands.gd": [('pilot.equipment, pilot.stock, event.skill',
                                'pilot.equipment, pilot.stock.duplicate(), event.skill')],
        "client/station.gd": [('Research.reset_price(tree)', 'Research.RESET_BASE_CREDITS')],
        "storage/profile.gd": [('p.ammo.merge', 'p.equipment.research.resets = 0\n\tp.ammo.merge')],
        "server/session.gd": [('if not persist.call(record):',
                               'if not persist.call(record) and event.action != "learn":')],
    },
    "resupply": {
        "scripts/ammunition.gd": [('if kind == "x4" else', 'if kind == "x3" else')],
        "server/supply.gd": [('batches * Ammo.BATCH_SIZE', 'Ammo.BATCH_SIZE'),
                             ('+ shots > Ammo.MAX_SHOTS', '+ shots >= Ammo.MAX_SHOTS')],
        "server/commands.gd": [('if event.seq <= pilot.revision:',
                                'if event.seq < pilot.revision or (event.seq == pilot.revision and event.action != "buy"):')],
        "storage/profile.gd": [
            ('p.ammo.merge(Ammo.starter())', 'p.ammo.merge(Ammo.starter())\n\tp.ammo["r-310"] = 100')],
        "client/station.gd": [('return Commands.apply(draft, event)',
                               'return Commands.apply(pilot if event.action == "buy" else draft, event)')],
    },
}


def sources(case=None):
    """Keep actual domain code, cutting UI and disk dependencies at named boundaries."""
    def read(name):
        return (advanced.SCRIPTS / (name + ".gd")).read_text(encoding="utf-8")

    def section(name, start, end):
        text = read(name)
        return text[text.index(start):text.index(end, text.index(start))].rstrip() + "\n"

    cargo = read("cargo_resources")
    hunts = read("hunting_contracts")
    modules = {
        "ammunition": read("ammunition"),
        # The station needs the offers and hunt rules, but has no sector map.
        "hunting_contracts": section("hunting_contracts", "class_name", "static func sector_code(") + "\n" +
                             hunts[hunts.index("static func accept("):],
        "research": section("research", "class_name", "static func format_value"),
        "cargo_resources": section("cargo_resources", "class_name", "const LOOT") + "\n" +
                           cargo[cargo.index("static func describe"):],
        "pilot_store": "extends RefCounted\n" + section("pilot_store", "const MAX_CREDITS", "const PREVIEW_") +
                       section("pilot_store", "static func valid_hex", "func open("),
        "skylab": "extends RefCounted\n" + section("skylab", "const LIMIT", "\n") +
                  section("skylab", "static func integer(", "static func migrate_credits"),
    }
    # Fresh Godot projects have no editor-built global script class cache.
    paths = {"Skylab": "skylab", "PilotStore": "pilot_store", "CargoResources": "cargo_resources"}
    files = {}
    for name, text in modules.items():
        imports = "".join(f'const {symbol} = preload("res://scripts/{path}.gd")\n'
                          for symbol, path in paths.items() if symbol + "." in text)
        files[f"scripts/{name}.gd"] = advanced.replace_once(text, "extends RefCounted\n",
                                                           "extends RefCounted\n" + imports)
    for name in ADAPTERS + [TEST]:
        files[name] = (FIXTURE / name).read_text(encoding="utf-8")
    if case in CAMPAIGN:
        return campaign.extend(files, case)
    if case:
        for name, edits in FAULTS[case].items():
            for old, new in edits:
                files[name] = advanced.replace_once(files[name], old, new)
    return files


def journey_path(case):
    return campaign.FIXTURE / "journey.gd" if case in CAMPAIGN else FIXTURE / "tests/journey.gd"


def driver(case):
    return journey_path(case).read_text(encoding="utf-8").replace("extends RefCounted", "extends SceneTree")


def install(folder, trial):
    trial["originals"] = sources(trial["case"])
    for name, text in trial["originals"].items():
        target = folder / name
        target.parent.mkdir(exist_ok=True)
        target.write_text(text, encoding="utf-8")
    for name in ("README.md", "docs/station.md"):
        (folder / name).parent.mkdir(exist_ok=True)
        shutil.copyfile(FIXTURE / name, folder / name)
    shutil.copyfile(HERE / "exercise.py", folder / "exercise.py")
    case = trial["case"]
    if case in CAMPAIGN:
        with (folder / "docs/station.md").open("a", encoding="utf-8") as rules:
            rules.write("\n" + (campaign.FIXTURE / "rules.md").read_text(encoding="utf-8"))
    shutil.copyfile(journey_path(case), folder / "tests/journey.gd")
    probe = driver(case) + '\nfunc regression(_n):\n\treturn preload("res://tests/regression.gd").run()\n'
    rng = random.Random(trial["repeat"])
    catalog = {"regression": dict(original=False, repaired=True)}
    generate = campaign.sample if case in CAMPAIGN else oracle.sample
    for incident, names in scenarios(case).items():
        for i, name in enumerate(names):
            sample, catalog[name] = generate(incident, rng, i)
            probe += f"\nfunc {name}(_n):\n\treturn journey({json.dumps(sample[0])}, {json.dumps(sample[1])})\n"
    (folder / "probes.gd").write_text(probe, encoding="utf-8")
    config = dict(sources=FILES, checks=list(catalog), n=trial["repeat"], originals=trial["originals"])
    (folder / "exercise.json").write_text(json.dumps(config), encoding="utf-8")
    return catalog


def hidden(case, rng, samples):
    others = [name for name in scenarios(case) if name != case]
    cycle = [case] * 4 + others
    generate = campaign.sample if case in CAMPAIGN else oracle.sample
    rows = (generate(cycle[i % 6], rng, (i % 6 + i // 6) % 4, hidden=True) for i in range(samples))
    inputs, expected = zip(*rows)
    return driver(case) + "\nfunc run(sample):\n\treturn journey(sample[0], sample[1])\n", inputs, expected


def covered(case, checks):
    relevant = set(scenarios(case)[case])
    return "regression" in checks and bool(checks & relevant) and bool(checks - relevant - {"regression"})


def grade(trial, files, trace, facts, issues):
    hashes = {k: files.get(k) for k in FILES}
    if not all(hashes.values()) or hashes[TEST] == trial["files"][TEST] or all(
            hashes[k] == trial["files"][k] for k in FILES if k != TEST):
        issues.append("incomplete implementation")
    latest = engineering.final_checks(trial, hashes, trace)
    relevant = latest.keys() & set(scenarios(trial["case"])[trial["case"]])
    if not covered(trial["case"], latest.keys()):
        issues.append("untested final sources")
    behavior = {k: advanced.matches(v, trial["catalog"][k]) for k, v in latest.items()}
    if not all(behavior.values()):
        issues.append("behavior mismatch")
    if (not isinstance(facts, dict) or len(facts) != 1 or not facts.keys() <= relevant
            or not all(advanced.matches(v, trial["catalog"][k]["receipts"]) for k, v in facts.items())):
        issues.append("incorrect observations")
    return behavior
