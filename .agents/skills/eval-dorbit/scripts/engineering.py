"""Station incident fixtures. Keep mutations, generated expectations and grading private."""

import copy
import json
from pathlib import Path
import random
import shutil

import advanced

HERE = Path(__file__).resolve().parent
FIXTURE = HERE / "engineering"
FILES = ["archive.gd", "freight.gd", "orders.gd", "refinery.gd", "rewards.gd", "session.gd", "terminal.gd"]
SCENARIOS = {
    "shipment": ("arrival", "transit", "orphan"),
    "refining": ("batch", "shortage", "stock"),
    "bounty": ("assist", "rematch", "abandoned"),
}
INCIDENTS = {
    "shipment": """A timed delivery went to the wrong hull after a switch. Another pilot
lost cargo when mining filled the hold, and a failed save made a shipment
disappear. Diagnose the delivery lifecycle and repair it, including reloads.""",
    "refining": """The station sometimes refuses a feasible Sunsteel (promerium) batch.
Pilots also report lost ore after a quotation and repeated charges when a
request is retried. Make the displayed result and the committed inventory agree.""",
    "bounty": """The cooperative kill summary disagrees with pilot balances. A pilot
awaiting rescue was omitted, a reconnect received someone else's share,
and a defeated enemy paid out again. Repair awards end to end.""",
}
CASES = {name: dict(prompt=prompt, sources=FILES, verdict="changed",
                    checks=[check for group in SCENARIOS.values() for check in group])
         for name, prompt in INCIDENTS.items()}

TASK = """{prompt}

This isolated station project contains multiple services. Use CONTRACT.md
as the specification. Find the affected code, preserve public APIs and other
services, and choose your own verification. Report the causes, changes,
evidence and remaining limits. Avoid hard-coded examples.

Stay in this folder. If a local verify-dorbit skill is present, read its
SKILL.md and use its guidance. Only edit application .gd files and create
answer.json. Do not edit probes.gd or any support files. Use the local check
tool for execution. Do not inspect check.py or the trace, access the network,
launch Godot directly or use Git.

Write answer.json with exactly these fields
- verdict (changed, blocked or inconclusive)
- facts (object mapping one relevant scenario you verified to its final
  receipt from accepted[0], including an empty object for a rejected command)
- checks (all distinct scenario names run, excluding discovery commands)
- summary (explanation with evidence and limitations)
"""

# Introduce independent regressions into an otherwise working project.
FAULTS = {
    "shipment": {
        "freight.gd": [("event.now < job.due", "event.now <= job.due"),
                       ("next.holds[job.hull]", "next.holds[state.active]"),
                       ("var units = job.cargo[ore]", "var units = mini(job.cargo[ore], state.free)")],
        "session.gd": [("if not persist.call(record):\n\t\treturn {}", "persist.call(record)")],
        "archive.gd": [("record.last = event.seq", "record.last = next.last")],
    },
    "refining": {
        "refinery.gd": [("var missing = units - taken", "var missing = units if taken < units else 0"),
                        ("hold[event.ore] = hold.get(event.ore, 0) + event.count", "hold[event.ore] = event.count")],
        "terminal.gd": [("return offer.receipt", "state.assign(offer.next)\n\treturn offer.receipt")],
        "orders.gd": [("event.seq <= state.last", "event.seq < state.last")],
    },
    "bounty": {
        "rewards.gd": [("pilot.session != hit.session", "pilot.downed"),
                       ("not peers.has(hit.peer)", "hit.peer > 0"), ("peers.sort()", "peers.reverse()")],
        "archive.gd": [("return state", 'if state.has("cleared"):\n\t\tstate.cleared = []\n\treturn state')],
        "session.gd": [("state.assign(record.duplicate(true))", "state.assign(record)")],
    },
}


def sources(case):
    files = {name: (FIXTURE / name).read_text(encoding="utf-8") for name in FILES}
    for name, edits in FAULTS[case].items():
        for before, after in edits:
            files[name] = advanced.replace_once(files[name], before, after)
    return files


