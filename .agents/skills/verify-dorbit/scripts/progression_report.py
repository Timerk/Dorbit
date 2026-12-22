"""Check completed Dorbit flights and compare like-for-like progression reports."""

import argparse
import json
from pathlib import Path
from statistics import median
import sys


def pilot_metrics(row):
    events = row["events"]
    if [e["event"] for e in events[-2:]] != ["fitted", "verified"] or events[0]["event"] != "ready":
        raise ValueError("missing start, fitting or reload evidence")
    start, fit, restored = events[0], events[-2], events[-1]
    purchases = [e for e in events if e["event"] == "bought"]
    if len(purchases) != 1 or purchases[0]["cost"] != start["price"] or purchases[0]["item"] != fit["item"]:
        raise ValueError("expected one purchase at the quoted price")
    saved = fit["progress"]
    if saved != restored["progress"] or saved["items"][fit["item"]] != {
        "model": "laser", "ship": saved["ship"], "slot": "laser2"
    }:
        raise ValueError("fitting or restored progress mismatch")

    # Reconcile the complete journey, including rewards and fees across rescues.
    income = remaining = kills = 0
    for event in events:
        if event["event"] == "kill":
            kills += 1
            if event["kills"] != kills:
                raise ValueError(f'nonsequential kill reward at {event["seconds"]}s')
        if "income" in event or "cost" in event:
            income += event.get("income", 0)
            remaining += event.get("income", 0) - event.get("cost", 0)
            if event["credits"] != remaining:
                raise ValueError(f'wallet mismatch at {event["event"]} ({event["seconds"]}s)')
    if not kills or kills != row["kills"]:
        raise ValueError("missing or duplicate kill rewards")
    if start["credits"] != 0 or remaining != saved["credits"] or remaining != row["balance"]:
        raise ValueError("recorded earnings and costs do not reconcile with the wallet")
    metrics = {k: row[k] for k in ("seconds", "simulation_seconds", "kills", "deaths",
                                   "sales_cr", "repairs_cr", "recovery_cr")}
    metrics.update(earned_cr=income, price_cr=start["price"], balance_cr=remaining)
    for phase in ("approach", "combat", "pickup", "return"):
        metrics[phase + "_seconds"] = row["phase_seconds"][phase]
    return metrics


def summarize(report, runs):
    results = report["results"]
    for row in results:
        if row["failure"] or row["exit_code"] != 0:
            raise ValueError(f'pilot {row["pilot"]} failed ({row["log"]}): {row["failure"] or row["exit_code"]}')
    if (runs < 1 or report["runs"] != runs or report["verified"] != runs or len(results) != runs
            or {r["pilot"] for r in results} != set(range(1, runs + 1))):
        raise ValueError(f'expected {runs} complete pilots, found {report["verified"]} verified')
    pilots = []
    for row in results:
        try:
            pilots.append(pilot_metrics(row))
        except (ValueError, KeyError) as error:
            raise ValueError(f'pilot {row["pilot"]} ({row["log"]}): {error}') from error
    times = [p["seconds"] for p in pilots]
    settings = {k: report[k] for k in ("policy", "platform", "workers", "limit_seconds")}
    for key in ("engine", "physics_hz"):
        values = {row["events"][0][key] for row in results}
        if len(values) != 1:
            raise ValueError(f"inconsistent {key} across pilots")
        settings[key] = values.pop()
    return {
        "revision": report["revision"], "dirty": report["dirty"], "started_utc": report["started_utc"],
        "settings": settings, "verified": runs, "seconds_range": [min(times), max(times)],
        "deaths_total": sum(p["deaths"] for p in pilots),
        "medians": {key: median(p[key] for p in pilots) for key in pilots[0]},
    }


def compare(current, baseline):
    if current["started_utc"] == baseline["started_utc"]:
        raise ValueError("same run supplied twice")
    if current["settings"] != baseline["settings"]:
        raise ValueError("different route, platform, engine, physics rate, workers or time limit")
    return {
        "deaths_total": current["deaths_total"] - baseline["deaths_total"],
        "medians": {k: round(v - baseline["medians"][k], 3) for k, v in current["medians"].items()},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path)
    parser.add_argument("--runs", type=int, required=True)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    errors = (OSError, KeyError, TypeError, ValueError)
    try:
        current = summarize(json.loads(args.current.read_text(encoding="utf-8")), args.runs)
    except errors as error:
        sys.exit(f"Progression unverified ({args.current}): {error}")
    output = {"current": current}
    if args.baseline:
        try:
            baseline = summarize(json.loads(args.baseline.read_text(encoding="utf-8")), args.runs)
            output["current_minus_baseline"] = compare(current, baseline)
            output["baseline"] = baseline
        except errors as error:
            output["comparison_unavailable"] = str(error)
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    main()
