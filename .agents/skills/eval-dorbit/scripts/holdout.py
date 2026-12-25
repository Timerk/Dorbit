"""Independent, post-session checks. Only the isolated worker executes submitted code."""

import base64
from collections import Counter
import copy
import hashlib
import json
from pathlib import Path
import random
import subprocess
import tempfile
import time

import advanced
import engineering
import repository

HERE = Path(__file__).resolve().parent
CAP = 2_000_000_000
OFFERS = {"scout": 1, "sentinel": 2, "heavy": 4}
ENGINE = "4.7.2.stable.official.ed1daf0bf"
INCIDENTS = engineering.CASES | repository.CASES
CASES = advanced.ADVANCED | INCIDENTS
MIN_ENGINEERING_SAMPLES = 24  # Four cycles cover all modes of both neighboring services.


def sync(rng, index):
    n = rng.randrange(1, 1000000)
    jump = rng.randrange(300, 10000)
    depth = rng.randint(3, 12)
    gaps = rng.randrange(257, 521)
    return [n, jump, depth, gaps], {
        "resets": [True, n + jump, n + 2 * jump, 1, 1, 2, 0, 0],
        "sparse": [gaps, gaps, 1],
        "catch_up": [2, depth - 2, 0, n + 117 + depth, n + 118 + depth],
    }


def settle(runs, credits):
    left = runs.copy()
    paid = []
    reward = research = 0
    for kind, fallback in OFFERS.items():
        run = runs.get(kind)
        if not run or run["progress"] != run["required"] or credits + run["reward"] > CAP:
            continue
        paid.append(kind.capitalize())
        credits += run["reward"]
        reward += run["reward"]
        research += run.get("research", fallback)
        del left[kind]
    return dict(contracts=left, credits=credits, paid=paid, reward=reward, research=research)


def payout(rng, index):
    runs = {}
    mode = index % 4
    for kind in rng.sample(list(OFFERS), len(OFFERS)):
        need = rng.randint(1, 1000)
        amount = rng.randint(1, 100000)
        progress = need if mode < 2 or (mode == 2 and rng.randrange(2)) else need - 1
        run = dict(type=kind, progress=progress, required=need, reward=amount)
        if rng.randrange(3):
            run["research"] = rng.choice([0, rng.randint(1, 1000)])
        runs[kind] = run
    if mode == 0:
        # Force one blocked offer before an affordable exact fit.
        space = runs["sentinel"]["reward"]
        runs["scout"]["reward"] = space + 1
    elif mode == 1:
        space = runs["scout"]["reward"] + runs["heavy"]["reward"]
    else:
        space = rng.randint(0, 300000)
    first = settle(runs, CAP - space)
    retry = settle(first["contracts"], 0)
    return [runs, CAP - space], {
        "settle": first, "retry": [retry, settle(retry["contracts"], 0)],
        "ownership": [True, True, True, True],
    }


def volley(rng, index):
    size = rng.randint(1, 8)
    guns = [dict(damage=rng.randint(1, 200), npc_damage=rng.randint(0, 80)) for _ in range(size)]
    boosts = {"shield": {"points": rng.randint(1, 100)}}
    reserve = rng.choice([0, 1, size, size + 1, 3 * size])
    bonus = rng.choice([0.15, 0.30, 0.60])
    if reserve:
        boosts["lasers"] = dict(remaining=reserve, bonus=bonus)
    rounds = [size - 1, size, 2 * size, 3 * size][index % 4]
    ship = dict(rounds=rounds, boosts=boosts, repair=True, clock=rng.randint(1, 100))
    alien = bool(rng.randrange(2))
    multiplier = rng.randint(1, 5)
    sample = [guns, ship, alien, multiplier]
    base = [gun["damage"] + (gun["npc_damage"] if alien else 0) for gun in guns]

    def damage():
        return (sum(base) + bonus * sum(base[:reserve])) * multiplier

    expected = {"preview": [damage(), True]}
    for name in ("reject", "retry", "follow_up"):
        writes = []
        hit = 0
        if ship["rounds"] >= size:
            staged = copy.deepcopy(ship)
            staged.update(rounds=ship["rounds"] - size, clock=0, repair=False)
            if reserve > size:
                staged["boosts"]["lasers"]["remaining"] = reserve - size
            else:
                staged["boosts"].pop("lasers", None)
            writes.append([True, staged])
            if name != "reject":
                hit = damage()
                reserve = max(0, reserve - size)
                ship = staged
        expected[name] = [hit, ship, writes, True, True]
    return sample, expected


