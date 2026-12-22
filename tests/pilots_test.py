"""Operator provisioning must preserve progression and reject corrupt equipment."""

import json
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import pilots


def resolve_engine(root):
    override = os.environ.get("DORBIT_TEST_GODOT")
    if override:
        return override
    if sys.platform != "win32":
        return root / ".tools/godot-linux/Godot_v4.7.2-stable_linux.x86_64"
    directory = (root / ".tools/godot" if os.environ.get("GITHUB_ACTIONS") == "true"
                 else Path(os.environ["LOCALAPPDATA"]) / "Programs/Godot/4.7.2-stable")
    return directory / "Godot_v4.7.2-stable_win64_console.exe"


class SchemaParityTest(unittest.TestCase):
    maxDiff = None

    def test_story_requirements_match_runtime(self):
        source = (Path(__file__).resolve().parents[1] / "scripts/story.gd").read_text(encoding="utf-8")
        steps = source.split("const STEPS:", 1)[1].split("\n]", 1)[0]
        self.assertEqual(pilots.STORY_REQUIRED, tuple(map(int, re.findall(r'"required":\s*(\d+)', steps))))

    def test_windows_engine_selection(self):
        root = Path("worktree")
        console = "Godot_v4.7.2-stable_win64_console.exe"
        with patch.object(sys, "platform", "win32"), patch.dict(os.environ, {"LOCALAPPDATA": "local"}, clear=True):
            self.assertEqual(resolve_engine(root), Path("local/Programs/Godot/4.7.2-stable") / console)
            os.environ["GITHUB_ACTIONS"] = "true"
            self.assertEqual(resolve_engine(root), root / ".tools/godot" / console)
            os.environ["DORBIT_TEST_GODOT"] = "custom"
            self.assertEqual(resolve_engine(root), "custom")

    def test_runtime_catalog_matches_provisioning(self):
        """Run after Godot import; never silently skip the drift guard.

        check-game.py supplies its engine, or use DORBIT_TEST_GODOT for a
        standalone unittest run with a custom engine.
        """
        root = Path(__file__).resolve().parents[1]
        engine = resolve_engine(root)
        # Godot test scripts refuse the real profile, so give this one its own.
        with tempfile.TemporaryDirectory() as profile:
            environment = dict(os.environ, APPDATA=profile, XDG_DATA_HOME=profile, DORBIT_TEST_PROFILE="isolated")
            result = subprocess.run(
                [engine, "--headless", "--path", str(root), "--script", "res://tests/provisioning_schema.gd"],
                capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60, env=environment)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertNotIn("ERROR:", output, output)
        marker = "PROVISIONING_SCHEMA:"
        exports = [line[len(marker):] for line in result.stdout.splitlines() if line.startswith(marker)]
        self.assertEqual(len(exports), 1, output)
        runtime = json.loads(exports[0])
        models = {}
        for kind, ids in [("laser", pilots.LASER_MODELS), ("launcher", pilots.LAUNCHER_MODELS),
                          ("generator", pilots.GENERATOR_MODELS), ("extra", pilots.EXTRA_FAMILIES)]:
            for model in ids:
                self.assertNotIn(model, models, f"Model belongs to multiple kinds: {model}")
                models[model] = {"kind": kind, "family": pilots.EXTRA_FAMILIES.get(model, "")}
        self.assertEqual(models, runtime["models"], "Equipment kind/family drift in tools/pilots.py")
        self.assertEqual(pilots.starter_ammo(), runtime["starter_ammo"], "Starter ammunition drift")
        self.assertEqual(set(pilots.starter_ammo()), set(runtime["laser_ammo"] + runtime["rocket_ammo"]))
        legacy = {kind: 0 for kind in runtime["laser_ammo"]}
        self.assertTrue(pilots.valid_ammo(legacy, legacy=True), "Legacy laser ammunition types drifted")


