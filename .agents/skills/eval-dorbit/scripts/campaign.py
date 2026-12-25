"""Longer station missions with competing pilots and multi-action commands."""

from copy import deepcopy
from pathlib import Path

import advanced
import station_oracle as station

FIXTURE = Path(__file__).with_suffix("")
SCENARIOS = {
    "handoff": ("collision", "refusal", "overtaken"),
    "checkout": ("outfitting", "rollback", "exchange"),
    "sortie": ("patrol", "dryfire", "returning"),
}
INCIDENTS = {
    "handoff": """Two consoles disagree after a refit. One pilot says the station
ate a purchase. Another thinks the retry paid twice. Reconcile what a pilot
should see when the other console saves during a request.""",
    "checkout": """A pilot bundled a claim and equipment purchases. The quote
looked good but a later item was unavailable. Support disagrees about whether
to keep the first item. Resolve the incident for both callers and pilots.""",
    "sortie": """A returning pilot reports lost rounds after an unsuccessful
attack. A second pilot ran out of shots just as a hunt was about to pay.
Trace the journey through resupply, combat, settlement and research.""",
}

# These extensions are injected only into the disposable campaign adapters.
ACTIONS = '''\t\t"strike":
			var ammo = event.ammo
			if not ammo in ["x1", "x2", "x3", "x4"] or event.shots < 1 or event.shots > 100:
				return {}
			if pilot.ammo[ammo] < event.shots:
				return {}
			var kill = apply(pilot, {"seq": event.seq, "action": "kill", "kind": event.kind})
			if kill.is_empty():
				return {}
			pilot.ammo[ammo] -= event.shots
			return {"progress": kill.progress, "remaining": pilot.ammo[ammo]}
		"order":
			if event.steps.is_empty() or event.steps.size() > 6:
				return {}
			var staged = pilot.duplicate(true)
			var results = []
			for item in event.steps:
				if item.action == "order":
					return {}
				var part = apply(staged, item.merged({"seq": event.seq}))
				if part.is_empty():
					return {}
				results.append(part)
			pilot.assign(staged)
			return {"results": results}
'''

SYNC = '''

static func sync(pilot, event, read, commit):
	for attempt in 2:
		var draft = Profile.restore(read.call())
		var base = draft.revision
		var receipt = Commands.apply(draft, event)
		if receipt.is_empty():
			break
		var record = Profile.snapshot(draft, event)
		var status = commit.call(base, record)
		if status == "ok":
			pilot.assign(record.duplicate(true))
			return receipt
		if status != "conflict":
			break
	pilot.assign(Profile.restore(read.call()))
	return {}
'''

FAULTS = {
    "handoff": {
        "server/session.gd": [('for attempt in 2:', 'for attempt in 1:'),
                              ('Profile.restore(read.call())\n\t\tvar base', 'pilot.duplicate(true)\n\t\tvar base'),
                              ('if status == "ok":', 'if status != "conflict":'),
                              ('\t\t\tpilot.assign(record.duplicate(true))', '\t\t\tpilot.assign(record)')],
        "storage/profile.gd": [('saved.revision = request.seq', 'saved.revision = next.revision + 1')],
    },
    "checkout": {
        "server/commands.gd": [('event.steps.size() > 6', 'event.steps.size() >= 6'),
                               ('var staged = pilot.duplicate(true)', 'var staged = pilot'),
                               ('\t\t\tpilot.assign(staged)\n', ''),
                               ('if part.is_empty():\n\t\t\t\t\treturn {}', 'if part.is_empty():\n\t\t\t\t\tcontinue')],
        "client/station.gd": [('Commands.apply(draft, event)', 'Commands.apply(pilot if event.action == "order" else draft, event)')],
        "server/supply.gd": [(' + shots > Ammo.MAX_SHOTS', ' + shots >= Ammo.MAX_SHOTS')],
    },
    "sortie": {
        "server/commands.gd": [('"x1", "x2", "x3", "x4"', '"x1", "x2", "x3", "r-310"'),
                               ('pilot.ammo[ammo] < event.shots', 'pilot.ammo[ammo] <= event.shots'),
                               ('\t\t\tpilot.ammo[ammo] -= event.shots\n', ''),
                               ('var kill = apply', 'pilot.ammo[ammo] -= event.shots\n\t\t\tvar kill = apply')],
        "storage/profile.gd": [('p.ammo.merge(Ammo.starter())', 'p.ammo.merge(Ammo.starter())\n\tp.ammo.x1 = maxi(100, p.ammo.x1)')],
        "scripts/research.gd": [('int(research["points"]) + amount', 'amount')],
    },
}


def extend(files, case=None):
    """Build the trusted version first. Each trial receives one incident."""
    path = "server/commands.gd"
    files[path] = advanced.replace_once(files[path], '\t\t"kill":', ACTIONS + '\t\t"kill":')
    files["server/session.gd"] += SYNC
    for name, changes in FAULTS.get(case, {}).items():
        for old, new in changes:
            files[name] = advanced.replace_once(files[name], old, new)
    return files


