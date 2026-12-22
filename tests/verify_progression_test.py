"""Verify the shared skill against small, disposable playtest reports."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / ".agents/skills/verify-dorbit/scripts/progression_report.py"


def report():
    progress = {"credits": 50, "contracts": {}, "cargo": {}, "ship": "starter",
                "items": {"new": {"model": "laser", "ship": "starter", "slot": "laser2"}}}
    events = [
        {"event": "ready", "engine": "4.7.2", "physics_hz": 60, "credits": 0, "price": 400},
        {"event": "kill", "kills": 1, "income": 300, "credits": 300, "seconds": 28},
        {"event": "sold", "income": 160, "credits": 460, "seconds": 48},
        {"event": "repaired", "cost": 10, "credits": 450, "seconds": 49},
        {"event": "bought", "item": "new", "cost": 400, "credits": 50, "seconds": 50},
        {"event": "fitted", "item": "new", "progress": progress},
        {"event": "verified", "progress": progress.copy()},
    ]
    pilot = {"pilot": 1, "log": "pilot-1.log", "failure": None, "exit_code": 0, "events": events,
             "seconds": 51, "simulation_seconds": 51, "kills": 1, "deaths": 0, "balance": 50,
             "sales_cr": 160, "repairs_cr": 10, "recovery_cr": 0,
             "phase_seconds": {"approach": 18, "combat": 10, "pickup": 5, "return": 15}}
    return {"runs": 1, "verified": 1, "results": [pilot], "policy": "solo", "platform": "Windows",
            "workers": 1, "limit_seconds": 2700, "started_utc": "after", "revision": "new", "dirty": True}


class VerifyProgressionTest(unittest.TestCase):
    def run_report(self, current, baseline=None, runs=1):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "current.json"
            path.write_text(json.dumps(current), encoding="utf-8")
            command = [sys.executable, SCRIPT, path, "--runs", str(runs)]
            if baseline:
                before = path.with_name("before.json")
                before.write_text(json.dumps(baseline), encoding="utf-8")
                command.extend(["--baseline", before])
            return subprocess.run(command, capture_output=True, text=True, timeout=15)

    def test_balance_delta_is_evidence_and_does_not_fail_the_check(self):
        baseline = report()
        baseline["started_utc"] = "before"
        baseline["results"][0]["seconds"] = 48
        result = self.run_report(report(), baseline)
        self.assertEqual(result.returncode, 0, result.stderr)
        output = json.loads(result.stdout)
        self.assertEqual(output["current_minus_baseline"]["medians"]["seconds"], 3)
        self.assertEqual(output["current"]["medians"]["earned_cr"], 460)
        self.assertEqual(output["current"]["medians"]["repairs_cr"], 10)

    def test_mismatched_or_reused_baseline_leaves_current_result(self):
        for baseline in (report(), dict(report(), started_utc="before", workers=3)):
            result = self.run_report(report(), baseline)
            self.assertEqual(result.returncode, 0, result.stderr)
            output = json.loads(result.stdout)
            self.assertIn("comparison_unavailable", output)
            self.assertNotIn("current_minus_baseline", output)
            self.assertEqual(output["current"]["verified"], 1)

    def test_incomplete_or_failed_batch_cannot_pass(self):
        self.assertNotEqual(self.run_report(report(), runs=3).returncode, 0)
        failed = report()
        failed["results"][0]["failure"] = "Time limit reached"
        result = self.run_report(failed)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Time limit reached", result.stderr)

    def test_rejects_lost_progress_duplicate_income_and_wrong_debits(self):
        for fault in ("reload", "reward", "price", "wallet"):
            with self.subTest(fault=fault):
                current = report()
                events = current["results"][0]["events"]
                if fault == "reload":
                    events[-1]["progress"]["items"] = {}
                elif fault == "reward":
                    events.insert(2, events[1])
                elif fault == "price":
                    events[4]["cost"] = 399
                else:
                    events[3]["credits"] = 460
                result = self.run_report(current)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("pilot-1.log", result.stderr)
