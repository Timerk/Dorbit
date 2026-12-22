"""Time a solo pilot's first earned and fitted Tern I on a private offline server."""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
PREFIX = "PROGRESSION "
# A kill ends combat. The interval up to the pickup belongs to collection,
# even though the kill was reported while the pilot was still firing.
PHASE_AFTER = {
    "ready": "outpost", "departed": "search", "target": "approach", "first_shot": "combat", "kill": "pickup",
    "pickup": "search", "returning": "return", "returned": "outpost",
    "destroyed": "rescue", "rescued": "outpost", "bought": "upgrade",
}


def profile_env(profile):
    env = {key: value for key, value in os.environ.items() if not key.startswith("DORBIT_")}
    env.update(APPDATA=str(profile), XDG_DATA_HOME=str(profile), XDG_CONFIG_HOME=str(profile / "config"),
               DORBIT_TEST_PROFILE="isolated")
    return env


def phase_seconds(events):
    phases = {}
    phase = "outpost"
    for current, following in zip(events, events[1:]):
        if current["event"] == "fitted":
            break
        phase = PHASE_AFTER.get(current["event"], phase)
        phases[phase] = round(phases.get(phase, 0) + following["seconds"] - current["seconds"], 3)
    return phases


def summarize(log, exit_code):
    events = []
    failure = None
    for line in log.splitlines():
        if line.startswith(PREFIX):
            try:
                row = json.loads(line[len(PREFIX):])
                if not isinstance(row["event"], str) or not isinstance(row["seconds"], (float, int)):
                    raise ValueError
                if events and row["seconds"] < events[-1]["seconds"]:
                    raise ValueError
                if row["event"] == "failed":
                    failure = failure or row["reason"]
                events.append(row)
            except (ValueError, KeyError, TypeError):
                failure = failure or "Malformed playtest event"
        elif "ERROR:" in line or "Parse Error:" in line:
            failure = failure or line
    if exit_code is None:
        failure = failure or "Process timeout"
    elif exit_code:
        failure = failure or f"Godot exited with {exit_code}"
    names = [e["event"] for e in events]
    if names[:1] != ["ready"] or names[-2:] != ["fitted", "verified"]:
        failure = failure or "Missing fitting or restart evidence"
    result = {"events": events, "failure": failure, "exit_code": exit_code, "phase_seconds": phase_seconds(events)}
    if failure:
        return result
    fitted, verified = events[-2:]
    try:
        if fitted["progress"] != verified["progress"]:
            result["failure"] = "Restored progress differs from fitting"
            return result
        result.update(seconds=fitted["seconds"], kills=fitted["kills"], deaths=fitted["deaths"],
                      balance=fitted["credits"], trips=fitted["trip"],
                      simulation_seconds=round(fitted["physics_frames"] / events[0]["physics_hz"], 3),
                      repairs_cr=sum(e["cost"] for e in events if e["event"] == "repaired"),
                      recovery_cr=sum(e["cost"] for e in events if e["event"] == "destroyed"),
                      sales_cr=sum(e["income"] for e in events if e["event"] == "sold"))
    except (KeyError, TypeError, ZeroDivisionError):
        result["failure"] = "Incomplete playtest metrics"
    return result


def run_pilot(number, directory, engine, seconds):
    log = directory / f"pilot-{number}.log"
    command = [str(engine), "--headless", "--max-fps", "60", "--path", str(ROOT),
               "--script", "res://tests/progression_playthrough.gd", "--", f"--seconds={seconds}"]
    print(f"Pilot {number} log: {log}", flush=True)
    started = time.monotonic()
    try:
        with tempfile.TemporaryDirectory(prefix="dorbit-progression-") as profile, log.open("wb") as stream:
            status = subprocess.run(command, cwd=ROOT, env=profile_env(Path(profile)),
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=seconds + 60).returncode
        result = summarize(log.read_text(encoding="utf-8", errors="replace"), status)
    except subprocess.TimeoutExpired:
        result = summarize(log.read_text(encoding="utf-8", errors="replace"), None)
    except OSError as error:
        result = {"failure": str(error)}
    result.update(pilot=number, log=log.name, process_seconds=round(time.monotonic() - started, 3))
    message = result["failure"] or f'{result["seconds"]:.1f}s, {result["kills"]} kills, {result["balance"]} CR left'
    print(f"Pilot {number}: {message}", flush=True)
    return result


def write_report(path, report, results):
    times = [r["seconds"] for r in results if not r["failure"]]
    report.update(results=sorted(results, key=lambda r: r["pilot"]), verified=len(times),
                  median_seconds=statistics.median(times) if times else None)
    path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--workers", type=int, default=1, help="concurrent isolated pilots")
    parser.add_argument("--seconds", type=int, default=2700, help="per-pilot time limit from first control")
    parser.add_argument("--engine", type=Path, help="Godot executable for an imported checkout")
    args = parser.parse_args()
    if min(args.runs, args.workers, args.seconds) < 1:
        parser.error("runs, workers and seconds must be positive")
    engine = args.engine
    if engine is None:
        # Launch the engine directly so a timeout also stops the game on Windows.
        engine = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64.exe"
    if engine.name.endswith("_console.exe"):
        engine = engine.with_name(engine.name.replace("_console.exe", ".exe"))
    if not engine.is_file() or not (ROOT / ".godot/imported").is_dir():
        parser.error("Run tools/dev.ps1 setup and import first, or specify --engine on an imported checkout")
    directory = ROOT / "build/validation/progression"
    directory.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc)
    output = Path(tempfile.mkdtemp(prefix=now.strftime("%Y%m%d-%H%M%S-"), dir=directory))
    path = output / "report.json"
    report = {
        "started_utc": now.isoformat(),
        "revision": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        "dirty": bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)),
        "platform": platform.platform(), "engine": str(engine.resolve()),
        "policy": "Offline solo, nearest Scout, autopilot, auto fire, collect, sell, repair until affordable",
        "limit_seconds": args.seconds, "workers": args.workers, "runs": args.runs,
    }
    print(f"Report: {path}", flush=True)
    results = []
    write_report(path, report, results)
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        futures = [pool.submit(run_pilot, i + 1, output, engine.resolve(), args.seconds) for i in range(args.runs)]
        for job in as_completed(futures):
            results.append(job.result())
            write_report(path, report, results)
    if report["verified"]:
        print(f'Median time to fit for verified pilots: {report["median_seconds"]:.1f}s')
    print(f'{report["verified"]}/{args.runs} verified. Report: {path}')
    return int(report["verified"] != args.runs)


if __name__ == "__main__":
    raise SystemExit(main())