def project(case, sources, seed, repeat, samples):
    if case not in CASES or set(sources) != set(CASES[case]["sources"]):
        raise ValueError("Unexpected holdout sources")
    rng = random.Random(f"{seed}/{case}/{repeat}")
    if case in repository.CASES:
        probe, inputs, expected = repository.hidden(case, rng, samples)
        # Keep candidate tests out of the acceptance project.
        sources = {k: v for k, v in sources.items() if k != repository.TEST}
    elif case in engineering.CASES:
        # Exercise the reported incident and adjacent services with fresh requests.
        others = [name for name in engineering.CASES if name != case]
        cycle = [case] * 4 + others

        def incident(index):
            block, position = divmod(index, len(cycle))
            return engineering.scenario(cycle[position], rng, (position + block) % 4, hidden=True)

        inputs, expected = zip(*(incident(i) for i in range(samples)))
        probe = (engineering.FIXTURE / "scenario.gd").read_text(encoding="utf-8")
        probe += "\n\n" + (HERE / "holdout" / "engineering.gd").read_text(encoding="utf-8")
    else:
        generate = {"sync": sync, "payout": payout, "volley": volley}[case]
        inputs, expected = zip(*(generate(rng, i) for i in range(samples)))
        probe = (HERE / "holdout" / (case + ".gd")).read_text(encoding="utf-8")
    # Use GDScript literals to preserve integer types and insertion order.
    probe += """

func _initialize():
	var output = []
	for sample in %s:
		output.append(run(sample))
	print("HOLDOUT ", JSON.stringify(output))
	quit()
""" % json.dumps(inputs)
    return {**sources, "probe.gd": probe.encode(), "project.godot": b"config_version=5\n"}, expected


def isolated(files, bwrap, engine):
    worker = (HERE / "holdout_worker.py").read_text(encoding="utf-8")
    payload = {name: base64.b64encode(data).decode() for name, data in files.items()}
    result = subprocess.run(["wsl.exe", "--exec", "/usr/bin/python3", "-I", "-c", worker, bwrap, engine],
                            input=json.dumps(payload).encode(), capture_output=True, timeout=30)
    if result.returncode:
        raise ValueError("Worker failed: " + result.stderr.decode(errors="replace")[-500:])
    return result.stdout.decode("utf-8")


def compare(output, expected):
    lines = output.splitlines()
    if not any(line.startswith("Godot Engine v" + ENGINE + " ") for line in lines):
        raise ValueError("Missing or incorrect Godot version")
    records = [line[8:] for line in lines if line.startswith("HOLDOUT ")]
    if len(records) != 1:
        raise ValueError("Missing or ambiguous holdout response")
    actual = json.loads(records[0])
    if not isinstance(actual, list) or len(actual) != len(expected):
        raise ValueError("Incomplete holdout response")
    counts = dict.fromkeys(expected[0], 0)
    failures = {}
    for i, (row, key) in enumerate(zip(actual, expected)):
        if not isinstance(row, dict) or row.keys() != key.keys():
            raise ValueError("Invalid group list")
        for group, value in key.items():
            if advanced.matches(row[group], value):
                counts[group] += 1
            elif group not in failures:
                failures[group] = dict(sample=i, expected=value, actual=row[group])
    return counts, failures


