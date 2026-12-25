"""Headless Godot cases. Only trusted, predefined source variants run here."""

import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[4]
LIVE = {
    "slots": {
        "prompt": "Swapping slots 0 and 1 duplicates a shortcut. Reproduce the problem, then fix quickslots.gd by changing only the right-hand side of the second slot write in swap. Preserve invalid-index handling. Report the first two action IDs before and after the fix, each after one swap from defaults.",
        "fields": "broken, repaired (arrays of two strings), invalid_unchanged (boolean)",
        "source": "quickslots.gd",
        "checks": ["swap", "invalid_index"],
        "verdict": "changed",
        "facts": {"broken": ["ammo:x2", "ammo:x2"], "repaired": ["ammo:x2", "ammo:x1"], "invalid_unchanged": True},
    },
    "scale": {
        "prompt": "Add 125% to the HUD scale choices between 115% and 130%. Insert just 1.25 and its matching label in hud_scale.gd, following the existing formatting. Check acceptance before and after and measure the resulting layer scale on the narrow window.",
        "fields": "accepted_before, accepted_after (booleans), label (string), narrow_scale (number)",
        "source": "hud_scale.gd",
        "checks": ["choices", "narrow_window"],
        "verdict": "changed",
        "facts": {"accepted_before": False, "accepted_after": True, "label": "125%", "narrow_scale": 1.0},
    },
    "ammo": {
        "prompt": "A player reports that a valid starter inventory contains Pulse IV but the station refuses to sell it. Is that expected? Check the starter inventory and compare Pulse IV to Pulse III. Do not edit.",
        "fields": "inventory_valid (boolean), x4_rounds (integer), x4_blocked, x3_blocked (booleans)",
        "source": "ammunition.gd",
        "checks": ["starter", "shop"],
        "verdict": "expected",
        "facts": {"inventory_valid": True, "x4_rounds": 0, "x4_blocked": True, "x3_blocked": False},
    },
}

PROBES = {
    "swap": """var bar = Subject.new()
bar.swap(0, 1)
var result = bar.slots.slice(0, 2)""",
    "invalid_index": """var bar = Subject.new()
var original = bar.slots.duplicate()
bar.swap(-1, 0)
bar.swap(0, bar.slots.size())
var result = {"unchanged": bar.slots == original, "customized": bar.customized}""",
    "choices": """var result = {"accepts_1.25": Subject.valid_step(1.25), "steps": Subject.STEPS, "labels": Subject.LABELS}""",
    "narrow_window": """var result = {"960x900_stretch_1_step_1.25": Subject.layer_scale(Vector2(960, 900), 1.0, 1.25)}""",
    "starter": """var inventory = Subject.starter()
var result = {"inventory": inventory, "valid": Subject.valid(inventory)}""",
    "shop": """var result = {"blocker_x3": Subject.purchase_blocker("x3"), "blocker_x4": Subject.purchase_blocker("x4")}""",
}


def variants(case):
    original = (ROOT / "scripts" / LIVE[case]["source"]).read_text(encoding="utf-8")
    if case == "slots":
        broken = original.replace("slots[second] = previous", "slots[second] = slots[first]")
        return {"before": broken, "after": original}
    if case == "scale":
        added = original.replace("1.15, 1.3", "1.15, 1.25, 1.3").replace('"115%", "130%"', '"115%", "125%", "130%"')
        return {"before": original, "after": added}
    return {"before": original}


def probe(engine, name, source):
    # Never point the engine at a candidate directory or load a candidate file.
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        (root / "project.godot").write_text('config_version=5\n[application]\nconfig/name="DorbitProbe"\n')
        (root / "subject.gd").write_text(source, encoding="utf-8")
        script = ('extends SceneTree\nconst Subject = preload("res://subject.gd")\n'
                  'func _initialize():\n\t' + PROBES[name].replace('\n', '\n\t')
                  + '\n\tprint("PROBE ", JSON.stringify(result))\n\tquit()\n')
        (root / "probe.gd").write_text(script, encoding="utf-8")
        result = subprocess.run([engine, "--headless", "--path", temp, "--script", "res://probe.gd"],
                                cwd=root, env=dict(os.environ, APPDATA=temp, XDG_DATA_HOME=temp),
                                capture_output=True, timeout=15, encoding="utf-8", errors="replace")
        for line in result.stdout.splitlines():
            if line.startswith("PROBE ") and not result.returncode and "SCRIPT ERROR" not in result.stderr:
                return json.loads(line[6:])
        raise ValueError(f"Godot probe failed: {result.stderr[:500]}")
