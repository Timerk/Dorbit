"""Short runner checks. The real flight is opt-in and takes several minutes."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools import progression_playtest as playtest


def trace(*rows):
    return "\n".join(playtest.PREFIX + json.dumps(row) for row in rows)


class ProgressionPlaytestTest(unittest.TestCase):
    def setUp(self):
        self.ready = {"event": "ready", "seconds": 0, "physics_hz": 60}
        self.fitted = {"event": "fitted", "seconds": 55, "physics_frames": 3300, "deaths": 1,
                       "kills": 1, "trip": 1, "credits": 130, "progress": {"credits": 130}}
        self.verified = {"event": "verified", "seconds": 60, "progress": {"credits": 130}}

    def test_timing_separates_combat_pickup_rescue_and_reload(self):
        events = [self.ready, {"event": "target", "seconds": 1}, {"event": "destroyed", "seconds": 6, "cost": 10},
                  {"event": "rescued", "seconds": 9}, {"event": "target", "seconds": 10},
                  {"event": "first_shot", "seconds": 20}, {"event": "sample", "seconds": 25},
                  {"event": "kill", "seconds": 30}, {"event": "pickup", "seconds": 34},
                  {"event": "returning", "seconds": 34}, {"event": "returned", "seconds": 51},
                  {"event": "sold", "seconds": 52, "income": 190}, {"event": "repaired", "seconds": 53, "cost": 6},
                  {"event": "bought", "seconds": 54}, self.fitted, self.verified]
        result = playtest.summarize(trace(*events), 0)
        self.assertIsNone(result["failure"])
        self.assertEqual(result["seconds"], 55)
        self.assertEqual(result["simulation_seconds"], 55)
        self.assertEqual(result["phase_seconds"], {"outpost": 5, "approach": 15, "rescue": 3,
                                                  "combat": 10, "pickup": 4, "search": 0, "return": 17, "upgrade": 1})
        self.assertEqual((result["sales_cr"], result["repairs_cr"], result["recovery_cr"]), (190, 6, 10))

    def test_missing_or_changed_progress_and_engine_errors_fail_closed(self):
        success = trace(self.ready, self.fitted, self.verified)
        for log, code in [
            (trace(self.ready, self.fitted), 0),
            (trace(self.ready, self.fitted, dict(self.verified, progress={"credits": 260})), 0),
            ("PROGRESSION {\n" + success, 0), (success + "\nSCRIPT ERROR: bad call", 0),
            (success, 1), (success, None),
        ]:
            with self.subTest(log=log, code=code):
                self.assertTrue(playtest.summarize(log, code)["failure"])

    def test_report_keeps_failures_and_times_verified_fits_only(self):
        with tempfile.TemporaryDirectory() as output:
            path = Path(output) / "report.json"
            results = [{"pilot": 3, "failure": None, "seconds": 480}, {"pilot": 2, "failure": "Timeout"},
                       {"pilot": 1, "failure": None, "seconds": 520}]
            playtest.write_report(path, {"runs": 3}, results)
            report = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(report["verified"], 2)
            self.assertEqual(report["median_seconds"], 500)
            self.assertEqual(report["results"][1]["failure"], "Timeout")

    def test_timeout_keeps_the_first_failure_and_evidence_and_cleans_profiles(self):
        profiles = []

        def timeout(command, **kwargs):
            self.assertIn("--headless", command)
            self.assertIn("--seconds=5", command)
            env = kwargs["env"]
            profiles.append(Path(env["APPDATA"]))
            self.assertTrue(profiles[-1].is_dir())
            self.assertEqual(env["XDG_DATA_HOME"], env["APPDATA"])
            self.assertEqual(env["DORBIT_TEST_PROFILE"], "isolated")
            self.assertNotIn("DORBIT_PILOT_FILE", env)
            self.assertNotIn("DORBIT_DATA_DIR", env)
            kwargs["stdout"].write(trace(self.ready, {"event": "failed", "seconds": 5,
                                                     "reason": "Time limit reached"}).encode())
            raise subprocess.TimeoutExpired(command, kwargs["timeout"])

        with tempfile.TemporaryDirectory() as output, patch.dict(os.environ, DORBIT_PILOT_FILE="real",
                                                                DORBIT_DATA_DIR="live"), patch.object(
                subprocess, "run", side_effect=timeout):
            for number in (1, 2):
                result = playtest.run_pilot(number, Path(output), "godot", 5)
                self.assertEqual(result["failure"], "Time limit reached")
                self.assertEqual(result["events"][0], self.ready)
                self.assertTrue((Path(output) / result["log"]).is_file())
                self.assertFalse(profiles[-1].exists())
        self.assertNotEqual(profiles[0], profiles[1])
