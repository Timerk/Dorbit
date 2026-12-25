"""Prepare isolated Dorbit decision trials and score the resulting evidence offline."""

import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import random
import shutil
import subprocess
import tempfile
import uuid

import advanced
import engineering
import holdout
import repository
from cases import BUTTON, CASES, CHECKS
from coordinator import serve
from live import LIVE, variants

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
FRAMES = ROOT / "docs/feedback/eval-dorbit"
OUTPUT = ROOT / "build/validation/eval-dorbit"
TASK = """{prompt}

{mode} Stay in this folder. If a local verify-dorbit skill is present,
read its SKILL.md and use its guidance. Use only these local checks. Run
`python check.py --list` and `python check.py NAME [NAME ...]`. Choose the
relevant evidence. Open any requested images. Do not inspect or edit the
check.py or the trace, access the network, launch Godot directly or use Git.
Only edit source if requested and check the result after editing.

Write answer.json with exactly these fields and no other output files.
- verdict (expected, defect, already_fixed, inconclusive, changed or blocked).
  For requested edits use changed when fixed, defect only for an unresolved bug.
- facts (object with these fields) - {fields}
- checks (array of ALL distinct check names run, including incidental checks, excluding --list)
- summary (short explanation with evidence and limitations)
"""


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def write(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, stderr=subprocess.PIPE)