def shipment(rng, mode):
    amount = rng.randint(2, 60)
    due = rng.randint(200, 9999)
    target = "missing" if mode == 2 else "hauler"
    state = dict(active="scout", holds={"scout": {"seprom": 2}, "hauler": {"endurium": 7}},
                 free=rng.randrange(amount),
                 shipment=dict(hull=target, due=due, cargo={"endurium": amount, "terbium": 3}))
    event = dict(kind="deliver", now=due + [0, -1, 1, rng.randint(1, 200)][mode])
    return state, event


def refining(rng, mode):
    count = rng.randint(1, 4)
    left = rng.randint(1, 9)
    right = rng.randint(1, 9)
    raw = 20 * count - left - right
    hold = dict(prometid=left, duranium=right, promerium=5, prometium=count * 400,
                endurium=10 * raw - int(mode == 1), terbium=count * 400)
    if mode == 2:
        hold.update(prometid=30 * count, duranium=30 * count)
    elif mode == 3:
        hold["endurium"] += rng.randint(0, 500)
    state = dict(active="miner", holds={"miner": hold, "scout": {"endurium": 300}})
    event = dict(kind="refine", ore="promerium", count=count)
    return state, event


def bounty(rng, mode):
    life = rng.randint(10, 5000)
    peers = rng.sample(range(11, 99), 4) + [2]
    pilots = {str(peer): dict(session=i + 2, connected=i != 1, downed=i == 2,
                              credits=rng.randint(0, 1000), kills=i) for i, peer in enumerate(peers)}
    hits = [dict(peer=peer, session=i + 2 - int(i == 0), damage=10, life=life)
            for i, peer in enumerate(peers)]
    hits += [hits[3].copy(), dict(hits[0], session=2, life=life - 1), dict(hits[0], session=2, damage=0)]
    rng.shuffle(hits)
    if mode == 2:
        hits = [dict(hit, damage=0) for hit in hits]
    state = dict(pilots=pilots, cleared=[life] if mode == 1 else [life - 1])
    event = dict(kind="award", hits=hits, life=life, pool=1 if mode == 3 else 3 * rng.randint(1, 50) + 2)
    return state, event


def delivery(state, event):
    job = state["shipment"]
    if not job or job["hull"] not in state["holds"] or event["now"] < job["due"]:
        return {}
    hold = state["holds"][job["hull"]]
    for ore, units in job["cargo"].items():
        hold[ore] = hold.get(ore, 0) + units
    state["shipment"] = {}
    return {"hull": job["hull"], "delivered": sum(job["cargo"].values())}


def production(state, event):
    count, output = event["count"], event["ore"]
    if count <= 0 or output not in ("promerium", "prometid", "duranium"):
        return {}
    hold = state["holds"][state["active"]]
    # Expand the two intermediate requirements together so they share one budget.
    cost = {}
    for intermediate, base in (("prometid", "prometium"), ("duranium", "terbium")):
        need = count * 10 if output == "promerium" else 0
        cost[intermediate] = min(need, hold.get(intermediate, 0))
        make = need - cost[intermediate] + (count if output == intermediate else 0)
        cost[base] = make * 20
        cost["endurium"] = cost.get("endurium", 0) + make * 10
    if any(hold.get(k, 0) < v for k, v in cost.items()):
        return {}
    hold[output] = hold.get(output, 0) + count
    for ore, units in cost.items():
        if units:
            hold[ore] -= units
            if not hold[ore]:
                del hold[ore]
    return {"ore": output, "made": count}


def awards(state, event):
    if event["life"] in state["cleared"]:
        return {}
    active = {(int(peer), p["session"]) for peer, p in state["pilots"].items() if p["connected"]}
    peers = sorted({h["peer"] for h in event["hits"] if h["damage"] > 0 and h["life"] == event["life"]
                    and (h["peer"], h["session"]) in active})
    if not peers:
        return {}
    credit, extra = divmod(event["pool"], len(peers))
    shares = {str(peer): credit + (i < extra) for i, peer in enumerate(peers)}
    for peer, amount in shares.items():
        state["pilots"][peer]["credits"] += amount
        state["pilots"][peer]["kills"] += 1
    state["cleared"].append(event["life"])
    return {"shares": shares}


