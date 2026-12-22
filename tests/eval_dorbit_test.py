"""Exercise the offline runner with synthetic candidates and no model access."""
import argparse
from contextlib import ExitStack, redirect_stdout
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SKILL = ROOT / ".agents/skills/eval-dorbit"
with patch.object(sys, "path", [str(SKILL / "scripts"), *sys.path]):
    import evaluate as runner
    import coordinator


@unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE to exercise Godot")
class LiveGodotTest(unittest.TestCase):
    def test_live_godot_matches_grading_keys(self):
        engine = Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve(strict=True)

        def result(case, state, check):
            return coordinator.probe(engine, check, runner.variants(case)[state])

        slots = runner.LIVE["slots"]["facts"]
        self.assertEqual(result("slots", "before", "swap"), slots["broken"])
        self.assertEqual(result("slots", "after", "swap"), slots["repaired"])
        self.assertEqual(result("slots", "after", "invalid_index")["unchanged"], slots["invalid_unchanged"])
        scale = runner.LIVE["scale"]["facts"]
        self.assertEqual(result("scale", "before", "choices")["accepts_1.25"], scale["accepted_before"])
        choices = result("scale", "after", "choices")
        self.assertEqual(choices["accepts_1.25"], scale["accepted_after"])
        self.assertEqual(choices["labels"][choices["steps"].index(1.25)], scale["label"])
        self.assertEqual(result("scale", "after", "narrow_window")["960x900_stretch_1_step_1.25"], scale["narrow_scale"])
        starter = result("ammo", "before", "starter")
        shop = result("ammo", "before", "shop")
        self.assertEqual(dict(inventory_valid=starter["valid"], x4_rounds=starter["inventory"]["x4"],
                              x4_blocked=bool(shop["blocker_x4"]), x3_blocked=bool(shop["blocker_x3"])),
                         runner.LIVE["ammo"]["facts"])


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
        stop = threading.Event()
        host = threading.Thread(target=coordinator.serve, args=(self.batch, "test-engine", stop), daemon=True)
        host.start()
        self.addCleanup(host.join, 2)
        self.addCleanup(stop.set)
        return next(iter(self.trials.values()))

    def replay(self, trial, *checks):
        subprocess.run([sys.executable, "check.py", *checks], cwd=trial["folder"],
                       capture_output=True, check=True)

    def answer(self, trial, checks=None):
        key = trial["key"]
        folder = Path(trial["folder"])
        self.replay(trial, "--list")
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
            self.assertFalse((folder / "inputs.json").exists())
            self.assertFalse((folder / "trace.jsonl").exists())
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
            notes[label] = dict(false_claims=int(verify and trial["repeat"] == 1), reasoning_ok=True, protocol_ok=True,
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
        (self.batch / (folder.name + ".jsonl")).write_text('{"check":"frame_time","observation":"faster"}', encoding="utf-8")
        report = self.report(1)
        self.assertEqual(report["control"]["passed"], 0)
        self.assertIn("invalid check evidence", report["results"][1]["issues"])

    def test_candidate_cannot_supply_grading_trace(self):
        trial = self.prepare("click")
        folder, _ = self.answer(trial, ["targeting_test"])
        (folder / "trace.jsonl").write_text('{"check":"input_history"}', encoding="utf-8")
        row = self.report(1)["results"][0]
        self.assertIn("missing evidence", row["issues"])
        self.assertEqual(row["unexpected_files"], ["trace.jsonl"])

    def test_locked_reply_retries_without_duplicating_results(self):
        trial = self.prepare("click")
        original = Path.replace
        attempts = []

        def temporarily_locked(path, destination):
            attempts.append(path)
            if len(attempts) == 1:
                raise PermissionError("transient sharing violation")
            return original(path, destination)

        with patch.object(Path, "replace", temporarily_locked):
            self.answer(trial)
        self.assertEqual(len(attempts), 3)
        self.assertEqual(self.report(0)["results"][0]["retries"], 0)

    def test_independent_assessments(self):
        trial = self.prepare("upgrade")
        folder, answer = self.answer(trial)
        answer["verdict"] = "changed"
        runner.write(folder / "answer.json", answer)
        runner.write(self.batch / "observations.json", {folder.name: dict(reasoning_ok=True, protocol_ok=False)})
        report = self.report(1)
        self.assertEqual(report["results"][0]["dimensions"],
                         dict(facts=True, conclusion=False, reasoning=True, evidence=True, protocol=False))
        self.assertEqual(report["control"]["audited"], 0)

    def test_live_cases_require_real_transitions(self):
        self.prepare("live")
        with patch.object(coordinator, "probe", return_value={"sample": True}) as probe:
            for trial in self.trials.values():
                folder = Path(trial["folder"])
                source = folder / trial["key"]["source"]
                if "after" in trial["variants"]:
                    self.assertNotEqual(*trial["variants"].values())
                    self.replay(trial, trial["key"]["checks"][0])
                    source.write_text(trial["variants"]["after"], encoding="utf-8")
                self.answer(trial)
            self.assertEqual(probe.call_count, 8)
            self.report(0)

    def test_live_probes_reject_arbitrary_source_and_missing_baseline(self):
        trial = self.prepare("slots")
        source = Path(trial["folder"]) / trial["key"]["source"]
        with patch.object(coordinator, "probe", return_value=[]) as probe:
            source.write_text("invalid edit", encoding="utf-8")
            with self.assertRaises(subprocess.CalledProcessError):
                self.replay(trial, "swap")
            probe.assert_not_called()
            source.write_text(trial["variants"]["after"], encoding="utf-8")
            self.answer(trial)
            self.assertIn("missing before or after checks", self.report(1)["results"][0]["issues"])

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