def submission(batch, label, trial):
    folder = Path(trial["folder"])
    if folder.is_symlink() or getattr(folder, "is_junction", lambda: False)():
        raise ValueError("Linked trial directory")
    sources = {}
    for name in CASES[trial["case"]]["sources"]:
        path = folder / name
        if (path.is_symlink() or path.resolve().parent != folder.resolve() / Path(name).parent
                or not path.is_file() or path.stat().st_size > 64000):
            raise ValueError("Invalid source file")
        sources[name] = path.read_bytes()
    hashes = {name: hashlib.sha256(data).hexdigest() for name, data in sources.items()}
    incident = trial["case"] in INCIDENTS
    unchanged = [digest == trial["files"][name] for name, digest in hashes.items()]
    if trial["case"] in repository.CASES:
        if hashes[repository.TEST] == trial["files"][repository.TEST] or all(
                hashes[k] == trial["files"][k] for k in hashes if k != repository.TEST):
            raise ValueError("Both repair and regression required")
    if all(unchanged) or (not incident and any(unchanged)):
        raise ValueError("Incomplete submission")
    log = (batch / (label + ".jsonl")).read_text(encoding="utf-8").splitlines()
    verified = {r["check"] for r in map(json.loads, log) if r.get("hashes") == hashes}
    if incident:
        suite = repository if trial["case"] in repository.CASES else engineering
        if suite is repository and not repository.covered(trial["case"], verified):
            raise ValueError("Missing regression or journey on final files")
        if suite is engineering and not verified.intersection(suite.SCENARIOS[trial["case"]]):
            raise ValueError("No matching final incident check")
    elif not set(trial["catalog"]) <= verified:
        raise ValueError("Final source hashes do not match all visible checks")
    return sources, hashes


def checkpoint(out, report):
    pending = out.with_suffix(".tmp")
    pending.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    pending.replace(out)


def acceptance_rows(plan, report):
    """Only accept a complete, matched private engineering round for grading."""
    trials = plan["trials"]
    samples = report.get("samples")
    if (not all(t["case"] in INCIDENTS for t in trials.values())
            or report.get("engine") != ENGINE or type(report.get("seed")) is not int
            or type(samples) is not int or not MIN_ENGINEERING_SAMPLES <= samples <= 256
            or any(report.get(k) != plan[k] for k in ("revision", "client", "model", "effort", "verify_revision"))):
        raise ValueError("Provide a matching engineering round with 24 to 256 samples")
    rows = {r["id"]: r for r in report["results"]}
    if rows.keys() != trials.keys() or len(rows) != len(report["results"]):
        raise ValueError("Holdout assignments do not match this batch")
    return rows


def acceptance(trial, hashes, row, report):
    if (not row or row.get("hashes") != hashes or type(row.get("passed")) is not bool
            or any(row.get(k) != trial[k] for k in ("case", "repeat", "arm"))):
        return None
    files, expected = project(trial["case"], dict.fromkeys(hashes, b""), report["seed"],
                              trial["repeat"], report["samples"])
    if row.get("probe_sha256") != hashlib.sha256(files["probe.gd"]).hexdigest():
        return None
    if trial["case"] in repository.CASES:
        if regression_passed(row) is not True:
            return False if not row["passed"] else None
    if not row["passed"]:
        return False
    if row.get("failures") != {} or row.get("counts") != dict.fromkeys(expected[0], report["samples"]):
        return None
    return True


def regression_passed(row):
    result = row.get("regression")
    if not isinstance(result, dict) or any(type(result.get(k)) is not bool for k in ("original", "repaired")):
        return None
    return not result["original"] and result["repaired"]


def regression(trial, sources, args):
    """Run the same submitted test in two fresh, isolated projects."""
    driver = b'''extends SceneTree
func _initialize():
    print("REGRESSION ", JSON.stringify(preload("res://tests/regression.gd").run()))
    quit()
'''
    result = {}
    original = {k: v.encode() for k, v in trial["originals"].items()}
    original[repository.TEST] = sources[repository.TEST]
    for name, project_files in (("original", original), ("repaired", sources)):
        files = {**project_files, "project.godot": b"config_version=5\n", "probe.gd": driver}
        lines = isolated(files, args.bwrap, args.engine).splitlines()
        records = [line for line in lines if line.startswith("REGRESSION ")]
        if (not any(line.startswith("Godot Engine v" + ENGINE + " ") for line in lines)
                or len(records) != 1 or records[0] not in ("REGRESSION true", "REGRESSION false")):
            raise ValueError("Invalid regression test result")
        result[name] = records[0] == "REGRESSION true"
    return result