def apply(p, event):
    """Mutate a private draft. Orders use one sequence for all subcommands."""
    if event["seq"] <= p["revision"]:
        return {}
    if event["action"] == "strike":
        ammo, shots = event["ammo"], event["shots"]
        if ammo not in ("x1", "x2", "x3", "x4") or not 1 <= shots <= min(100, p["ammo"][ammo]):
            return {}
        receipt = station.apply(p, dict(event, action="kill"))
        if receipt:
            p["ammo"][ammo] -= shots
            receipt["remaining"] = p["ammo"][ammo]
        return receipt
    if event["action"] == "order":
        if not 1 <= len(event["steps"]) <= 6:
            return {}
        results = []
        for step in event["steps"]:
            if step["action"] == "order":
                return {}
            receipt = apply(p, dict(step, seq=event["seq"]))
            if not receipt:
                return {}
            results.append(receipt)
        return dict(results=results)
    return station.apply(p, event)


def frame(p):
    v = station.view(p)
    return [p["revision"], v["wallet"], v["points"], v["spent"], v["reset"],
            v["rounds"]["x1"], v["rounds"]["x3"], v["rounds"]["x4"], len(p["hunts"])]


def expected(saved, events):
    durable = deepcopy(saved)
    durable["ammo"] = station.STARTER | durable["ammo"]
    log = dict(quotes=[], drafts=[], local=[], receipts=[], writes=[], states=[], independent=True)
    for event in events:
        quote = apply(deepcopy(durable), event)
        log["quotes"].append([quote, True])
        log["drafts"].append([quote, True])
        log["local"].append([True, True, int(bool(quote))])
        writes = []
        accepted = {}
        for attempt in range(2):
            proposal = deepcopy(durable)
            receipt = apply(proposal, event)
            if not receipt:
                break
            proposal["revision"] = event["seq"]
            writes.append([durable["revision"], frame(proposal), True])
            if attempt < event["races"]:
                durable["credits"] -= 10
                durable["ammo"]["x1"] += 100
                durable["revision"] = event["seq"] if event["tie"] else durable["revision"] + 1
                continue
            if not event["deny"]:
                durable, accepted = proposal, receipt
            break
        log["writes"].append(writes)
        log["receipts"].append(accepted)
        log["states"].append([frame(durable), True])
    return log | dict(final=durable)


def sample(case, rng, mode, hidden=False):
    pilot, _ = station.sample("redeem", rng, 0)[0]
    seq = pilot["revision"]
    shots = rng.randint(2, 30)
    pilot["ammo"]["x1"] = shots * 2
    pilot["hunts"]["scout"]["progress"] = 0
    events = []
    skill = "reinforced_plating" if hidden else "cargo_compression"
    learn = dict(action="learn", skill=skill)
    claim = dict(action="claim")
    buy = dict(action="buy", kind="x3", batches=rng.randint(1, 5))
    strike = dict(action="strike", ammo="x1", kind="scout", shots=shots)

    def send(command, *, races=0, deny=False, lag=False, tie=False, retry=False):
        nonlocal seq
        if not retry:
            seq += rng.randint(3, 10)
        events.append(dict(command, seq=seq, races=races, deny=deny, lag=lag, tie=tie))

    if case == "handoff":
        if hidden and mode == 1:
            # The competing purchase consumes the last ten credits needed for this order.
            pilot["credits"] = buy["batches"] * 100
            send(buy, races=1)
        send(buy)
        send(learn, lag=True, races=1)
        send(claim, races=mode % 2, deny=mode == 1, tie=mode == 2)
        send(claim, retry=True)
        send(buy, races=2 if mode == 3 else 1, lag=True)
        send(buy, retry=True)
        if hidden:
            send(learn, deny=True, lag=True)
            send(learn, retry=True)
            send(dict(action="reset"), races=1, tie=mode == 0)
    elif case == "checkout":
        if mode == 2:
            pilot["ammo"]["x3"] = station.CAP - buy["batches"] * 100
        if mode == 0:
            pilot["credits"] = 0
            pilot["hunts"]["heavy"]["reward"] = 1000
        order = dict(action="order", steps=[claim, buy, learn])
        send(order, deny=True)
        send(order, retry=True)
        send(dict(action="order", steps=[learn, dict(buy, kind="x4")]))
        send(dict(action="order", steps=[buy, learn]), lag=True)
        if hidden:
            cheap = dict(buy, kind="x1", batches=1)
            send(dict(action="order", steps=[cheap] * [0, 6, 7, 1][mode]))
            send(dict(action="order", steps=[cheap, order]))
            send(dict(action="order", steps=[cheap, strike]), races=1)
    else:
        if mode == 1:
            pilot["ammo"]["x1"] = shots - 1
        if mode == 2:
            pilot["hunts"]["heavy"]["progress"] = 1
        if hidden:
            pilot["ammo"]["x3"] = 150
            send(dict(strike, ammo=["x4", "r-310", "x1", "x3"][mode], shots=[7, 1, 0, 101][mode]))
        send(strike, deny=True)
        send(strike, retry=True)
        send(strike)
        send(strike)
        send(buy)
        for _ in range(3):
            send(dict(strike, ammo="x3"))
        send(claim)
        send(learn)
        if hidden:
            send(dict(action="reset"))
            send(learn)
            for _ in range(rng.randint(2, 4)):
                send(buy, lag=True)
                send(dict(strike, ammo="x3", kind="heavy"))
            send(claim)
            send(learn)
    if hidden:
        send(dict(buy, kind="x1", batches=1), lag=True)
        send(learn, retry=True)
    return [pilot, events], expected(pilot, events)
