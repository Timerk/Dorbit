"""Portable evidence bookkeeping for a playable visual review. Python 3.9+."""
import argparse
import json
from pathlib import Path
import sys

CORE = ("first-look", "reference", "unseen", "materials", "motion", "integration")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def filled(value):
    return isinstance(value, str) and bool(value.strip())


def read(root, name):
    data = json.loads((root / name).read_text(encoding="utf-8-sig"))
    require(isinstance(data, dict), f"Invalid {name}")
    return data


def write(root, name, data):
    with (root / name).open("x", encoding="utf-8") as file:
        json.dump(data, file, indent=2, ensure_ascii=False)
        file.write("\n")


def findings(review):
    items = review["findings"]
    require(isinstance(items, dict), "findings must map IDs to findings")
    for key, row in items.items():
        require(filled(key) and filled(row["issue"]), "Give each finding an ID and issue")
    return items


def init(args):
    views = list(CORE)
    prior = {}
    if args.previous:
        old = read(args.previous, "plan.json")
        review = read(args.previous, "review.json")
        require(old["build"] == review["build"], "Previous review disagrees with plan")
        require(old["build"] != args.build, "Recheck requires a new revision")
        views.extend(old["views"])
        require(isinstance(old["retest"], dict), "Invalid prior retests")
        prior.update(old["retest"])
        prior.update({key: row["issue"] for key, row in findings(review).items()})
    views.extend(args.view)
    require(all(filled(v) for v in views), "Empty view name")
    views = list(dict.fromkeys(views))
    require(len(views) > len(CORE), "Add at least one asset-specific --view")
    plan = dict(build=args.build, views=views, retest=prior)
    blank = dict(result="pending", note="", evidence=[])
    review = dict(build=args.build, conditions="", playback="unverified",
                  independent=False, reviewer="", verdict="hold", report="",
                  checks={v: blank for v in views},
                  findings={k: dict(issue=v, **blank) for k, v in prior.items()})
    args.run.mkdir(parents=True, exist_ok=False)
    write(args.run, "plan.json", plan)
    write(args.run, "review.json", review)
    print("Pending review:", args.run / "review.json")


def evidence(root, name):
    if not filled(name) or Path(name).anchor or ".." in Path(name).parts:
        return False
    file = (root / name).resolve()
    return (root in file.parents and file.is_file() and file.stat().st_size > 0
            and file not in (root / "plan.json", root / "review.json"))


def check(args):
    root = args.run.resolve()
    plan = read(root, "plan.json")
    review = read(root, "review.json")
    require(plan["build"] == review["build"] == args.build, "Revision mismatch")
    views = plan["views"]
    require(isinstance(views, list) and all(filled(v) for v in views) and set(CORE) < set(views),
            "Invalid view plan")
    checks = review["checks"]
    require(isinstance(checks, dict) and set(views) <= set(checks), "Missing planned views")
    items = findings(review)
    require(isinstance(plan["retest"], dict), "Invalid retest plan")
    for key, issue in plan["retest"].items():
        require(key in items and items[key]["issue"] == issue, f"Missing or changed retest {key}")
    missing = []
    if not filled(review["conditions"]):
        missing.append("record viewing conditions")
    if review["playback"] not in ("normal-speed", "interactive"):
        missing.append("verify normal-speed playback or interactive play")
    if review["independent"] is not True or not filled(review["reviewer"]):
        missing.append("obtain a fresh independent review using the neutral packet")
    elif not evidence(root, review["report"]):
        missing.append("save the independent reviewer's decision report")
    else:
        if review["verdict"] != "approve":
            missing.append("resolve the independent hold and obtain approval on this build")
        # A blind note must survive separately from the later prompted decision.
        report = root / review["report"]
        first = checks["first-look"]["evidence"]
        if not isinstance(first, list) or not any(
                evidence(root, name) and not report.samefile(root / name)
                and (root / name).suffix.lower() in {".md", ".txt", ".json"}
                for name in first):
            missing.append("save the original first-look note separately from the decision")
    for group, records, accepted in (("view", checks, ("pass",)),
                                     ("finding", items, ("resolved", "dismissed"))):
        for key, row in records.items():
            files = row["evidence"]
            if (row["result"] not in accepted or not filled(row["note"])
                    or not isinstance(files, list) or not files
                    or not all(evidence(root, file) for file in files)):
                missing.append(f"{group} {key} needs a supported result")
    if missing:
        print("HOLD\n- " + "\n- ".join(missing))
        return 1
    print("Records complete for", args.build, "— verify the evidence before human playtest.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("init", "check"))
    parser.add_argument("run", type=Path)
    parser.add_argument("--build", required=True)
    parser.add_argument("--view", action="append", default=[])
    parser.add_argument("--previous", type=Path)
    args = parser.parse_args()
    try:
        require(filled(args.build), "Empty build identifier")
        if args.action == "init":
            init(args)
            return 0
        require(not args.view and not args.previous, "Use --view and --previous with init only")
        return check(args)
    except (OSError, KeyError, TypeError, ValueError, RuntimeError) as error:
        print("HOLD —", error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
