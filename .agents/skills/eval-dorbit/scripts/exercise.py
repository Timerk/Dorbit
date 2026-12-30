"""Candidate-side only. Run the trial's own GDScript in its isolated session."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import uuid

DRIVER = """
func _initialize():
	var output = {}
	for check in OS.get_cmdline_user_args():
		output[check] = call(check, %d)
	print("OBSERVATIONS ", JSON.stringify(output))
	quit()
"""


def run(root, names):
    # Windows TEMP can use an 8.3 alias. Compare canonical paths during cleanup.
    root = root.resolve(strict=True)
    config = json.loads((root / "exercise.json").read_text(encoding="utf-8"))
    if not names or len(set(names)) != len(names) or not set(names) <= set(config["checks"]):
        raise SystemExit("Use python check.py --list and choose distinct check names.")
    default = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64.exe"
    engine = Path(os.environ.get("DORBIT_EVAL_ENGINE", default)).resolve()
    if not engine.is_file():
        raise SystemExit("The session host must provide the pinned Godot via DORBIT_EVAL_ENGINE.")
    sources = {}
    for name in config["sources"]:
        src = root / name
        if (Path(name).anchor or not src.is_relative_to(root) or src.is_symlink()
                or src.resolve().parent != src.parent or src.stat().st_size > 64_000):
            raise SystemExit("Invalid exercise file")
        sources[name] = src.read_bytes()
    hashes = {name: hashlib.sha256(data).hexdigest() for name, data in sources.items()}
    driver = (root / "probes.gd").read_text(encoding="utf-8") + DRIVER % config["n"]
    results = launch(root, engine, sources, driver, names)
    if "regression" in names and "originals" in config:
        # A separate project keeps the edited tree intact. Only the test crosses over.
        if config["originals"].keys() != sources.keys():
            raise SystemExit("Original and working project files differ.")
        original = {k: config["originals"][k].encode() for k in sources}
        original["tests/regression.gd"] = sources["tests/regression.gd"]
        before = launch(root, engine, original, driver, ["regression"])
        if any(type(r.get("regression")) is not bool for r in (before, results)):
            raise SystemExit("The regression must return a boolean on both versions.")
        results["regression"] = dict(original=before["regression"], repaired=results["regression"])
    return {"checks": names, "hashes": hashes, "results": results}


def launch(root, engine, sources, driver, names):
    # Python 3.13+ applies an owner-only ACL to mkdtemp on Windows. The
    # restricted Codex token needs the trial's inherited workspace ACL.
    project = root / ("probe-" + uuid.uuid4().hex)
    project.mkdir()
    try:
        temp = str(project)
        for name, data in sources.items():
            (project / name).parent.mkdir(exist_ok=True)
            (project / name).write_bytes(data)
        (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="DorbitExercise"\n')
        (project / "probe.gd").write_text(driver, encoding="utf-8")
        result = subprocess.run([engine, "--headless", "--path", temp, "--script", "res://probe.gd", "--", *names],
                                cwd=temp, env=dict(os.environ, APPDATA=temp, XDG_DATA_HOME=temp),
                                capture_output=True, timeout=15, encoding="utf-8", errors="replace")
        lines = [line[13:] for line in result.stdout.splitlines() if line.startswith("OBSERVATIONS ")]
        if result.returncode or "SCRIPT ERROR" in result.stderr or len(lines) != 1:
            raise SystemExit(result.stderr[:1500] or "No valid probe response")
        return json.loads(lines[0])
    finally:
        if project.resolve().parent == root and not project.is_symlink():
            shutil.rmtree(project)