class ProvisioningTest(unittest.TestCase):
    @staticmethod
    def journal_fixture(root):
        metadata = {"id": "a" * 32, "sequence": 0}
        record = {"verifier": "b" * 64, "credits": 2345, "equipment": pilots.starter_equipment(),
                  "ammo": pilots.starter_ammo(), "cargo": {"starter": {"seprom": 3}},
                  "contracts": {}, "boosts": {"starter": {}}, "premium": False,
                  "skylab": pilots.starter_skylab(100)}
        data = {"version": 8, "combat_journal": metadata, "pilots": {"test": record}}
        path = root / "pilots.json"
        path.write_text(json.dumps(data))
        journal = root / "pilots.json.combat"
        ammo = record["ammo"] | {"x1": 9996, "r-310": 99}
        boosts = {"starter": {"lasers": {"resource": "seprom", "remaining": 7},
                              "shields": {"resource": "duranium", "remaining": 12.25}}}
        body = json.dumps({"sequence": 1, "ammo": {"test": ammo}, "boosts": {"test": boosts}}, separators=(",", ":"))
        journal.write_text(json.dumps(metadata) + "\n" + json.dumps([body, hashlib.sha256(body.encode()).hexdigest()]) + "\n")
        return path, journal, ammo, boosts

    def test_journal_rotation_checkpoint_and_new_pilot_preserve_debits(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path, journal, ammo, boosts = self.journal_fixture(root)
            data = json.loads(path.read_text())
            equipment = data["pilots"]["test"]["equipment"]
            equipment["story"] = {"step": 45, "progress": 2}
            equipment["expedition"] = {"signals": 65535, "archive": 0xF00F, "intel": 8,
                                       "routes": [2, 0, 0, 4], "repairs": [0, 1, 0, 3]}
            equipment["items"]["starter-engine"].update(level=10, specialization="Sprint")
            equipment["items"]["spare"] = {"model": "fs-01", "ship": "", "slot": "",
                                            "level": 1, "specialization": "Recovery"}
            path.write_text(json.dumps(data))
            expected = data["pilots"]["test"] | {"ammo": ammo, "boosts": boosts}
            for pilot, args in [("test", ["--rotate", "--premium", "on"]), ("new", [])]:
                result = subprocess.run([sys.executable, pilots.__file__, str(root), pilot,
                                         str(root / f"{pilot}.json"), *args], capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                saved = json.loads(path.read_text())
                expected.update(verifier=saved["pilots"]["test"]["verifier"], premium=True)
                self.assertEqual(saved["pilots"]["test"], expected)
                self.assertEqual(saved["combat_journal"]["sequence"], 1)
                self.assertEqual(journal.read_text().count("\n"), 1)
                self.assertEqual(json.loads(journal.read_text()), saved["combat_journal"])
                backup = json.loads((root / "pilots.json.bak").read_text())
                self.assertEqual(backup["pilots"]["test"]["equipment"], equipment)
                self.assertEqual(backup["pilots"]["test"]["ammo"], ammo)
                self.assertEqual(backup["pilots"]["test"]["boosts"], boosts)
            self.assertTrue(pilots.valid_skylab(saved["pilots"]["new"]["skylab"], saved["pilots"]["new"]["equipment"]))

    def test_story_progress(self):
        for step, required in enumerate(pilots.STORY_REQUIRED):
            with self.subTest(step=step):
                self.assertTrue(pilots.valid_story({"step": step, "progress": required - 1}))
                self.assertFalse(pilots.valid_story({"step": step, "progress": required}))
        self.assertTrue(pilots.valid_story({"step": 46.0, "progress": 0.0}))
        for channel in ("private", "public"):
            self.assertTrue(pilots.valid_story({"step": 64, "progress": 0, "channel": channel}))
            self.assertFalse(pilots.valid_story({"step": 63, "progress": 0, "channel": channel}))
        for step, progress in [(64, 0), (65, 0), (-1, 0), (False, 0), (3.5, 0), (3, True), (3, 0.5)]:
            self.assertFalse(pilots.valid_story({"step": step, "progress": progress}))

    def test_side_quests(self):
        state = {"tracked": 2, "steps": [2, 5, 1], "endings": [2, 0, 0]}
        equipment = pilots.starter_equipment()
        equipment["side_quests"] = state
        self.assertTrue(pilots.valid_equipment(equipment))
        for change in ({"tracked": 0}, {"tracked": -2}, {"steps": [1, 0, 1]},
                       {"steps": [2, 6, 1]}, {"steps": [2, 0, True]}, {"endings": [2, 3, 0]},
                       {"endings": []}, {"extra": 0}):
            with self.subTest(change=change):
                equipment["side_quests"] = state | change
                self.assertFalse(pilots.valid_equipment(equipment))

    def test_expedition(self):
        state = {"signals": 255.0, "archive": 241.0, "intel": 5.0,
                 "routes": [0, 2_000_000_000, 0, 0], "repairs": [1.0, 0, 0, 0]}
        equipment = pilots.starter_equipment()
        equipment["expedition"] = state
        self.assertTrue(pilots.valid_equipment(equipment))
        equipment["expedition"] = state | {"memories": 15}
        self.assertTrue(pilots.valid_equipment(equipment))
        self.assertTrue(pilots.valid_expedition(state | {"memories": 31, "intel": 20, "signals": 1048575,
            "archive": 1048575, "routes": [0, 0, 0, 0, 3], "repairs": [0] * 5}))
        for change in ({"memories": 32}, {"memories": True}, {"signals": 65536}, {"signals": 240}, {"archive": -1}, {"intel": 6},
                       {"routes": [1, 0, 0, 0]}, {"routes": [0, 0, 0]}, {"repairs": [0, 0, 0, True]},
                       {"repairs": [0, 0, 0, 2_000_000_001]}, {"repairs": None}, {"extra": 0}):
            with self.subTest(change=change):
                equipment["expedition"] = state | change
                self.assertFalse(pilots.valid_equipment(equipment))

    def test_engineering(self):
        equipment = pilots.starter_equipment()
        for model, paths in [("lf-4", ("Power", "Hunter")), ("shield", ("Capacity", "Recovery")),
                             ("g3n-1010", ("Cruise", "Sprint")), ("hst-1", ()), ("ammo-cpu", ())]:
            item = {"model": model, "ship": "", "slot": "", "level": 10.0}
            equipment["items"]["spare"] = item
            for path in ("Power", "Hunter", "Capacity", "Recovery", "Cruise", "Sprint", None, []):
                item["specialization"] = path
                self.assertEqual(pilots.valid_equipment(equipment), path in paths, (model, path))
        item = equipment["items"]["starter-laser"]
        del equipment["items"]["spare"]
        item["level"] = 1
        self.assertFalse(pilots.valid_equipment(equipment))
        del item["level"]
        item["specialization"] = "Power"
        self.assertFalse(pilots.valid_equipment(equipment))
        for level in (0, 11, 1.5, True, "2"):
            item["level"] = level
            self.assertFalse(pilots.valid_equipment(equipment))

    def test_gate_save_edits(self):
        flat = {"parts": 23, "signal": "active", "progress": 7}
        current = {"vashar": flat, "korrath": {"parts": 19, "signal": "active", "progress": 9}}
        for first_edit in ("rotate", "add"):
            with self.subTest(first_edit=first_edit), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path, _, _, _ = self.journal_fixture(root)
                data = json.loads(path.read_text())
                records = data["pilots"]
                for pilot in ("current", "empty", "absent"):
                    records[pilot] = json.loads(json.dumps(records["test"]))
                records["test"]["equipment"]["gates"] = flat
                records["current"]["equipment"]["gates"] = current
                records["empty"]["equipment"]["gates"] = {}
                path.write_text(json.dumps(data))
                expected = {pilot: rec["equipment"].copy() for pilot, rec in records.items()}
                expected["test"]["gates"] = {"vashar": flat}
                for index, edit in enumerate((first_edit, "rotate")):
                    pilot, flags = ("test", ["--rotate"]) if edit == "rotate" else ("new", [])
                    result = subprocess.run([sys.executable, pilots.__file__, str(root), pilot,
                                             str(root / f"credential-{index}.json"), *flags], capture_output=True)
                    self.assertEqual(result.returncode, 0, result.stderr.decode())
                    saved = json.loads(path.read_text())["pilots"]
                    for pilot, equipment in expected.items():
                        self.assertEqual(saved[pilot]["equipment"], equipment)

    def test_corrupt_gate_save_preserved(self):
        flat = {"parts": 23, "signal": "active", "progress": 7}
        for invalid in (None, flat | {"korrath": flat}, {"parts": 12}, flat | {"progress": 8},
                        flat | {"parts": True}, {"unknown": flat}, {"korrath": None}):
            with self.subTest(invalid=invalid), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path, _, _, _ = self.journal_fixture(root)
                data = json.loads(path.read_text())
                data["pilots"]["test"]["equipment"]["gates"] = invalid
                path.write_text(json.dumps(data))
                before = {p.name: p.read_bytes() for p in root.iterdir()}
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "new",
                                         str(root / "new.json")], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual({p.name: p.read_bytes() for p in root.iterdir()}, before)

    def test_rollback_float_gate_counters_rotate_and_normalize(self):
        # A rollback build that preserves unknown fields may write whole gate
        # counters as floats. The server accepts them, so provisioning must too.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path, _, _, _ = self.journal_fixture(root)
            data = json.loads(path.read_text())
            data["pilots"]["test"]["equipment"]["gates"] = {"parts": 20, "signal": "active", "progress": 7}
            path.write_text(json.dumps(data).replace('"parts": 20', '"parts": 20.0').replace('"progress": 7}', '"progress": 7.0}'))
            self.assertIn('"progress": 7.0', path.read_text())
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            # The flat single-gate record also migrates to the Vashar key.
            gates = json.loads(path.read_text())["pilots"]["test"]["equipment"]["gates"]
            self.assertEqual(gates, {"vashar": {"parts": 20, "signal": "active", "progress": 7}})
            self.assertIs(type(gates["vashar"]["parts"]), int)
            self.assertIs(type(gates["vashar"]["progress"]), int)
        self.assertTrue(pilots.valid_gates({"korrath": {"parts": 24.0, "signal": "active", "progress": 9.0}}))
        for bad in (7.5, float("inf"), float("nan"), True, "7", 8.0):
            self.assertFalse(pilots.valid_gates({"parts": 20, "signal": "active", "progress": bad}), bad)

    def test_checkpointed_journal_does_not_reverse_purchase(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path, journal, ammo, _ = self.journal_fixture(root)
            data = json.loads(path.read_text())
            data["combat_journal"]["sequence"] = 1
            data["pilots"]["test"]["ammo"] = ammo | {"x1": 10096}
            path.write_text(json.dumps(data))
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertEqual(json.loads(path.read_text())["pilots"]["test"]["ammo"]["x1"], 10096)

    def test_bad_journals_and_interrupted_checkpoint_preserve_files(self):
        for case in ("missing", "truncated", "checksum", "sequence", "identity", "ammo", "boosts", "metadata", "temporary", "legacy"):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path, journal, _, _ = self.journal_fixture(root)
                lines = journal.read_text().splitlines()
                if case == "missing": journal.unlink()
                elif case == "truncated": journal.write_text(journal.read_text().rstrip("\n"))
                elif case in ("checksum", "sequence", "ammo", "boosts"):
                    entry = json.loads(lines[1])
                    body = json.loads(entry[0])
                    if case == "sequence": body["sequence"] = 2
                    elif case == "ammo": body["ammo"]["test"]["x1"] = -1
                    elif case == "boosts": body["boosts"]["test"]["starter"]["lasers"]["remaining"] = 1.5
                    entry[0] = json.dumps(body)
                    entry[1] = "0" * 64 if case == "checksum" else hashlib.sha256(entry[0].encode()).hexdigest()
                    journal.write_text(lines[0] + "\n" + json.dumps(entry) + "\n")
                elif case == "identity": journal.write_text(lines[0].replace("a" * 32, "c" * 32) + "\n" + lines[1] + "\n")
                elif case in ("metadata", "legacy"):
                    data = json.loads(path.read_text())
                    if case == "metadata": data["combat_journal"]["sequence"] = True
                    else: data["version"] = 7
                    path.write_text(json.dumps(data))
                elif case == "temporary": (root / "pilots.json.combat.tmp").write_text("interrupted")
                before = {item.name: item.read_bytes() for item in root.iterdir()}
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual({item.name: item.read_bytes() for item in root.iterdir()}, before)

    def test_legacy_industry_currency_rotation_preserves_jobs_and_robots(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            lab = pilots.starter_skylab(100)
            for robots in lab["robots"].values():
                robots["uridium"] = robots.pop("advanced")
            lab["robots"]["prometiumCollector"]["uridium"] = 7
            lab["robots"]["prometiumCollector"]["active"] = [
                {"kind": "uridium", "startedAt": 100, "expiresAt": 172900}]
            record = {"verifier": "a" * 64, "credits": 2345, "uridium": 70,
                      "equipment": pilots.starter_equipment(), "ammo": {"x1": 12, "x2": 23, "x3": 34, "x4": 4},
                      "cargo": {"starter": {"xenomit": 3}}, "contracts": {}, "premium": False, "skylab": lab}
            original = {"version": 5, "pilots": {"test": record}}
            path = root / "pilots.json"
            path.write_text(json.dumps(original))
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            saved = json.loads(path.read_text())
            self.assertEqual(saved["version"], 7)
            self.assertEqual(saved["pilots"]["test"]["credits"], 9345)
            self.assertNotIn("uridium", saved["pilots"]["test"])
            self.assertEqual(saved["pilots"]["test"]["ammo"], pilots.starter_ammo() | record["ammo"])
            robots = saved["pilots"]["test"]["skylab"]["robots"]["prometiumCollector"]
            self.assertEqual(robots["advanced"], 7)
            self.assertEqual(robots["active"], [{"kind": "advanced", "startedAt": 100, "expiresAt": 172900}])
            self.assertEqual(json.loads(path.with_name("pilots.json.bak").read_text()), original)
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential-2.json"), "--rotate"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertEqual(json.loads(path.read_text())["pilots"]["test"]["credits"], 9345)

    def test_legacy_currency_conversion_overflow_preserves_file(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            lab = pilots.starter_skylab(100)
            for robots in lab["robots"].values():
                robots["uridium"] = robots.pop("advanced")
            record = {"verifier": "a" * 64, "credits": 1_999_999_950, "uridium": 1,
                      "equipment": pilots.starter_equipment(), "ammo": pilots.starter_ammo(),
                      "cargo": {"starter": {}}, "contracts": {}, "premium": False, "skylab": lab}
            original = json.dumps({"version": 5, "pilots": {"test": record}})
            path = root / "pilots.json"
            path.write_text(original)
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(path.read_text(), original)
            self.assertFalse((root / "credential.json").exists())

    def test_skylab_rotation_benefits_and_new_pilot(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            lab = pilots.starter_skylab(100)
            lab["carry"]["xeno"] = 1.75
            lab["shipment"] = {"id": "shipment-1", "recipientId": "starter",
                               "manifest": {"promerium": 3}, "dispatchedAt": 100,
                               "arrivesAt": 160, "delivered": False}
            lab["robots"]["prometiumCollector"]["active"] = [
                {"kind": "credit", "startedAt": 100, "expiresAt": 172900}]
            record = {"verifier": "a" * 64, "credits": 2345,
                      "equipment": pilots.starter_equipment(),
                      "cargo": {"starter": {"xenomit": 500}},
                      "ammo": {"x1": 4321, "x2": 45, "x3": 123, "x4": 7}, "premium": False, "skylab": lab,
                      "contracts": {}, "boosts": {"starter": {}}}
            path = root / "pilots.json"
            original = {"version": 6, "pilots": {"test": record}}
            path.write_text(json.dumps(original))
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate",
                                     "--premium", "on"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            saved = json.loads(path.read_text())
            expected = record | {"premium": True, "ammo": pilots.starter_ammo() | record["ammo"],
                                 "verifier": saved["pilots"]["test"]["verifier"]}
            self.assertEqual(saved["pilots"]["test"], expected)
            self.assertEqual(json.loads(path.with_name("pilots.json.bak").read_text()), original)
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "new",
                                     str(root / "new.json")], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            added = json.loads(path.read_text())
            self.assertEqual(added["pilots"]["test"], expected)
            self.assertTrue(pilots.valid_skylab(added["pilots"]["new"]["skylab"], added["pilots"]["new"]["equipment"]))
            self.assertNotIn("uridium", added["pilots"]["new"])

    def test_corrupt_skylab_preserved(self):
        for field, value in [("carry", {"xeno": float("nan")}), ("modules", {}),
                             ("shipment", {"manifest": {"xenomit": -1}})]:
            with self.subTest(field=field), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                lab = pilots.starter_skylab(100)
                lab[field] = value
                path = root / "pilots.json"
                original = json.dumps({"version": 6, "pilots": {"test": {
                    "verifier": "a" * 64, "credits": 1, "equipment": pilots.starter_equipment(),
                    "ammo": pilots.starter_ammo(), "cargo": {"starter": {}}, "premium": False, "skylab": lab}}})
                path.write_text(original)
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(path.read_text(), original)
                self.assertFalse((root / "credential.json").exists())

    def test_ship_catalog_and_rotation(self):
        equipment = pilots.starter_equipment()
        for model, info in pilots.SHIP_MODELS.items():
            equipment["ships"][model] = model
            equipment["items"][model + "-laser"] = {
                "model": "laser", "ship": model, "slot": f'laser{info["lasers"]}'}
            equipment["items"][model + "-engine"] = {
                "model": "engine", "ship": model, "slot": f'generator{info["generators"]}'}
        equipment["active_ship"] = "goliath"
        cargo = {ship: {"prometium": pilots.ship_info(model)["cargo"]}
                 for ship, model in equipment["ships"].items()}
        self.assertTrue(pilots.valid_equipment(equipment))
        self.assertTrue(pilots.valid_cargo(cargo, equipment))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            record = {"verifier": "a" * 64, "credits": 2345, "equipment": equipment, "cargo": cargo}
            path = root / "pilots.json"
            path.write_text(json.dumps({"version": 3, "pilots": {"test": record}}))
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            saved = json.loads(path.read_text())["pilots"]["test"]
            self.assertEqual(saved["equipment"], equipment)
            self.assertEqual(saved["cargo"], cargo)
        for model, info in pilots.SHIP_MODELS.items():
            candidate = json.loads(json.dumps(equipment))
            candidate["items"][model + "-laser"]["slot"] = f'laser{info["lasers"] + 1}'
            self.assertFalse(pilots.valid_equipment(candidate))
            candidate = json.loads(json.dumps(cargo))
            candidate[model]["prometium"] = 2 * info["cargo"] + 1
            self.assertFalse(pilots.valid_cargo(candidate, equipment))

    def test_reference_models(self):
        for model in pilots.LASER_MODELS | pilots.GENERATOR_MODELS | pilots.LAUNCHER_MODELS:
            with self.subTest(model=model):
                equipment = pilots.starter_equipment()
                equipment["items"]["reference"] = {"model": model, "ship": "", "slot": ""}
                self.assertTrue(pilots.valid_equipment(equipment))
                item = equipment["items"]["reference"]
                item.update(ship="starter", slot="launcher1" if model in pilots.LAUNCHER_MODELS else ("laser2" if model in pilots.LASER_MODELS else "generator3"))
                self.assertTrue(pilots.valid_equipment(equipment))
                item["slot"] = "generator3" if model in pilots.LASER_MODELS else "laser2"
                self.assertFalse(pilots.valid_equipment(equipment))

    def test_expanded_slots(self):
        equipment = pilots.starter_equipment()
        equipment["items"]["starter-laser"]["slot"] = "laser4"
        equipment["items"]["starter-shield"]["slot"] = "generator6"
        self.assertTrue(pilots.valid_equipment(equipment))
        for model, slot in [("laser", "laser5"), ("shield", "generator7"), ("engine", "extra1")]:
            with self.subTest(slot=slot):
                candidate = pilots.starter_equipment()
                candidate["items"][f"starter-{model}"]["slot"] = slot
                self.assertFalse(pilots.valid_equipment(candidate))

    def test_extra_fitting_and_cargo(self):
        equipment = pilots.starter_equipment()
        for model, slot in [("slot-cpu-1", "extra1"), ("rep-1", "extra2"),
                            ("cargo-expander", "extra3"), ("ammo-cpu", "extra4")]:
            equipment["items"][model] = {"model": model, "ship": "starter", "slot": slot}
        equipment["items"]["ammo-cpu"].update(enabled=True, ammo_type="x2")
        self.assertTrue(pilots.valid_equipment(equipment))
        self.assertTrue(pilots.valid_cargo({"starter": {"prometium": 800}}, equipment))
        self.assertTrue(pilots.valid_cargo({"starter": {"prometium": 1600}}, equipment))
        self.assertFalse(pilots.valid_cargo({"starter": {"prometium": 1601}}, equipment))
        lab = pilots.starter_skylab(100)
        lab["shipment"] = {"id": "shipment-1", "recipientId": "starter",
                           "manifest": {"prometium": 800}, "dispatchedAt": 100,
                           "arrivesAt": 900, "delivered": False}
        self.assertTrue(pilots.valid_skylab(lab, equipment))
        lab["shipment"]["manifest"]["prometium"] = 801
        self.assertFalse(pilots.valid_skylab(lab, equipment))
        # Cargo Compression research expands holds and shipments by whole percentages.
        equipment["research"] = {"points": 0, "skills": {"cargo_compression": 5}, "resets": 0}
        self.assertTrue(pilots.valid_equipment(equipment))
        self.assertTrue(pilots.valid_cargo({"starter": {"prometium": 2000}}, equipment))
        self.assertFalse(pilots.valid_cargo({"starter": {"prometium": 2001}}, equipment))
        self.assertTrue(pilots.valid_skylab(lab, equipment))
        equipment["research"]["skills"]["cargo_compression"] = 6
        self.assertFalse(pilots.valid_equipment(equipment))
        del equipment["research"]
        # Story progress is optional and bounded to the current campaign.
        equipment["story"] = {"step": 3, "progress": 1}
        self.assertTrue(pilots.valid_equipment(equipment))
        equipment["story"] = {"step": 16, "progress": 0}
        self.assertTrue(pilots.valid_equipment(equipment))
        equipment["story"] = {"step": 65, "progress": 0}
        self.assertFalse(pilots.valid_equipment(equipment))
        del equipment["story"]
        # Galaxy gate parts are optional; signal progress exists only while active.
        equipment["gates"] = {"vashar": {"parts": 20, "signal": "active", "progress": 7},
                              "korrath": {"parts": 3, "signal": "active", "progress": 9},
                              "sylith": {"parts": 5, "signal": "active", "progress": 11}}
        self.assertTrue(pilots.valid_equipment(equipment))
        equipment["gates"] = {"vashar": {"parts": 20, "signal": "done", "progress": 1}}
        self.assertFalse(pilots.valid_equipment(equipment))
        equipment["gates"] = {"sylith": {"parts": 5, "signal": "active", "progress": 12}}
        self.assertFalse(pilots.valid_equipment(equipment))
        equipment["gates"] = {"unknown": {"parts": 1, "signal": "available", "progress": 0}}
        self.assertFalse(pilots.valid_equipment(equipment))
        del equipment["gates"]
        equipment["items"]["ammo-cpu"]["ammo_type"] = "x4"
        self.assertFalse(pilots.valid_equipment(equipment))
        equipment["items"]["ammo-cpu"]["ammo_type"] = "x2"
        equipment["items"]["cargo-expander"]["model"] = "rep-2"
        self.assertFalse(pilots.valid_equipment(equipment))
        equipment["items"]["cargo-expander"]["model"] = "cargo-expander"
        equipment["items"]["slot-cpu-1"]["slot"] = "extra3"
        equipment["items"]["cargo-expander"]["slot"] = "extra1"
        self.assertFalse(pilots.valid_equipment(equipment))

    def test_rotation_and_migration(self):
        for version, layout in ((1, "legacy"), (2, "legacy"), (3, "legacy"), (4, "ammo"), (4, "boosts"), (4, "both"), (5, "both"), (6, "both")):
            with self.subTest(version=version, layout=layout), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                record = {"verifier": "a" * 64, "credits": 2345,
                          "contract": {"id": "test", "progress": 2}}
                if version >= 2:
                    record["equipment"] = pilots.starter_equipment()
                    record["equipment"]["items"]["starter-laser"].update(ship="", slot="")
                    for model in pilots.LASER_MODELS | pilots.GENERATOR_MODELS:
                        record["equipment"]["items"][model] = {"model": model, "ship": "", "slot": ""}
                if version >= 3:
                    record["cargo"] = {"starter": {"seprom": 2}}
                if layout in ("ammo", "both"):
                    record["ammo"] = {"x1": 4321, "x2": 45, "x3": 123, "x4": 7}
                    if version == 6:
                        record["ammo"] = pilots.starter_ammo() | record["ammo"] | {"r-310": 12, "hstrm-01": 8}
                if layout in ("boosts", "both"):
                    record["boosts"] = {"starter": {"lasers": {"resource": "seprom", "remaining": 7},
                                                      "shields": {"resource": "duranium", "remaining": 600.25}}}
                path = root / "pilots.json"
                path.write_text(json.dumps({"version": version, "pilots": {"test": record}}))
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                saved = json.loads(path.read_text())
                self.assertEqual(saved["version"], 6)
                expected = record | {"equipment": record.get("equipment", pilots.starter_equipment()),
                                     "cargo": record.get("cargo", {"starter": {}}),
                                     "ammo": pilots.starter_ammo() | record.get("ammo", {}),
                                     "boosts": record.get("boosts", {"starter": {}})}
                expected["verifier"] = saved["pilots"]["test"]["verifier"]
                self.assertEqual(saved["pilots"]["test"], expected)

    def test_invalid_ammo_preserved(self):
        for ammo in ({}, pilots.starter_ammo() | {"x1": -1}, pilots.starter_ammo() | {"x2": 1.5},
                     pilots.starter_ammo() | {"x4": True}, pilots.starter_ammo() | {"x3": 2_000_000_001},
                     pilots.starter_ammo() | {"unknown": 1}):
            with self.subTest(ammo=ammo), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path = root / "pilots.json"
                original = json.dumps({"version": 4, "pilots": {"test": {
                    "verifier": "a" * 64, "credits": 1, "equipment": pilots.starter_equipment(),
                    "cargo": {"starter": {}}, "ammo": ammo}}})
                path.write_text(original)
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(path.read_text(), original)
                self.assertFalse((root / "credential.json").exists())

    def test_invalid_equipment_preserved(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            equipment = pilots.starter_equipment()
            equipment["items"]["starter-engine"]["slot"] = "generator1"
            path = root / "pilots.json"
            original = json.dumps({"version": 2, "pilots": {"test": {
                "verifier": "a" * 64, "credits": 1, "equipment": equipment}}})
            path.write_text(original)
            result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                     str(root / "credential.json"), "--rotate"], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(path.read_text(), original)
            self.assertFalse((root / "credential.json").exists())

    def test_invalid_cargo_preserved(self):
        for cargo in ({}, {"starter": {"seprom": -1}}, {"starter": {"seprom": 1.5}},
                      {"starter": {"unknown": 1}}, {"starter": {"prometium": 800, "seprom": 1}}):
            with self.subTest(cargo=cargo), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path = root / "pilots.json"
                original = json.dumps({"version": 3, "pilots": {"test": {
                    "verifier": "a" * 64, "credits": 1, "equipment": pilots.starter_equipment(), "cargo": cargo}}})
                path.write_text(original)
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(path.read_text(), original)
                self.assertFalse((root / "credential.json").exists())

    def test_invalid_boosts_preserved(self):
        for boosts in ({}, {"starter": {"engines": {"resource": "seprom", "remaining": 1}}},
                       {"starter": {"lasers": {"resource": "promerium", "remaining": 1.5}}},
                       {"starter": {"shields": {"resource": "duranium", "remaining": -1}}}):
            with self.subTest(boosts=boosts), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path = root / "pilots.json"
                original = json.dumps({"version": 4, "pilots": {"test": {
                    "verifier": "a" * 64, "credits": 1, "equipment": pilots.starter_equipment(),
                    "cargo": {"starter": {}}, "boosts": boosts}}})
                path.write_text(original)
                result = subprocess.run([sys.executable, pilots.__file__, str(root), "test",
                                         str(root / "credential.json"), "--rotate"], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(path.read_text(), original)
                self.assertFalse((root / "credential.json").exists())


if __name__ == "__main__":
    unittest.main()
