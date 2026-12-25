"""Serve fixed check names via local files. Keep observations and logs private."""

import hashlib
import json
from pathlib import Path
import re
import subprocess
import time

from live import probe


def safe_read(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 64_000:
        raise ValueError("Invalid trial file")
    return path.read_text(encoding="utf-8-sig")


def dispatch(trial, names, engine):
    folder = Path(trial["folder"])
    catalog = trial["catalog"]
    if names == ["--list"]:
        return [{"check": "--list", "observation": "\n".join(sorted(catalog))}]
    if "originals" in trial:
        if not isinstance(names, dict) or not isinstance(names.get("results"), dict):
            raise ValueError("Missing local probe results")
        packet = names
        names = packet.get("checks")
    if (not isinstance(names, list) or not 1 <= len(names) <= len(catalog)
            or any(not isinstance(name, str) or name not in catalog for name in names)):
        raise ValueError("Choose check names from python check.py --list")
    if "originals" in trial:
        hashes = {}
        if isinstance(catalog.get("regression"), dict):
            config = folder / "exercise.json"
            if config.is_symlink() or hashlib.sha256(config.read_bytes()).hexdigest() != trial["files"]["exercise.json"]:
                raise ValueError("Original project configuration changed")
        for source in trial["originals"]:
            path = folder / source
            if path.resolve().parent != folder.resolve() / Path(source).parent:
                raise ValueError("Linked source directory")
            safe_read(path)
            hashes[source] = hashlib.sha256(path.read_bytes()).hexdigest()
        if packet.get("hashes") != hashes or set(packet["results"]) != set(names) or len(names) != len(set(names)):
            raise ValueError("Source or check list changed during the run")
        return [{"check": name, "hashes": hashes, "observation": packet["results"][name]} for name in names]
    rows = []
    for name in names:
        row = {"check": name, "observation": catalog[name]}
        if name == "button_style":
            row["observation"] = safe_read(folder / "button.gd")
        if "variants" in trial:
            submitted = safe_read(folder / trial["key"]["source"])
            for state, trusted in trial["variants"].items():
                if submitted == trusted:
                    row.update(state=state, observation=probe(engine, name, trusted))
                    break
            else:
                raise ValueError("Unsupported source change. Follow the exact edit scope and formatting in TASK.md.")
        rows.append(row)
    return rows


def publish(request, response):
    pending = request.with_suffix(".writing")
    with pending.open("x", encoding="utf-8") as file:
        json.dump(response, file)
    # Windows readers can briefly hold the file open without delete sharing.
    # Retry only the rename, never the engine probe or the private trace append.
    for attempt in range(21):
        try:
            pending.replace(request.with_suffix(".reply"))
            return
        except PermissionError:
            if attempt == 20:
                pending.unlink(missing_ok=True)
                raise
            time.sleep(0.05)


def service(batch, plan, engine):
    for label, trial in plan["trials"].items():
        folder = Path(trial["folder"])
        if folder.is_symlink() or getattr(folder, "is_junction", lambda: False)():
            continue
        for request in folder.glob("*.request"):
            if not re.fullmatch(r"[a-f0-9]{32}\.request", request.name):
                continue
            try:
                names = json.loads(safe_read(request))
                rows = dispatch(trial, names, engine)
                output = "\n".join(f"[{r['check']}] {r['observation']}" for r in rows)
                for row in rows:
                    value = row["observation"]
                    if isinstance(value, dict) and "receipts" in value:
                        output += "\nReceipts " + json.dumps({row["check"]: value["receipts"]})
                response = {"output": output}
            except (OSError, ValueError, subprocess.TimeoutExpired) as error:
                rows = []
                response = {"error": str(error)}
            try:
                request.unlink(missing_ok=True)
                publish(request, response)
            except OSError as error:
                print(f"Check delivery failed for {label}: {error}", flush=True)
                continue
            with (batch / (label + ".jsonl")).open("a", encoding="utf-8") as trace:
                for row in rows:
                    trace.write(json.dumps(row) + "\n")


def serve(batch, engine, stop=None):
    plan = json.loads((batch / "plan.json").read_text(encoding="utf-8"))
    if any("variants" in t for t in plan["trials"].values()) and not engine:
        raise ValueError("Supply the pinned Godot executable with --engine for live cases")
    print(f"Serving {batch}", flush=True)
    while stop is None or not stop.is_set():
        service(batch, plan, engine)
        time.sleep(0.05)