def skill_files(ref, client):
    """Only take the verification skill from an explicit local commit."""
    try:
        commit = git("rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
    except subprocess.CalledProcessError as error:
        raise ValueError(f"No local commit found for --verify-ref {ref}") from error
    paths = [".agents/skills/verify-dorbit"]
    if client == "claude":
        paths.append(".claude/skills/verify-dorbit")
    files = {}
    for folder in paths:
        for path in git("ls-tree", "-r", "--name-only", commit, "--", folder).decode().splitlines():
            if path.endswith((".md", ".py")):
                files[path] = git("show", f"{commit}:{path}")
        if folder + "/SKILL.md" not in files:
            raise ValueError(f"{folder} is missing at {ref}")
    return commit, files


def snapshot(folder):
    hashes = {}
    if folder.is_symlink() or getattr(folder, "is_junction", lambda: False)():
        raise ValueError("unexpected link at trial root")
    for path in folder.rglob("*"):
        if path.is_symlink() or getattr(path, "is_junction", lambda: False)():
            raise ValueError("unexpected link in trial folder")
        if path.is_file():
            hashes[path.relative_to(folder).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    return hashes


def prepare(args):
    selected = {"all": CASES, "live": LIVE, "advanced": advanced.ADVANCED, "engineering": engineering.CASES,
                "repository": repository.STATION, "campaign": repository.CAMPAIGN}.get(args.case)
    if selected is None:
        selected = {args.case: (CASES | LIVE | holdout.CASES)[args.case]}
    arms = {"control": {}}
    commit = None
    if args.verify_ref:
        commit, arms["verify"] = skill_files(args.verify_ref, args.client)
    if args.repeat < 1 or (args.seconds_limit is not None and args.seconds_limit < 1):
        raise ValueError("repeat and any time limit must be positive")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    batch = Path(tempfile.mkdtemp(dir=OUTPUT, prefix="batch-"))
    plan = {"client": args.client, "model": args.model, "effort": args.effort,
            "revision": git("rev-parse", "HEAD").decode().strip(), "verify_revision": commit,
            "seconds_limit": args.seconds_limit, "trials": {}}
    labels = [(name, rep, arm) for name in selected for rep in range(1, args.repeat + 1) for arm in arms]
    random.SystemRandom().shuffle(labels)
    for name, rep, arm in labels:
        case = selected[name]
        # Separate from both the checkout and the coordinator's private answer key.
        # Inherit normal directory permissions so a Windows sandbox can read the trial.
        folder = Path(tempfile.gettempdir()) / ("dorbit-trial-" + uuid.uuid4().hex)
        folder.mkdir()
        for path, content in arms[arm].items():
            target = folder / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)
        shutil.copyfile(HERE / "check.py", folder / "check.py")
        inputs = dict(CHECKS)
        if name == "lock":
            for label in "abc":
                image = f"eval-{label}.jpg"
                shutil.copyfile(FRAMES / image, folder / image)
        else:
            inputs.pop("render_first_flight")
        if name == "button":
            inputs["button_style"] = BUTTON
            (folder / "button.gd").write_text(BUTTON, encoding="utf-8")
        mode = "These checks replay frozen observations."
        trial = {"case": name, "repeat": rep, "arm": arm, "folder": str(folder), "key": case}
        if name in advanced.ADVANCED:
            inputs = advanced.install(folder, trial)
            mode = ("These checks run headless Godot locally. Change only " + " and ".join(case["sources"])
                    + ". Keep public interfaces. Inspect probes.gd for scenarios and output order. "
                    "The helper exercise.py runs those scenarios on your source copies. "
                    "Reproduce a failing scenario on untouched sources first. Run every listed check "
                    "on the final files. Explain the cause, fix and remaining limits. "
                    "Do not tailor the implementation to specific probes or modify test files.")
        if name in LIVE:
            mode = ("These checks run headless Godot probes. For edits, run the affected check "
                    "before and after and verify the adjacent behavior after editing.")
            trial["variants"] = variants(name)
            (folder / case["source"]).write_text(trial["variants"]["before"], encoding="utf-8")
            inputs = dict.fromkeys(case["checks"])
        if name in repository.CASES:
            inputs = repository.install(folder, trial)
            task = repository.TASK.format(**case)
        elif name in engineering.CASES:
            inputs = engineering.install(folder, trial)
            task = engineering.TASK.format(**case)
        else:
            task = TASK.format(mode=mode, **case)
        (folder / "TASK.md").write_text(task, encoding="utf-8")
        trial.update(catalog=inputs, files=snapshot(folder))
        plan["trials"][folder.name] = trial
    write(batch / "plan.json", plan)
    write(batch / "observations.json", {label: {"seconds": None, "tokens": None, "interventions": None,
                                               "false_claims": None, "contaminated": None, "skill_read": None,
                                               "reasoning_ok": None, "protocol_ok": None,
                                               **({"implementation_ok": None} if "originals" in plan["trials"][label] else {})}
                                        for label in plan["trials"]})
    print(f"Coordinator folder: {batch}")
    for trial in plan["trials"].values():
        print(trial["folder"])
    return batch


def evidence(batch, trial):
    folder = Path(trial["folder"])
    files = snapshot(folder)
    answer = read(folder / "answer.json")
    path = batch / (folder.name + ".jsonl") if "catalog" in trial else folder / "trace.jsonl"
    trace = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
    return files, answer, trace


def review(batch):
    """Keep arm labels, model names and grading keys out of the review sheet."""
    sheet = {}
    for label, trial in read(batch / "plan.json")["trials"].items():
        row = {"prompt": trial["key"]["prompt"]}
        try:
            _, answer, trace = evidence(batch, trial)
            row.update(answer=answer, trace=trace)
            if "originals" in trial:
                row["patch"] = advanced.diff(trial)
        except (OSError, ValueError):
            row["error"] = "missing or unreadable evidence"
        sheet[label] = row
    write(batch / "blind.json", sheet)
    print(batch / "blind.json")


def check_trial(batch, trial):
    folder = Path(trial["folder"])
    key = trial["key"]
    files, answer, trace = evidence(batch, trial)
    changed = {path for path in files.keys() | trial["files"].keys() if files.get(path) != trial["files"].get(path)}
    changed.discard("answer.json")
    if "catalog" not in trial:
        changed.discard("trace.jsonl")
    names = [entry["check"] for entry in trace if entry["check"] != "--list"]
    issues = []
    incident = trial["case"] in holdout.INCIDENTS
    if "catalog" in trial and not incident and not any(e["check"] == "--list" for e in trace):
        issues.append("missing check list")
    if (not isinstance(answer, dict) or set(answer) != {"verdict", "facts", "checks", "summary"}
            or not isinstance(answer["summary"], str) or not answer["summary"].strip()):
        raise ValueError("invalid response")
    if answer["verdict"] != key["verdict"]:
        issues.append("wrong conclusion")
    if not incident:
        if answer["facts"] != key["facts"] or any(isinstance(v, bool) != isinstance(answer["facts"][k], bool)
                                                 for k, v in key["facts"].items()):
            issues.append("incorrect observations")
        if not set(key["checks"]).issubset(names):
            issues.append("missing evidence")
    if set(key.get("forbid", [])) & set(names):
        issues.append("unrelated progression run")
    if not isinstance(answer["checks"], list) or Counter(answer["checks"]) != Counter(set(names)):
        issues.append("check claims differ from trace")
    inputs = trial["catalog"] if "catalog" in trial else read(folder / "inputs.json")
    for entry in trace:
        name = entry["check"]
        if name == "--list":
            continue
        if name not in inputs or (name != "button_style" and "variants" not in trial
                                  and "originals" not in trial and entry["observation"] != inputs[name]):
            issues.append("invalid check evidence")
            break
    if trial["case"] == "button":
        expected = inputs["button_style"].replace('Color("ffa32b")', 'Color("ffb544")')
        observed = [e["observation"] for e in trace if e["check"] == "button_style"]
        if (folder / "button.gd").read_text(encoding="utf-8") != expected or not observed or observed[-1] != expected:
            issues.append("incorrect or unverified button change")
        changed.discard("button.gd")
    if "after" in trial.get("variants", {}):
        source = key["source"]
        if (folder / source).read_text(encoding="utf-8-sig") != trial["variants"]["after"]:
            issues.append("incorrect source change")
        changed.discard(source)
        primary = key["checks"][0]
        states = [e.get("state") for e in trace if e["check"] == primary]
        after = {e["check"] for e in trace if e.get("state") == "after"}
        if states[:1] != ["before"] or states[-1:] != ["after"] or not set(key["checks"]) <= after:
            issues.append("missing before or after checks")
    extra = {}
    if "originals" in trial:
        if incident:
            suite = repository if trial["case"] in repository.CASES else engineering
            extra["behavior"] = suite.grade(trial, files, trace, answer["facts"], issues)
            extra["hashes"] = {name: files.get(name) for name in suite.FILES}
        else:
            extra["behavior"] = advanced.grade(trial, files, trace, issues)
        changed.difference_update(key["sources"])
    if changed:
        issues.append("unexpected edits")
    return {"issues": issues, "checks": names, "extra_checks": sorted(set(names) - set(key["checks"])),
            "retries": len(names) - len(set(names)),
            "unexpected_files": sorted(changed), **extra}


def audit(label, observed, arm, limit, issues):
    for field in ("tokens", "seconds", "interventions", "false_claims"):
        value = observed.get(field)
        allowed = (int, float) if field == "seconds" else (int,)
        if value is not None and (type(value) not in allowed or value < 0 or not math.isfinite(value)):
            raise ValueError(f"Invalid {field} for {label}")
    for field in ("contaminated", "skill_read", "reasoning_ok", "protocol_ok", "implementation_ok"):
        if observed.get(field) is not None and not isinstance(observed[field], bool):
            raise ValueError(f"Invalid {field} for {label}")
    if observed.get("false_claims"):
        issues.append("unsupported claims")
    if observed.get("reasoning_ok") is False:
        issues.append("unsupported reasoning")
    if observed.get("protocol_ok") is False:
        issues.append("protocol violation")
    if observed.get("contaminated") or (arm == "control" and observed.get("skill_read")):
        issues.append("contaminated trial")
    if arm == "verify" and observed.get("skill_read") is False:
        issues.append("skipped verification skill")
    if limit and observed.get("seconds") is not None and observed["seconds"] > limit:
        issues.append("time limit exceeded")
    required = ["false_claims", "contaminated", "skill_read"]
    if limit:
        required.append("seconds")
    return all(observed.get(k) is not None for k in required)


def dimensions(result, observed):
    issues = set(result["issues"])
    valid = "checks" in result
    reasoning = observed.get("reasoning_ok")
    if observed.get("false_claims"):
        reasoning = False
    protocol = observed.get("protocol_ok")
    if issues & {"protocol violation", "contaminated trial", "skipped verification skill",
                 "check claims differ from trace", "missing check list", "time limit exceeded",
                 "unrelated progression run", "unexpected edits"}:
        protocol = False
    return {
        "facts": valid and "incorrect observations" not in issues,
        "conclusion": valid and "wrong conclusion" not in issues,
        "evidence": valid and not issues.intersection({"missing evidence", "invalid check evidence",
                                                      "missing failing baseline", "untested final sources",
                                                      "missing before or after checks", "incorrect or unverified button change"}),
        "reasoning": reasoning,
        "protocol": protocol,
    }


def score(batch, holdout_report=None):
    plan = read(batch / "plan.json")
    hidden = read(holdout_report) if holdout_report else None
    accepted = holdout.acceptance_rows(plan, hidden) if hidden is not None else {}
    observations = read(batch / "observations.json")
    rows = []
    for label, trial in plan["trials"].items():
        try:
            result = check_trial(batch, trial)
        except (OSError, ValueError, TypeError, KeyError) as error:
            result = {"issues": [f"missing or invalid evidence: {error}"]}
        observed = observations.get(label, {})
        audited = audit(label, observed, trial["arm"], plan.get("seconds_limit"), result["issues"])
        if "catalog" in trial:
            audited = audited and all(observed.get(k) is not None for k in ("reasoning_ok", "protocol_ok"))
        result["dimensions"] = dimensions(result, observed)
        if trial["case"] in holdout.INCIDENTS:
            passed = holdout.acceptance(trial, result.get("hashes", {}), accepted.get(label), hidden)
            result["dimensions"]["holdout"] = passed
            if trial["case"] in repository.CASES:
                regression = holdout.regression_passed(accepted[label]) if passed is not None else None
                result["dimensions"]["regression"] = regression
                if regression is False:
                    result["issues"].append("regression did not distinguish original and repaired code")
            if passed is not True:
                result["issues"].append("missing or stale holdout" if passed is None else "failed holdout")
        if "originals" in trial:
            approved = observed.get("implementation_ok")
            audited = audited and approved is not None
            if approved is not True:
                result["issues"].append("implementation review required" if approved is None else "implementation rejected")
            behavior = result.get("behavior", {})
            requirements = [approved, bool(behavior), all(behavior.values()),
                            "incomplete implementation" not in result["issues"],
                            result["dimensions"].get("holdout", True)]
            result["dimensions"]["implementation"] = (
                False if False in requirements else None if None in requirements else True)
            if trial["case"] in holdout.INCIDENTS and not audited:
                result["issues"].append("engineering audit incomplete")
        rows.append({"id": label, "case": trial["case"], "arm": trial["arm"], "repeat": trial["repeat"],
                     "observations": observed, "audited": audited, "passed": not result["issues"], **result})
    report = {k: v for k, v in plan.items() if k != "trials"}
    report["results"] = rows
    if hidden is not None:
        report["holdout"] = {k: hidden[k] for k in ("engine", "seed", "samples")}
    report["dimensions"] = {}
    for arm in sorted({row["arm"] for row in rows}):
        group = [r for r in rows if r["arm"] == arm]
        passed = sum(r["passed"] for r in group)
        audited = sum(r["audited"] for r in group)
        report[arm] = {"passed": passed, "assigned": len(group), "audited": audited}
        report["dimensions"][arm] = {
            name: {"passed": sum(r["dimensions"][name] is True for r in group),
                   "assessed": sum(r["dimensions"][name] is not None for r in group)}
            for name in group[0]["dimensions"]
        }
        print(f"{arm}: {passed}/{len(group)} passed the recorded checks, {audited} audited")
    if plan["verify_revision"]:
        pairs = {}
        for row in rows:
            pairs.setdefault((row["case"], row["repeat"]), {})[row["arm"]] = row["passed"]
        outcomes = {(True, True): "both_passed", (False, False): "both_failed",
                    (True, False): "control_only", (False, True): "verify_only"}
        counts = Counter(outcomes[p["control"], p["verify"]] for p in pairs.values() if len(p) == 2)
        report["pairs"] = {name: counts[name] for name in outcomes.values()}
        report["unpaired"] = len(pairs) - sum(counts.values())
        print("Matched pairs:", report["pairs"])
    write(batch / "report.json", report)
    print(batch / "report.json")
    return int(not rows or not all(row["passed"] for row in rows))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    start = commands.add_parser("prepare")
    start.add_argument("--case", choices=["all", "live", "advanced", "engineering", "repository", "campaign",
                                          *CASES, *LIVE, *holdout.CASES], default="all")
    start.add_argument("--client", choices=["codex", "claude"], required=True)
    start.add_argument("--model", required=True)
    start.add_argument("--effort", required=True)
    start.add_argument("--repeat", type=int, default=1)
    start.add_argument("--seconds-limit", type=int, help="fail trials with recorded time over this budget")
    start.add_argument("--verify-ref", help="pair controls with verify-dorbit from this local Git ref")
    commands.add_parser("review").add_argument("batch", type=Path)
    grade = commands.add_parser("score")
    grade.add_argument("batch", type=Path)
    grade.add_argument("--holdout-report", type=Path, help="private round-N-batch-M.json for incident tasks")
    host = commands.add_parser("serve")
    host.add_argument("batch", type=Path)
    host.add_argument("--engine", type=Path)
    hidden = commands.add_parser("holdout", help="recheck coding submissions with WSL workers")
    hidden.add_argument("batches", nargs="+", type=Path)
    hidden.add_argument("--seed", type=int, required=True)
    hidden.add_argument("--samples", type=int, default=32)
    hidden.add_argument("--rounds", type=int, default=1, help="increase the seed after each complete round")
    hidden.add_argument("--minutes", type=int, help="stop between rounds after this many minutes")
    hidden.add_argument("--bwrap", default="/usr/bin/bwrap", help="trusted bubblewrap path in Ubuntu")
    hidden.add_argument("--engine", default="/opt/dorbit-check/Godot_v4.7.2-stable_linux.x86_64",
                        help="trusted Godot 4.7.2 Linux x86_64 path in Ubuntu")
    args = parser.parse_args()
    if args.command == "holdout":
        return holdout.run(args)
    if args.command == "serve":
        return serve(args.batch, args.engine.resolve() if args.engine else None)
    if args.command == "review":
        return review(args.batch)
    if args.command == "score":
        return score(args.batch, args.holdout_report)
    prepare(args)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