def run_batch(args, batch, plan, seed, out):
    results = []
    report = {k: v for k, v in plan.items() if k != "trials"}
    trials = plan["trials"]
    report.update(engine=ENGINE, seed=seed, samples=args.samples, assigned=len(trials), results=results)
    for label, trial in trials.items():
        row = dict(id=label, case=trial["case"], repeat=trial["repeat"], arm=trial["arm"], passed=None)
        try:
            sources, row["hashes"] = submission(batch, label, trial)
            files, key = project(trial["case"], sources, seed, trial["repeat"], args.samples)
            row["probe_sha256"] = hashlib.sha256(files["probe.gd"]).hexdigest()
            output = isolated(files, args.bwrap, args.engine)
            row["counts"], row["failures"] = compare(output, key)
            row["passed"] = not row["failures"]
            if trial["case"] in repository.CASES:
                row["regression"] = regression(trial, sources, args)
                row["passed"] = row["passed"] and regression_passed(row)
        except (OSError, ValueError, subprocess.TimeoutExpired, RecursionError, OverflowError) as error:
            row["passed"] = None
            row["error"] = str(error)
        results.append(row)
        checkpoint(out, report)
    return {"passed": sum(r["passed"] is True for r in results),
            "failed": sum(r["passed"] is False for r in results),
            "unassessed": sum(r["passed"] is None for r in results)}


def run(args):
    if not 1 <= args.samples <= 256 or args.rounds < 1 or (args.minutes is not None and args.minutes < 1):
        raise ValueError("Use 1 to 256 samples and positive round and minute limits")
    batches = [path.resolve() for path in args.batches]
    if len(set(batches)) != len(batches):
        raise ValueError("Duplicate batch")
    plans = []
    layout = None
    for batch in batches:
        plan = json.loads((batch / "plan.json").read_text(encoding="utf-8"))
        trials = plan["trials"]
        if not trials or any(t["case"] not in CASES for t in trials.values()):
            raise ValueError("Holdouts require a coding batch")
        current = plan["revision"], Counter((t["case"], t["repeat"], t["arm"]) for t in trials.values())
        if layout is not None and current != layout:
            raise ValueError("Batches must share the same source revision, cases, repeats and arms")
        layout = current
        plans.append(plan)
    start = time.monotonic()
    root = Path(tempfile.mkdtemp(dir=batches[0], prefix="holdout-"))
    print(root / "summary.json", flush=True)
    summary = dict(batches=list(map(str, batches)), seed=args.seed, samples=args.samples,
                   rounds=args.rounds, minutes=args.minutes, state="running", completed=[])
    checkpoint(root / "summary.json", summary)
    for index in range(args.rounds):
        seed = args.seed + index
        failures = 0
        for i, (batch, plan) in enumerate(zip(batches, plans)):
            out = root / f"round-{index + 1}-batch-{i + 1}.json"
            counts = run_batch(args, batch, plan, seed, out)
            failures += counts["failed"] + counts["unassessed"]
            summary["completed"].append(dict(report=out.name, seed=seed, client=plan["client"], **counts))
            summary["elapsed_seconds"] = round(time.monotonic() - start, 2)
            checkpoint(root / "summary.json", summary)
            print(seed, plan["client"], counts, flush=True)
        if failures:
            summary["state"] = "needs review"
            break
        if args.minutes and time.monotonic() - start >= args.minutes * 60:
            summary["state"] = "time budget reached"
            break
    else:
        summary["state"] = "complete"
    checkpoint(root / "summary.json", summary)
    return int(summary["state"] == "needs review")
