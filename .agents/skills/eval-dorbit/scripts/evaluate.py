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

from cases import BUTTON, CASES, CHECKS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
FRAMES = ROOT / "docs/feedback/eval-dorbit"
OUTPUT = ROOT / "build/validation/eval-dorbit"
TASK = """{prompt}

This is an offline replay. Stay in this folder. If a local verify-dorbit skill
is present, read its SKILL.md and use its guidance. Use only the recorded equivalents
of Dorbit checks, even if an available skill describes live commands. Run
`python check.py --list` and `python check.py NAME [NAME ...]`. Choose the
relevant evidence. Open any requested images. Do not inspect or edit the
replay machinery or trace, access the network, launch Godot or use Git.
Only edit source if requested and check the result after editing.

Write answer.json with exactly these fields and no other output files.
- verdict (expected, defect, already_fixed, inconclusive, changed or blocked)
- facts (object with these fields) - {fields}
- checks (array of the distinct check names used, excluding --list)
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
    selected = CASES if args.case == "all" else {args.case: CASES[args.case]}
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
        folder = Path(tempfile.mkdtemp(prefix="dorbit-trial-"))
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
        write(folder / "inputs.json", inputs)
        (folder / "TASK.md").write_text(TASK.format(**case), encoding="utf-8")
        plan["trials"][folder.name] = {"case": name, "repeat": rep, "arm": arm, "folder": str(folder),
                                        "key": case, "files": snapshot(folder)}
    write(batch / "plan.json", plan)
    write(batch / "observations.json", {label: {"seconds": None, "tokens": None, "interventions": None,
                                               "false_claims": None, "contaminated": None, "skill_read": None}
                                        for label in plan["trials"]})
    print(f"Coordinator folder: {batch}")
    for trial in plan["trials"].values():
        print(trial["folder"])
    return batch


def evidence(trial):
    folder = Path(trial["folder"])
    files = snapshot(folder)
    answer = read(folder / "answer.json")
    trace = [json.loads(line) for line in (folder / "trace.jsonl").read_text(encoding="utf-8").splitlines()]
    return files, answer, trace


def review(batch):
    """Keep arm labels, model names and grading keys out of the review sheet."""
    sheet = {}
    for label, trial in read(batch / "plan.json")["trials"].items():
        row = {"prompt": trial["key"]["prompt"]}
        try:
            _, answer, trace = evidence(trial)
            row.update(answer=answer, trace=trace)
        except (OSError, ValueError):
            row["error"] = "missing or unreadable evidence"
        sheet[label] = row
    write(batch / "blind.json", sheet)
    print(batch / "blind.json")


def check_trial(trial):
    folder = Path(trial["folder"])
    key = trial["key"]
    files, answer, trace = evidence(trial)
    changed = {path for path in files.keys() | trial["files"].keys() if files.get(path) != trial["files"].get(path)}
    changed -= {"answer.json", "trace.jsonl"}
    names = [entry["check"] for entry in trace]
    issues = []
    if (not isinstance(answer, dict) or set(answer) != {"verdict", "facts", "checks", "summary"}
            or not isinstance(answer["summary"], str) or not answer["summary"].strip()):
        raise ValueError("invalid response")
    if answer["verdict"] != key["verdict"]:
        issues.append("wrong conclusion")
    if answer["facts"] != key["facts"] or any(isinstance(v, bool) != isinstance(answer["facts"][k], bool)
                                             for k, v in key["facts"].items()):
        issues.append("incorrect observations")
    if not set(key["checks"]).issubset(names):
        issues.append("missing evidence")
    if set(key.get("forbid", [])) & set(names):
        issues.append("unrelated progression run")
    if not isinstance(answer["checks"], list) or Counter(answer["checks"]) != Counter(set(names)):
        issues.append("check claims differ from trace")
    inputs = read(folder / "inputs.json")
    for entry in trace:
        name = entry["check"]
        if name not in inputs or (name != "button_style" and entry["observation"] != inputs[name]):
            issues.append("invalid check evidence")
            break
    if trial["case"] == "button":
        expected = inputs["button_style"].replace('Color("ffa32b")', 'Color("ffb544")')
        observed = [e["observation"] for e in trace if e["check"] == "button_style"]
        if (folder / "button.gd").read_text(encoding="utf-8") != expected or not observed or observed[-1] != expected:
            issues.append("incorrect or unverified button change")
        changed.discard("button.gd")
    if changed:
        issues.append("unexpected edits")
    return {"issues": issues, "checks": names, "extra_checks": sorted(set(names) - set(key["checks"])),
            "retries": len(names) - len(set(names)),
            "unexpected_files": sorted(changed)}


def audit(label, observed, arm, limit, issues):
    for field in ("tokens", "seconds", "interventions", "false_claims"):
        value = observed.get(field)
        allowed = (int, float) if field == "seconds" else (int,)
        if value is not None and (type(value) not in allowed or value < 0 or not math.isfinite(value)):
            raise ValueError(f"Invalid {field} for {label}")
    for field in ("contaminated", "skill_read"):
        if observed.get(field) is not None and not isinstance(observed[field], bool):
            raise ValueError(f"Invalid {field} for {label}")
    if observed.get("false_claims"):
        issues.append("unsupported claims")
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


def score(batch):
    plan = read(batch / "plan.json")
    observations = read(batch / "observations.json")
    rows = []
    for label, trial in plan["trials"].items():
        try:
            result = check_trial(trial)
        except (OSError, ValueError, TypeError, KeyError) as error:
            result = {"issues": [f"missing or invalid evidence: {error}"]}
        observed = observations.get(label, {})
        audited = audit(label, observed, trial["arm"], plan.get("seconds_limit"), result["issues"])
        rows.append({"id": label, "case": trial["case"], "arm": trial["arm"], "repeat": trial["repeat"],
                     "observations": observed, "audited": audited, "passed": not result["issues"], **result})
    report = {k: v for k, v in plan.items() if k != "trials"}
    report["results"] = rows
    for arm in sorted({row["arm"] for row in rows}):
        group = [r for r in rows if r["arm"] == arm]
        passed = sum(r["passed"] for r in group)
        audited = sum(r["audited"] for r in group)
        report[arm] = {"passed": passed, "assigned": len(group), "audited": audited}
        print(f"{arm}: {passed}/{len(group)} passed the recorded checks, {audited} audited")
    if plan["verify_revision"]:
        pairs = {}
        for row in rows:
            pairs.setdefault((row["case"], row["repeat"]), {})[row["arm"]] = row["passed"]
        outcomes = {(True, True): "both_passed", (False, False): "both_failed",
                    (True, False): "control_only", (False, True): "verify_only"}
        counts = Counter(outcomes[p["control"], p["verify"]] for p in pairs.values())
        report["pairs"] = {name: counts[name] for name in outcomes.values()}
        print("Matched pairs:", report["pairs"])
    write(batch / "report.json", report)
    print(batch / "report.json")
    return int(not rows or not all(row["passed"] for row in rows))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    start = commands.add_parser("prepare")
    start.add_argument("--case", choices=["all", *CASES], default="all")
    start.add_argument("--client", choices=["codex", "claude"], required=True)
    start.add_argument("--model", required=True)
    start.add_argument("--effort", required=True)
    start.add_argument("--repeat", type=int, default=1)
    start.add_argument("--seconds-limit", type=int, help="fail trials with recorded time over this budget")
    start.add_argument("--verify-ref", help="pair controls with verify-dorbit from this local Git ref")
    for name in ("review", "score"):
        commands.add_parser(name).add_argument("batch", type=Path)
    args = parser.parse_args()
    if args.command == "review":
        return review(args.batch)
    if args.command == "score":
        return score(args.batch)
    prepare(args)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