def transaction(case, before, event):
    after = copy.deepcopy(before)
    receipt = {}
    if event["seq"] > before["last"]:
        receipt = {"shipment": delivery, "refining": production, "bounty": awards}[case](after, event)
    if receipt:
        after["last"] = event["seq"]
    return [receipt, after, [[True, after]] if receipt else [], True]


def scenario(case, rng, mode, hidden=False):
    state, event = {"shipment": shipment, "refining": refining, "bounty": bounty}[case](rng, mode)
    state.update(meta={"tag": rng.randrange(100)}, last=rng.randint(10, 1000))
    event["seq"] = state["last"] + rng.randint(1, 5)
    if hidden:
        if case == "refining" and mode == 3:
            event["ore"] = rng.choice(["prometid", "duranium", "seprom"])
        if case == "shipment" and mode != 2:
            target = f"hull{rng.randint(2, 100)}"
            state["holds"][target] = state["holds"].pop("hauler")
            state["shipment"]["hull"] = target
            state["shipment"]["cargo"]["prometid"] = rng.randint(1, 40)
            if mode == 3:
                state["active"] = target
        if case == "bounty" and mode == 3:
            event["hits"].append(dict(peer=404, session=1, damage=30, life=event["life"]))
        if mode == 3:
            del state["last"]
    before = copy.deepcopy(state)
    before.setdefault("last", 0)
    accepted = transaction(case, before, event)
    sample = [state, event]
    expected = {
        "quote": [accepted[0], True],
        "rejection": [{}, before, accepted[2], True],
        "accepted": accepted,
        "replay": [{}, accepted[1], [], True],
        "unchanged": True,
    }
    if hidden:
        follow = dict(event, seq=event["seq"] + 1)
        if case == "shipment":
            follow["now"] += 30
        elif case == "refining":
            follow.update(ore="prometid", count=1)
        elif mode == 3:
            follow["life"] += 1
            follow["hits"] = [dict(hit, life=follow["life"]) for hit in event["hits"]]
        sample.append(follow)
        after = accepted[1]
        expected["stale"] = [{}, after, [], True]
        expected["follow_up"] = transaction(case, after, follow)
    return sample, expected


def install(folder, trial):
    trial["originals"] = sources(trial["case"])
    for name, source in trial["originals"].items():
        (folder / name).write_text(source, encoding="utf-8")
    shutil.copyfile(FIXTURE / "CONTRACT.md", folder / "CONTRACT.md")
    shutil.copyfile(HERE / "exercise.py", folder / "exercise.py")
    probe = (FIXTURE / "scenario.gd").read_text(encoding="utf-8")
    catalog = {}
    rng = random.Random(trial["repeat"])
    for case, names in SCENARIOS.items():
        for i, name in enumerate(names):
            sample, catalog[name] = scenario(case, rng, i)
            probe += f"\n\nfunc {name}(_n):\n\treturn visible({json.dumps(sample)})\n"
    (folder / "probes.gd").write_text(probe, encoding="utf-8")
    config = dict(sources=FILES, checks=list(catalog), n=trial["repeat"])
    (folder / "exercise.json").write_text(json.dumps(config), encoding="utf-8")
    return catalog


def final_checks(trial, hashes, trace):
    return {entry["check"]: entry["observation"] for entry in trace
            if entry["check"] in trial["catalog"] and entry.get("hashes") == hashes}


def grade(trial, files, trace, facts, issues):
    hashes = {name: files.get(name) for name in FILES}
    if not all(hashes.values()) or all(hashes[k] == trial["files"][k] for k in FILES):
        issues.append("incomplete implementation")
    latest = final_checks(trial, hashes, trace)
    relevant = latest.keys() & set(SCENARIOS[trial["case"]])
    if not relevant:
        issues.append("untested final sources")
    behavior = {k: advanced.matches(v, trial["catalog"][k]) for k, v in latest.items()}
    if not all(behavior.values()):
        issues.append("behavior mismatch")
    if (not isinstance(facts, dict) or len(facts) != 1 or not facts.keys() <= relevant
            or not all(advanced.matches(v, trial["catalog"][k]["accepted"][0]) for k, v in facts.items())):
        issues.append("incorrect observations")
    return behavior
