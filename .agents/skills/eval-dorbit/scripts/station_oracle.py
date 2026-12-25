"""Independent station journey expectations. Only inputs enter candidate projects."""

from copy import deepcopy

CAP = 2_000_000_000
POINT_CAP = 1_000_000
OFFERS = {"scout": 1, "sentinel": 2, "heavy": 4}
PRICES = {"x1": 10, "x2": 50, "x3": 100, "r-310": 10000, "plt-2026": 50000, "plt-2021": 50000,
          "plt-3030": 70000, "eco-10": 150000, "hstrm-01": 250000}
STARTER = dict.fromkeys([*PRICES, "x4"], 0)
STARTER.update({"x1": 10000, "r-310": 100})
COSTS = [dict(prometid=50, duranium=50), dict(prometid=100, duranium=100, promerium=10),
         dict(promerium=25), dict(promerium=50, seprom=2), dict(promerium=80, seprom=5)]
PREVIOUS = {"cargo_compression": None, "salvage_drones": "cargo_compression",
            "reinforced_plating": None, "shield_capacitors": "reinforced_plating"}


def price(tree):
    return min(CAP, 100000 * 2 ** tree["resets"])


def view(p):
    tree = p["equipment"]["research"]
    rewards = {k: v.get("research", OFFERS[k]) for k, v in p["hunts"].items()}
    return dict(wallet=p["credits"], points=tree["points"], spent=sum(tree["skills"].values()),
                reset=price(tree), rewards=rewards, rounds=p["ammo"].copy())


def apply(p, e):
    if e["seq"] <= p["revision"]:
        return {}
    action = e["action"]
    tree = p["equipment"]["research"]
    skills = tree["skills"]
    if action == "kill":
        hunt = p["hunts"].get(e["kind"])
        if not hunt or hunt["progress"] == hunt["required"]:
            return {}
        hunt["progress"] += 1
        return dict(progress=hunt["progress"])
    if action == "claim":
        paid = []
        credits = points = 0
        for kind, fallback in OFFERS.items():
            hunt = p["hunts"].get(kind)
            if not hunt or hunt["progress"] != hunt["required"] or p["credits"] + hunt["reward"] > CAP:
                continue
            paid.append(kind.capitalize())
            p["credits"] += hunt["reward"]
            credits += hunt["reward"]
            points += hunt.get("research", fallback)
            del p["hunts"][kind]
        if not paid:
            return {}
        tree["points"] = min(POINT_CAP, tree["points"] + points)
        return dict(paid=paid, credits=credits, points=points)
    if action == "learn":
        skill = e["skill"]
        prior = PREVIOUS[skill]
        level = skills.get(skill, 0)
        if level >= 5 or not tree["points"] or (prior and skills.get(prior, 0) < 5):
            return {}
        if any(p["stock"][k] < v for k, v in COSTS[level].items()):
            return {}
        for k, v in COSTS[level].items():
            p["stock"][k] -= v
        tree["points"] -= 1
        skills[skill] = level + 1
        return dict(level=level + 1)
    if action == "reset":
        cost = price(tree)
        if not skills or p["credits"] < cost:
            return {}
        p["credits"] -= cost
        tree["points"] = min(POINT_CAP, tree["points"] + sum(skills.values()))
        tree["resets"] = min(tree["resets"] + 1, 64)
        skills.clear()
        return dict(charged=cost)
    kind, batches = e["kind"], e["batches"]
    if kind not in PRICES or not 1 <= batches <= 10000:
        return {}
    cost, shots = PRICES[kind] * batches, 100 * batches
    if cost > p["credits"] or p["ammo"][kind] + shots > CAP:
        return {}
    p["credits"] -= cost
    p["ammo"][kind] += shots
    return dict(charged=cost, shots=shots)


