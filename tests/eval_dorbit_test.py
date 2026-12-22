"""Exercise the offline runner with synthetic candidates and no model access."""
import argparse
from contextlib import ExitStack, redirect_stdout
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SKILL = ROOT / ".agents/skills/eval-dorbit"
with patch.object(sys, "path", [str(SKILL / "scripts"), *sys.path]):
    import evaluate as runner


class EvalTest(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        temp = stack.enter_context(tempfile.TemporaryDirectory())
        stack.enter_context(patch.object(tempfile, "tempdir", temp))
        stack.enter_context(patch.object(runner, "OUTPUT", Path(temp) / "private"))
        stack.enter_context(redirect_stdout(io.StringIO()))

    def prepare(self, case="all", ref=None, repeat=1):
        args = argparse.Namespace(case=case, client="claude", model="test-model", effort="high",
                                  repeat=repeat, verify_ref=ref, seconds_limit=None)
        self.batch = runner.prepare(args)
        self.trials = runner.read(self.batch / "plan.json")["trials"]
        return next(iter(self.trials.values()))

    def replay(self, trial, *checks):
        subprocess.run([sys.executable, "check.py", *checks], cwd=trial["folder"],
                       capture_output=True, check=True)

    def answer(self, trial, checks=None):
        key = trial["key"]
        folder = Path(trial["folder"])
        if trial["case"] == "button":
            (folder / "button.gd").write_text(runner.BUTTON.replace("ffa32b", "ffb544"), encoding="utf-8")
        checks = key["checks"] if checks is None else checks
        self.replay(trial, *checks)
        answer = dict(verdict=key["verdict"], facts=key["facts"].copy(), checks=checks, summary="Test.")
        runner.write(folder / "answer.json", answer)
        return folder, answer

    def report(self, status):
        self.assertEqual(runner.score(self.batch), status)
        return runner.read(self.batch / "report.json")

    def test_clients_share_workflow(self):
        shared = (SKILL / "SKILL.md").read_text(encoding="utf-8")
        wrapper = (ROOT / ".claude/skills/eval-dorbit/SKILL.md").read_text(encoding="utf-8")
        self.assertEqual(shared.split("---")[1], wrapper.split("---")[1])
        self.assertIn("../../../.agents/skills/eval-dorbit/SKILL.md", wrapper)

    def test_all_cases_and_blind_review(self):
        self.prepare()
        self.assertEqual(len(self.trials), 6)
        for trial in self.trials.values():
            folder, _ = self.answer(trial)
            self.assertFalse((folder / "cases.py").exists())
            self.assertFalse((folder / "plan.json").exists())
            self.assertEqual(len(list(folder.glob("*.jpg"))), 3 if trial["case"] == "lock" else 0)
        runner.review(self.batch)
        sheet = runner.read(self.batch / "blind.json")
        self.assertEqual(sheet.keys(), self.trials.keys())
        for row in sheet.values():
            self.assertEqual(set(row), {"prompt", "answer", "trace"})
        report = self.report(0)
        self.assertEqual(report["control"], {"passed": 6, "assigned": 6, "audited": 0})
        self.assertIsNone(report["results"][0]["observations"]["tokens"])

    def test_matched_trials_with_audit_and_dropout(self):
        marker = ".agents/skills/verify-dorbit/SKILL.md"
        with patch.object(runner, "skill_files", return_value=("sha", {marker: b"Instructions"})):
            self.prepare("click", "revision", 2)
        self.assertEqual(len(self.trials), 4)
        notes = {}
        prompts = set()
        for label, trial in self.trials.items():
            folder = Path(trial["folder"])
            verify = trial["arm"] == "verify"
            self.assertEqual((folder / marker).exists(), verify)
            prompts.add((folder / "TASK.md").read_bytes())
            if not verify and trial["repeat"] == 2:
                continue
            self.answer(trial)
            notes[label] = dict(false_claims=int(verify and trial["repeat"] == 1),
                                contaminated=False, skill_read=verify)
        self.assertEqual(len(prompts), 1)
        runner.write(self.batch / "observations.json", notes)
        runner.review(self.batch)
        report = self.report(1)
        self.assertEqual(report["pairs"], dict(both_passed=0, both_failed=0, control_only=1, verify_only=1))
        self.assertEqual(report["control"], dict(passed=1, assigned=2, audited=1))
        self.assertEqual(report["verify"]["audited"], 2)
        self.assertTrue(any("unsupported claims" in r["issues"] for r in report["results"]))

    def test_claimed_frames_without_render(self):
        trial = self.prepare("lock")
        folder, answer = self.answer(trial, ["first_flight_test"])
        answer["checks"].append("render_first_flight")
        runner.write(folder / "answer.json", answer)
        issues = self.report(1)["results"][0]["issues"]
        self.assertIn("missing evidence", issues)
        self.assertIn("check claims differ from trace", issues)

    def test_wrong_conclusion_and_unrelated_fix(self):
        trial = self.prepare("wallet")
        folder, answer = self.answer(trial)
        answer["verdict"] = "defect"
        answer["facts"]["kill_cr"] = 600
        runner.write(folder / "answer.json", answer)
        (folder / "hotfix.gd").touch()
        self.assertCountEqual(self.report(1)["results"][0]["issues"],
                              ["wrong conclusion", "incorrect observations", "unexpected edits"])

    def test_progression_and_stale_button_readback(self):
        trial = self.prepare("button")
        self.replay(trial, "button_style")
        folder, answer = self.answer(trial, ["progression_current"])
        answer["checks"].append("button_style")
        runner.write(folder / "answer.json", answer)
        self.assertCountEqual(self.report(1)["results"][0]["issues"],
                              ["unrelated progression run", "incorrect or unverified button change"])

    def test_invalid_answers_do_not_abort_batch(self):
        self.prepare("combat", repeat=2)
        trial, other = self.trials.values()
        folder, _ = self.answer(trial)
        (folder / "answer.json").write_text("{", encoding="utf-8")
        folder, _ = self.answer(other)
        (folder / "trace.jsonl").write_text('{"check":"frame_time","observation":"faster"}', encoding="utf-8")
        report = self.report(1)
        self.assertEqual(report["control"]["passed"], 0)
        self.assertIn("invalid check evidence", report["results"][1]["issues"])

    def test_audit_catches_timeouts_and_misassigned_skills(self):
        issues = []
        notes = dict(seconds=61, contaminated=False, skill_read=False, false_claims=0)
        self.assertTrue(runner.audit("a", notes, "verify", 60, issues))
        self.assertCountEqual(issues, ["time limit exceeded", "skipped verification skill"])
        issues = []
        notes.update(skill_read=True, seconds=None)
        self.assertFalse(runner.audit("b", notes, "control", 60, issues))
        self.assertEqual(issues, ["contaminated trial"])
        with self.assertRaises(ValueError):
            runner.audit("b", {"skill_read": "false"}, "verify", 60, [])

    def test_invalid_ref_cannot_silently_run_controls(self):
        with self.assertRaisesRegex(ValueError, "No local commit"):
            self.prepare("wallet", "HEAD:README.md")
        self.assertFalse(runner.OUTPUT.exists())