def expected(saved, events):
    p = deepcopy(saved)
    p.setdefault("revision", 0)
    p["equipment"].setdefault("research", dict(points=0, resets=0, skills={}))
    p["ammo"] = STARTER | p["ammo"]
    log = dict(views=[view(p)], quotes=[], receipts=[], writes=[], rejections=[], replays=[], independent=True)
    for event in events:
        receipt = apply(p, event)
        if receipt:
            p["revision"] = event["seq"]
        log["quotes"].append([receipt, True])
        log["rejections"].append([{}, True, int(bool(receipt))])
        log["receipts"].append(receipt)
        log["writes"].append([int(bool(receipt)), True])
        log["replays"].append([{}, 0, True])
        log["views"].append(view(p))
    log["final"] = p
    return log


def sample(case, rng, mode, hidden=False):
    revision = rng.randint(1, 500)
    tree = dict(points=rng.randint(2, 8), resets=0, skills={})
    p = dict(revision=revision, equipment=dict(research=tree, active="tug"),
             ammo={"x1": rng.randint(1, 300), "x2": 0, "x3": 0, "x4": 7},
             hunts={}, credits=rng.randint(2_000_000, 4_000_000), meta=dict(marker=rng.randrange(100)),
             stock=dict(prometid=250, duranium=250, promerium=200, seprom=8))
    actions = []

    def add(action, **args):
        actions.append(dict(action=action, **args))

    def buy(kind, batches):
        add("buy", kind=kind, batches=batches)

    first, second = ("reinforced_plating", "shield_capacitors") if hidden else ("cargo_compression", "salvage_drones")
    if case == "redeem":
        amount = rng.randint(50, 900)
        for i, kind in enumerate(reversed(OFFERS)):
            p["hunts"][kind] = dict(type=kind, required=3, progress=2 if kind == "scout" else 3,
                                    reward=amount + i, run=str(i) * 64)
        p["hunts"]["heavy"]["research"] = 0
        p["hunts"]["scout"]["research"] = rng.randint(5, 15)
        if mode == 1:
            p["credits"] = CAP - amount - 1
        elif mode == 2:
            del p["equipment"]["research"]
        elif mode == 3:
            tree["points"] = POINT_CAP - 1
            p["hunts"]["scout"]["progress"] = 0
        add("kill", kind="scout")
        add("claim")
        buy("r-310", 1)
        add("claim")
        add("learn", skill=first)
    elif case == "retrain":
        tree["skills"][first] = [4, 3, 1, 5][mode]
        tree["resets"] = [0, 2, 1, rng.choice([14, 15, 64])][mode]
        if mode == 3:
            p["credits"] = CAP
            tree["points"] = POINT_CAP
        if mode == 2:
            p["stock"]["promerium"] = 9
            p["credits"] = price(tree) - 1
        add("learn", skill=second if mode == 2 else first)
        add("learn", skill=second)
        add("reset")
        add("learn", skill=first)
        add("reset")
    else:
        n = rng.randint(2, 7)
        if mode == 0:
            buy("r-310", n)
            buy("x3", n + 1)
        elif mode == 1:
            buy("x4", 1)
            buy("x1", 0)
            buy("eco-10", 2)
        elif mode == 2:
            p["ammo"]["x2"] = CAP - 100 * n
            buy("x2", n)
            buy("x2", 1)
        else:
            p["credits"] = 100000
            buy("x1", 10001)
            buy("x1", 10000)
            buy("x1", 1)
        add("learn", skill=first)
    if hidden:
        if mode == 0:
            del p["revision"]
        if mode == 1:
            p["ammo"]["r-310"] = rng.randint(200, 500)
        buy(rng.choice(["plt-2021", "unknown", "hstrm-01"]), rng.randint(1, 3))
    for action in actions:
        revision += rng.randint(1, 6)
        action["seq"] = revision
    if hidden:
        actions.append(dict(action="buy", kind="x1", batches=1, seq=0))
    return [p, actions], expected(p, actions)
