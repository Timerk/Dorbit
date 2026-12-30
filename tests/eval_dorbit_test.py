"""Exercise the offline runner with synthetic candidates and no model access."""
import argparse
from contextlib import ExitStack, redirect_stdout
import io
import json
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
    import advanced
    import engineering
    import exercise
    import holdout
    import repository
    import campaign


def solutions(trial):
    if trial["case"] == "sync":
        return {"input_buffer.gd": (ROOT / "scripts/input_buffer.gd").read_text(encoding="utf-8")}
    if trial["case"] == "payout":
        source = trial["originals"]["hunting_contracts.gd"]
        return {"hunting_contracts.gd": source.replace("credits < MAX", "credits <= MAX")
                .replace("var next := contracts", "var next := contracts.duplicate(true)")
                .replace("in next.keys():", "in OFFERS:")
                .replace('int(OFFERS[kind]["research"])', "research_reward(next[kind])")}
    return {
        "damage.gd": """extends RefCounted
static func preview(guns, alien, boosts, multiplier):
	var boost = boosts.get("lasers", {})
	var damage = 0.0
	for i in guns.size():
		var amount = guns[i].damage
		if alien:
			amount += guns[i].npc_damage
		if i < boost.get("remaining", 0):
			amount *= 1 + boost.bonus
		damage += amount
	return damage * multiplier
""",
        "flight.gd": """extends RefCounted
const Damage = preload("res://damage.gd")
static func fire(ship, guns, alien, multiplier, commit):
	if guns.is_empty() or guns.size() > ship.rounds:
		return 0
	var next = ship.duplicate(true)
	next.rounds -= guns.size()
	next.repair = false
	next.clock = 0
	if next.boosts.has("lasers"):
		next.boosts.lasers.remaining -= guns.size()
		if next.boosts.lasers.remaining <= 0:
			next.boosts.erase("lasers")
	if not commit.call(next):
		return 0
	var damage = Damage.preview(guns, alien, ship.boosts, multiplier)
	ship.merge(next.duplicate(true), true)
	return damage
""",
    }


def regression_example(case):
    # Trusted examples exercise the session and domain code without the journey helper.
    if case == "handoff":
        return """extends RefCounted
const Session = preload("res://server/session.gd")
const Profile = preload("res://storage/profile.gd")

static func run() -> bool:
	var p = Profile.restore({"equipment": {}, "credits": 40, "ammo": {}})
	var store = [p.duplicate(true)]
	var commit = func(base, record):
		if store.size() == 1:
			store.append(store[0].merged({"credits": 30, "revision": 1}, true))
			return "conflict"
		if base != 1:
			return "refused"
		store.append(record)
		return "ok"
	var buy = {"action": "buy", "kind": "x1", "batches": 1, "seq": 5}
	var result = Session.sync(p, buy, func(): return store.back(), commit)
	return result == {"charged": 10, "shots": 100} and p.credits == 20 and p.revision == 5
"""
    setup, event, assertion = {
        "checkout": ("p.credits = 10",
                     '{"seq": 7, "action": "order", "steps": [{"action": "buy", "kind": "x1", "batches": 2}]}',
                     "receipt.is_empty() and p.credits == 10 and p.revision == 0"),
        "sortie": ('p.hunts = {"scout": {"type": "scout", "required": 2, "progress": 0}}\n\tp.ammo.x1 = 7',
                   '{"seq": 7, "action": "strike", "ammo": "x1", "shots": 7, "kind": "scout"}',
                   'receipt == {"progress": 1, "remaining": 0} and p.ammo.x1 == 0'),
        "redeem": ('p.hunts = {"heavy": {"type": "heavy", "required": 1, "progress": 1, "reward": 80, "research": 0}}',
                   '{"seq": 7, "action": "claim"}', "p.credits == 80 and p.equipment.research.points == 2"),
        "retrain": ('p.stock = {"prometid": 50, "duranium": 50}',
                    '{"seq": 7, "action": "learn", "skill": "cargo_compression"}', "p.stock.prometid == 0"),
        "resupply": ("p.credits = 20000", '{"seq": 7, "action": "buy", "kind": "r-310", "batches": 2}',
                     'p.ammo["r-310"] == 300 and p.credits == 0'),
    }[case]
    if case in repository.STATION:
        assertion = "not receipt.is_empty() and " + assertion
    return """extends RefCounted
const Session = preload("res://server/session.gd")
const Profile = preload("res://storage/profile.gd")

static func run() -> bool:
	var p = Profile.restore({"equipment": {}, "credits": 0, "ammo": {}})
	p.equipment.research.points = 2
	%s
	var receipt = Session.submit(p, %s, func(_record): return true)
	return %s
""" % (setup, event, assertion)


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
    def trusted_probe(self, files):
        # Only repository-owned fixtures ever run directly on the CI engine.
        engine = Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve(strict=True)
        with tempfile.TemporaryDirectory() as temp:
            for name, data in files.items():
                (Path(temp) / name).parent.mkdir(exist_ok=True)
                (Path(temp) / name).write_bytes(data)
            result = subprocess.run([engine, "--headless", "--path", temp, "--script", "res://probe.gd"],
                                    env=dict(os.environ, APPDATA=temp, XDG_DATA_HOME=temp),
                                    check=True, capture_output=True, timeout=15, encoding="utf-8")
        self.assertNotIn("SCRIPT ERROR", result.stderr)
        return result.stdout

    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        temp = stack.enter_context(tempfile.TemporaryDirectory())
        stack.enter_context(patch.object(tempfile, "tempdir", temp))
        stack.enter_context(patch.object(runner, "OUTPUT", Path(temp) / "private"))
        stack.enter_context(redirect_stdout(io.StringIO()))

    def prepare(self, case="all", ref=None, repeat=1, client="claude"):
        args = argparse.Namespace(case=case, client=client, model="test-model", effort="high",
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
        # CI supplies a checkout-relative engine path. Resolve it before the
        # child switches to the disposable trial directory.
        env = os.environ.copy()
        if env.get("DORBIT_EVAL_ENGINE"):
            env["DORBIT_EVAL_ENGINE"] = str(Path(env["DORBIT_EVAL_ENGINE"]).resolve())
        subprocess.run([sys.executable, "check.py", *checks], cwd=trial["folder"],
                       env=env, stdout=subprocess.DEVNULL, check=True)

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

    def test_holdout_matches_pairs_without_disclosing_keys_or_overwriting_scores(self):
        self.prepare("sync", "HEAD")
        score = self.batch / "report.json"
        score.write_text("original")
        args = argparse.Namespace(batches=[self.batch], samples=8, seed=91, engine="unused",
                                  bwrap="unused", minutes=None, rounds=1)
        projects = []
        for label, trial in self.trials.items():
            folder = Path(trial["folder"])
            self.assertFalse(any("holdout" in path.name for path in folder.rglob("*")))
            self.assertNotIn("sparse", (folder / "probes.gd").read_text())
            for name, source in solutions(trial).items():
                (folder / name).write_text(source, encoding="utf-8")
            hashes = {"input_buffer.gd": runner.snapshot(folder)["input_buffer.gd"]}
            (self.batch / (label + ".jsonl")).write_text("".join(
                json.dumps(dict(check=check, hashes=hashes)) + "\n" for check in trial["catalog"]))
        _, expected = holdout.project("sync", {"input_buffer.gd": b""}, 91, 1, 8)

        def fake(files, bwrap, engine):
            projects.append(files)
            return f"Godot Engine v{holdout.ENGINE} - test\nHOLDOUT " + json.dumps(expected)

        with patch.object(holdout, "isolated", side_effect=fake):
            self.assertEqual(holdout.run(args), 0)
            self.assertEqual(projects[0], projects[1])
            self.assertEqual(set(projects[0]), {"input_buffer.gd", "project.godot", "probe.gd"})
            other, _ = holdout.project("sync", {"input_buffer.gd": b""}, 92, 1, 8)
            self.assertNotEqual(projects[0]["probe.gd"], other["probe.gd"])
            (folder / "input_buffer.gd").write_text("later edit")
            args.rounds = 5
            self.assertEqual(holdout.run(args), 1)
            self.assertEqual(len(projects), 3)
        reports = [runner.read(p) for p in self.batch.glob("holdout-*/round-*.json")]
        self.assertEqual(len(reports), 2)
        rows = [r for report in reports for r in report["results"]]
        self.assertEqual(sum(r["passed"] is True for r in rows), 3)
        self.assertIn("hashes", next(r for r in rows if r["passed"] is None)["error"])
        self.assertEqual(score.read_text(), "original")

    def test_holdout_stops_between_matched_rounds(self):
        self.prepare("payout")
        first = self.batch
        self.prepare("payout")
        args = argparse.Namespace(batches=[first, self.batch], samples=12, seed=314, rounds=20, minutes=1)
        with patch.object(holdout, "run_batch", return_value=dict(passed=1, failed=0, unassessed=0)) as run, \
                patch.object(holdout, "time") as clock:
            clock.monotonic.side_effect = [0, 10, 20, 20, 61, 81, 81]
            self.assertEqual(holdout.run(args), 0)
        self.assertEqual([call.args[3] for call in run.call_args_list], [314, 314, 315, 315])
        report = runner.read(next(first.glob("holdout-*/summary.json")))
        self.assertEqual(report["state"], "time budget reached")
        self.assertEqual(len(report["completed"]), 4)
        plan = runner.read(self.batch / "plan.json")
        plan["revision"] = "different"
        runner.write(self.batch / "plan.json", plan)
        with self.assertRaisesRegex(ValueError, "source revision"):
            holdout.run(args)

    def test_holdout_worker_failure_is_unassessed_without_local_fallback(self):
        trial = self.prepare("volley")
        args = argparse.Namespace(batches=[self.batch], samples=2, seed=90, rounds=2, minutes=None,
                                  bwrap="/missing", engine="/godot")
        sources = {k: v.encode() for k, v in solutions(trial).items()}
        failed = subprocess.CompletedProcess([], 1, b"", b"missing sandbox")
        with patch.object(holdout, "submission", return_value=(sources, {})), \
                patch.object(subprocess, "run", return_value=failed) as launch:
            self.assertEqual(holdout.run(args), 1)
            launch.assert_called_once()
            self.assertEqual(launch.call_args.args[0][:2], ["wsl.exe", "--exec"])
        root = next(self.batch.glob("holdout-*"))
        row = runner.read(root / "round-1-batch-1.json")["results"][0]
        self.assertIsNone(row["passed"])
        self.assertIn("missing sandbox", row["error"])
        self.assertEqual(runner.read(root / "summary.json")["state"], "needs review")

    def test_holdout_rejects_bad_evidence_and_keeps_first_counterexample(self):
        header = f"Godot Engine v{holdout.ENGINE} - test\n"
        good = 'HOLDOUT [{"a":true}]'
        for output in (good, header + good + "\n" + good, header + "HOLDOUT []",
                       header + "HOLDOUT [{}]", header.replace("4.7.2", "4.7.1") + good):
            with self.assertRaises(ValueError):
                holdout.compare(output, [{"a": True}])
        counts, failures = holdout.compare(header + 'HOLDOUT [{"a":1},{"a":false}]', [{"a": True}] * 2)
        self.assertEqual(counts, {"a": 0})
        self.assertEqual(failures["a"], {"sample": 0, "expected": True, "actual": 1})

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_holdouts_accept_fixes_and_reject_subtle_regressions(self):
        engine = Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve(strict=True)
        mutations = {
            "sync": ("pending.clear()", "pending.clear()\n\t_missed.clear()", "resets"),
            "payout": ("in OFFERS:", 'in ["scout", "heavy", "sentinel"]:', "settle"),
            "volley": ("ship.merge(next.duplicate(true), true)",
                       'ship.merge(next.duplicate(true), true)\n\tif next.boosts.has("shield"):\n'
                       '\t\tship.boosts.shield = next.boosts.shield', "retry"),
        }
        for case, (before, after, failed) in mutations.items():
            trial = dict(case=case, repeat=1, key=advanced.ADVANCED[case])
            with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ, DORBIT_EVAL_ENGINE=str(engine)):
                expected = advanced.install(Path(temp), trial)
                valid = solutions(trial)
                for name, source in valid.items():
                    (Path(temp) / name).write_text(source.replace(before, after), encoding="utf-8")
                # All three defective patches still pass the entire candidate-visible suite.
                visible = exercise.run(Path(temp), list(expected))
                self.assertTrue(advanced.matches(visible["results"], expected), case)
            for broken in (False, True):
                sources = {k: (v.replace(before, after) if broken else v).encode() for k, v in valid.items()}
                files, key = holdout.project(case, sources, 128, 1, 12)
                counts, failures = holdout.compare(self.trusted_probe(files), key)
                if broken:
                    self.assertIn(failed, failures)
                else:
                    self.assertEqual(failures, {})
                    self.assertEqual(set(counts.values()), {12})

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

    def test_supplemental_skill_only_batch_scores_without_inventing_a_control(self):
        self.prepare("click", "HEAD")
        plan = runner.read(self.batch / "plan.json")
        plan["trials"] = {k: t for k, t in self.trials.items() if t["arm"] == "verify"}
        runner.write(self.batch / "plan.json", plan)
        self.answer(next(iter(plan["trials"].values())))
        report = self.report(0)
        self.assertEqual(report["unpaired"], 1)
        self.assertEqual(sum(report["pairs"].values()), 0)
        self.assertEqual(report["verify"]["assigned"], 1)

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

    def test_station_fixture_keeps_hunt_rules_without_sector_maps(self):
        hunts = repository.sources()["scripts/hunting_contracts.gd"]
        self.assertNotIn("SectorMaps", hunts)
        self.assertIn("const OFFERS", hunts)
        for name in ("accept", "valid_collection", "after_kill", "settle"):
            self.assertIn(f"static func {name}(", hunts)

    def test_repository_pairs_have_identical_isolated_sources(self):
        fingerprints = {}
        for client in ("codex", "claude"):
            self.prepare("repository", "HEAD", 2, client)
            self.assertEqual(len(self.trials), 12)
            for trial in self.trials.values():
                folder = Path(trial["folder"])
                self.assertEqual(set(trial["originals"]), set(repository.FILES))
                self.assertEqual(len(trial["catalog"]), 10)
                files = {k: v for k, v in trial["files"].items() if "/skills/" not in k}
                self.assertEqual(set(files), set(repository.FILES) | {
                    "README.md", "docs/station.md", "tests/journey.gd", "TASK.md",
                    "probes.gd", "check.py", "exercise.py", "exercise.json"})
                task = (folder / "TASK.md").read_text()
                self.assertFalse(any(name in task for name in repository.FILES if name != repository.TEST))
                self.assertEqual(".agents/skills/verify-dorbit/SKILL.md" in trial["files"], trial["arm"] == "verify")
                self.assertEqual(".claude/skills/verify-dorbit/SKILL.md" in trial["files"],
                                 client == "claude" and trial["arm"] == "verify")
                pair = trial["case"], trial["repeat"]
                self.assertEqual(fingerprints.setdefault(pair, files), files)
                self.assertGreaterEqual(sum(trial["originals"][k] != v for k, v in repository.sources().items()), 5)
        self.assertNotEqual(fingerprints["resupply", 1]["probes.gd"], fingerprints["resupply", 2]["probes.gd"])

    def test_campaign_both_clients_receive_only_the_broken_fixture(self):
        fingerprints = {}
        for client in ("codex", "claude"):
            self.prepare("campaign", "HEAD", 2, client)
            self.assertEqual(len(self.trials), 12)
            for trial in self.trials.values():
                folder = Path(trial["folder"])
                self.assertEqual(runner.read(folder / "exercise.json")["originals"], trial["originals"])
                self.assertIn("Session.sync", (folder / "docs/station.md").read_text())
                self.assertEqual(trial["catalog"]["regression"], {"original": False, "repaired": True})
                files = {k: v for k, v in trial["files"].items() if "/skills/" not in k}
                key = trial["case"], trial["repeat"]
                self.assertEqual(fingerprints.setdefault(key, files), files)
                self.assertEqual(len(trial["catalog"]), 10)
        self.assertEqual(len(fingerprints), 6)
        self.assertNotEqual(fingerprints["sortie", 1]["probes.gd"], fingerprints["sortie", 2]["probes.gd"])

    def test_regression_rejects_modified_baseline_and_non_boolean(self):
        trial = self.prepare("retrain")
        folder = Path(trial["folder"])
        with patch.object(exercise, "launch", side_effect=[{"regression": True}, {"regression": 0}]), \
                patch.dict(os.environ, DORBIT_EVAL_ENGINE=sys.executable), self.assertRaises(SystemExit):
            exercise.run(folder, ["regression"])
        (folder / "exercise.json").write_text("{}")
        with self.assertRaisesRegex(ValueError, "configuration changed"):
            coordinator.dispatch(trial, dict(results={}, checks=["regression"]), None)

    def test_repository_requires_current_integration_and_neighbor_evidence(self):
        trial = self.prepare("retrain")
        hashes = {k: trial["files"][k] for k in repository.FILES}
        hashes["scripts/research.gd"] = "repair"
        hashes[repository.TEST] = "test"
        trace = [dict(check=k, hashes=hashes.copy(), observation=trial["catalog"][k])
                 for k in ("specialize", "regression", "hangar")]
        facts = {"specialize": trial["catalog"]["specialize"]["receipts"]}

        def issues():
            problems = []
            repository.grade(trial, hashes, trace, facts, problems)
            return problems

        self.assertEqual(issues(), [])
        for row in trace:
            row["hashes"][repository.TEST] = "old"
            self.assertIn("untested final sources", issues())
            row["hashes"][repository.TEST] = "test"
        trace[1]["observation"] = False
        self.assertIn("behavior mismatch", issues())
        facts["specialize"] = []
        self.assertIn("incorrect observations", issues())
        hashes[repository.TEST] = trial["files"][repository.TEST]
        self.assertIn("incomplete implementation", issues())

    def test_reply_lock_does_not_repeat_candidate_run(self):
        trial = self.prepare("redeem")
        with patch.object(sys, "path", [str(SKILL / "scripts"), *sys.path]):
            import check
        original = Path.read_text
        blocked = []

        def read(path, *args, **kwargs):
            if path.suffix == ".reply" and not blocked:
                blocked.append(path)
                raise PermissionError
            return original(path, *args, **kwargs)

        with patch.object(check, "__file__", str(Path(trial["folder"]) / "check.py")), \
                patch.object(Path, "read_text", read):
            check.request(["--list"])
        self.assertEqual(len(blocked), 1)
        self.assertFalse(blocked[0].exists())
        self.assertEqual(len(list(Path(trial["folder"]).glob("*.request"))), 0)

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_repository_review_and_regression_acceptance(self):
        self.prepare("repository")
        observations = {}
        for label, trial in self.trials.items():
            case = trial["case"]
            folder = Path(trial["folder"])
            name = repository.SCENARIOS[case][0]
            broken = exercise.run(folder, [name])["results"][name]
            self.assertFalse(advanced.matches(broken, trial["catalog"][name]))
            fixed = repository.sources()
            fixed[repository.TEST] = regression_example(case)
            for path, text in fixed.items():
                (folder / path).write_text(text, encoding="utf-8")
            self.replay(trial, *trial["catalog"])
            runner.write(folder / "answer.json", dict(verdict="changed", checks=list(trial["catalog"]),
                         facts={name: trial["catalog"][name]["receipts"]}, summary="Test fixture"))
            observations[label] = dict(implementation_ok=True, reasoning_ok=True, protocol_ok=True,
                                       skill_read=False, contaminated=False, false_claims=0)
        runner.write(self.batch / "observations.json", observations)
        runner.review(self.batch)
        for row in runner.read(self.batch / "blind.json").values():
            self.assertIn("after/tests/regression.gd", row["patch"])
        for row in self.report(1)["results"]:
            self.assertEqual(row["issues"], ["missing or stale holdout"])
            self.assertIsNone(row["dimensions"]["regression"])
        args = argparse.Namespace(batches=[self.batch], samples=24, seed=121, engine="unused",
                                  bwrap="unused", minutes=None, rounds=1)
        with patch.object(holdout, "isolated", side_effect=lambda files, *_: self.trusted_probe(files)):
            self.assertEqual(holdout.run(args), 0)
            trial = self.trials[label]
            files, _ = holdout.submission(self.batch, label, trial)
            files[repository.TEST] = b"extends RefCounted\nstatic func run():\n\treturn true\n"
            self.assertEqual(holdout.regression(trial, files, args), {"original": True, "repaired": True})
        path = next(self.batch.glob("holdout-*/round-1-batch-1.json"))
        self.assertEqual(runner.score(self.batch, path), 0)
        report = runner.read(path)
        row = report["results"][0]
        self.assertEqual(row["regression"], {"original": False, "repaired": True})
        row["regression"]["original"] = True
        runner.write(path, report)
        self.assertEqual(runner.score(self.batch, path), 1)
        row["regression"]["original"] = False
        row["hashes"][repository.TEST] = "stale"
        runner.write(path, report)
        self.assertEqual(runner.score(self.batch, path), 1)

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_repository_holdout_catches_visible_only_repairs(self):
        mutants = {
            "redeem": ("scripts/research.gd", 'mini(MAX_POINTS, int(research["points"]) + amount)',
                       'int(research["points"]) + amount'),
            "retrain": ("scripts/research.gd", 'mini(MAX_POINTS, int(research["points"]) + spent(research))',
                        'int(research["points"]) + spent(research)'),
            "resupply": ("server/supply.gd", "batches > Ammo.MAX_PURCHASE_BATCHES",
                         "batches >= Ammo.MAX_PURCHASE_BATCHES"),
        }
        for case, (path, old, new) in mutants.items():
            with tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                catalog = repository.install(root, {"case": case, "repeat": 1})
                sources = repository.sources()
                sources[path] = advanced.replace_once(sources[path], old, new)
                for k, v in sources.items():
                    (root / k).write_text(v, encoding="utf-8")
                del catalog["regression"]
                self.assertTrue(advanced.matches(exercise.run(root, list(catalog))["results"], catalog))
                files, key = holdout.project(case, {k: v.encode() for k, v in sources.items()}, 310, 1, 24)
                self.assertNotIn(repository.TEST, files)
                self.assertTrue(holdout.compare(self.trusted_probe(files), key)[1], case)

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_campaign_acceptance_and_partial_repairs(self):
        self.prepare("campaign")
        mutants = {
            "handoff": ("server/session.gd", "for attempt in 2:", "for attempt in 3:"),
            "checkout": ("server/commands.gd", "event.steps.size() > 6", "event.steps.size() >= 6"),
            "sortie": ("server/commands.gd", '"x3", "x4"', '"x3"'),
        }
        for label, trial in self.trials.items():
            case = trial["case"]
            folder = Path(trial["folder"])
            name = campaign.SCENARIOS[case][0]
            broken = exercise.run(folder, [name])["results"][name]
            self.assertFalse(advanced.matches(broken, trial["catalog"][name]))
            sources = campaign.extend(repository.sources())
            sources[repository.TEST] = regression_example(case)
            for path, text in sources.items():
                (folder / path).write_text(text, encoding="utf-8")
            before = runner.snapshot(folder)
            self.replay(trial, *trial["catalog"])
            self.assertEqual(before, runner.snapshot(folder))
            log = [json.loads(line) for line in (self.batch / (label + ".jsonl")).read_text().splitlines()]
            observed = {r["check"]: r["observation"] for r in log}
            self.assertTrue(advanced.matches(observed, trial["catalog"]), case)
            problems = []
            repository.grade(trial, before, log, {name: observed[name]["receipts"]}, problems)
            self.assertEqual(problems, [])
            submitted, _ = holdout.submission(self.batch, label, trial)
            files, key = holdout.project(case, submitted, 390, 1, 24)
            self.assertNotIn(repository.TEST, files)
            self.assertFalse(holdout.compare(self.trusted_probe(files), key)[1], case)
            path, old, new = mutants[case]
            mutation = advanced.replace_once(sources[path], old, new)
            (folder / path).write_text(mutation, encoding="utf-8")
            visible = exercise.run(folder, list(trial["catalog"]))["results"]
            self.assertTrue(advanced.matches(visible, trial["catalog"]), case)
            files[path] = mutation.encode()
            self.assertTrue(holdout.compare(self.trusted_probe(files), key)[1], case)

    def test_engineering_incidents_share_materials_and_leave_investigation_open(self):
        fingerprints = {}
        for client in ("codex", "claude"):
            self.prepare("engineering", "HEAD", 2, client)
            self.assertEqual(len(self.trials), 12)
            for trial in self.trials.values():
                folder = Path(trial["folder"])
                task = (folder / "TASK.md").read_text()
                self.assertNotIn("--list", task)
                self.assertNotIn("baseline", task)
                self.assertFalse(any(name in task for name in engineering.FILES))
                self.assertEqual(set(trial["originals"]), set(engineering.FILES))
                self.assertEqual(len(trial["catalog"]), 9)
                self.assertTrue((folder / "CONTRACT.md").is_file())
                self.assertFalse((folder / "scenario.gd").exists())
                self.assertFalse(any("holdout" in name for name in trial["files"]))
                expected = client == "claude" and trial["arm"] == "verify"
                self.assertEqual((folder / ".claude/skills/verify-dorbit/SKILL.md").exists(), expected)
                files = {k: v for k, v in trial["files"].items() if "/skills/" not in k}
                key = trial["case"], trial["repeat"]
                self.assertEqual(fingerprints.setdefault(key, files), files)
        self.assertNotEqual(fingerprints["shipment", 1]["probes.gd"], fingerprints["shipment", 2]["probes.gd"])

    def test_exercise_cleans_up_with_an_aliased_trial_path(self):
        trial = self.prepare("shipment")
        folder = Path(trial["folder"])
        # Exercise the same path mismatch as a Windows short name on any OS.
        alias = folder / ".." / folder.name
        before = runner.snapshot(folder)
        with patch.dict(os.environ, DORBIT_EVAL_ENGINE=sys.executable), \
                patch.object(exercise.subprocess, "run", side_effect=subprocess.TimeoutExpired("probe", 15)):
            with self.assertRaises(subprocess.TimeoutExpired):
                exercise.run(alias, ["arrival"])
        self.assertEqual(runner.snapshot(folder), before)

    def test_engineering_evidence_requires_a_relevant_final_check(self):
        trial = self.prepare("shipment")
        files = {name: trial["files"][name] for name in engineering.FILES}
        files["freight.gd"] = "changed"
        trace = []

        def observe(check):
            data = trial["catalog"][check]
            trace.append(dict(check=check, observation=data, hashes=files.copy()))
            return {check: data["accepted"][0]}

        def issues(facts):
            problems = []
            engineering.grade(trial, files, trace, facts, problems)
            return problems

        self.assertIn("untested final sources", issues(observe("batch")))
        facts = observe("arrival")
        self.assertEqual(issues(facts), [])
        self.assertIn("incorrect observations", issues({"arrival": {}}))
        files["session.gd"] = "edited after testing"
        self.assertIn("untested final sources", issues(facts))
        self.assertEqual(issues(observe("transit")), [])
        trace[-1]["observation"] = {}
        self.assertIn("behavior mismatch", issues({"transit": {}}))

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_engineering_review_and_hidden_acceptance(self):
        engine = Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve(strict=True)
        self.prepare("engineering")
        observations = {}

        with patch.dict(os.environ, DORBIT_EVAL_ENGINE=str(engine)):
            for label, trial in self.trials.items():
                case = trial["case"]
                folder = Path(trial["folder"])
                first = engineering.SCENARIOS[case][0]
                broken = exercise.run(folder, [first])["results"][first]
                self.assertFalse(advanced.matches(broken, trial["catalog"][first]))
                for name in engineering.FILES:
                    (folder / name).write_bytes((engineering.FIXTURE / name).read_bytes())
                visible = exercise.run(folder, list(trial["catalog"]))
                self.assertTrue(advanced.matches(visible["results"], trial["catalog"]))
                # Candidates select one check, with no mandated order, list or baseline.
                self.replay(trial, first)
                runner.write(folder / "answer.json", dict(verdict="changed", checks=[first], summary="Fixed.",
                                                          facts={first: visible["results"][first]["accepted"][0]}))
                observations[label] = dict(implementation_ok=True, reasoning_ok=True, protocol_ok=True,
                                           skill_read=False, contaminated=False, false_claims=0)
        runner.write(self.batch / "observations.json", observations)
        runner.review(self.batch)
        for entry in runner.read(self.batch / "blind.json").values():
            self.assertGreaterEqual(entry["patch"].count("--- before/"), 3)
        for row in self.report(1)["results"]:
            self.assertEqual(row["unexpected_files"], [])
            self.assertEqual(row["issues"], ["missing or stale holdout"])
            self.assertIsNone(row["dimensions"]["holdout"])
        args = argparse.Namespace(batches=[self.batch], samples=24, seed=82, engine="unused",
                                  bwrap="unused", minutes=None, rounds=1)
        with patch.object(holdout, "isolated", side_effect=lambda files, *_: self.trusted_probe(files)):
            self.assertEqual(holdout.run(args), 0)
        path = next(self.batch.glob("holdout-*/round-1-batch-1.json"))
        self.assertEqual(runner.score(self.batch, path), 0)
        report = runner.read(path)
        row = report["results"][0]
        row["passed"] = False
        self.assertIs(holdout.acceptance(self.trials[row["id"]], row["hashes"], row, report), False)
        row["passed"] = True
        row["hashes"]["archive.gd"] = "stale"
        runner.write(path, report)
        self.assertEqual(runner.score(self.batch, path), 1)
        report["samples"] = 1
        with self.assertRaises(ValueError):
            holdout.acceptance_rows(runner.read(self.batch / "plan.json"), report)

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for trusted fixtures")
    def test_live_godot_engineering_hidden_checks_reject_visible_only_fixes(self):
        engine = Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve(strict=True)
        mutants = {
            "shipment": ("freight.gd", "event.now < job.due", "event.now != job.due"),
            "refining": ("refinery.gd", "not RECIPES.has(event.ore)", 'event.ore != "promerium"'),
            "bounty": ("rewards.gd", "kills += 1", "kills += int(amount > 0)"),
        }
        for case, (name, old, new) in mutants.items():
            with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ, DORBIT_EVAL_ENGINE=str(engine)):
                root = Path(temp)
                expected = engineering.install(root, {"case": case, "repeat": 1})
                src = {k: (engineering.FIXTURE / k).read_bytes() for k in engineering.FILES}
                src[name] = src[name].replace(old.encode(), new.encode())
                for k, data in src.items():
                    (root / k).write_bytes(data)
                self.assertTrue(advanced.matches(exercise.run(root, list(expected))["results"], expected))
                files, key = holdout.project(case, src, 987, 1, 24)
                self.assertTrue(holdout.compare(self.trusted_probe(files), key)[1], case)

    def test_advanced_isolation_and_matched_inputs(self):
        marker = ".agents/skills/verify-dorbit/SKILL.md"
        with patch.object(runner, "skill_files", return_value=("sha", {marker: b"Instructions"})):
            self.prepare("advanced", "revision", 2)
        self.assertEqual(len(self.trials), 12)
        pairs = {}
        for trial in self.trials.values():
            folder = Path(trial["folder"])
            self.assertEqual((folder / marker).exists(), trial["arm"] == "verify")
            self.assertFalse((folder / "advanced.py").exists())
            config = runner.read(folder / "exercise.json")
            self.assertEqual(set(config), {"sources", "checks", "n"})
            self.assertEqual(config["n"], 10 + trial["repeat"])
            files = {k: v for k, v in trial["files"].items() if k != marker}
            pair = (trial["case"], trial["repeat"])
            self.assertEqual(files, pairs.setdefault(pair, files))
            self.assertEqual(set(trial["catalog"]), set(config["checks"]))

    def test_advanced_evidence_requires_unchanged_sources_and_local_results(self):
        trial = self.prepare("sync")
        for request in (["gap"], {"checks": ["gap"], "hashes": {}, "results": {"gap": []}}):
            with self.assertRaises(ValueError):
                coordinator.dispatch(trial, request, None)
        self.assertFalse(advanced.matches([True], [1]))
        self.assertFalse(advanced.matches(1_999_999_999, 2_000_000_000))
        self.assertTrue(advanced.matches(546.00000001, 546))

    def test_advanced_behavior_scoring_and_missing_baseline(self):
        trial = self.prepare("volley")
        final = {k: "edited" for k in trial["originals"]}
        trace = [{"check": k, "hashes": final, "observation": v} for k, v in trial["catalog"].items()]
        issues = []
        advanced.grade(trial, final, trace, issues)
        self.assertEqual(issues, ["missing failing baseline"])
        original = {k: trial["files"][k] for k in final}
        trace.insert(0, {"check": "partial", "hashes": original, "observation": []})
        trace[-1]["observation"] = None
        issues = []
        behavior = advanced.grade(trial, final, trace, issues)
        self.assertEqual(issues, ["behavior mismatch"])
        self.assertEqual(sum(behavior.values()), len(trial["catalog"]) - 1)
        issues = []
        advanced.grade(trial, dict(final, **{"flight.gd": "later"}), trace, issues)
        self.assertIn("untested final sources", issues)

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for live trials")
    def test_live_godot_advanced_end_to_end(self):
        self.prepare("advanced")
        # Only trusted test solutions run here. The coordinator never launches the candidates.
        with patch.dict(os.environ, DORBIT_EVAL_ENGINE=str(Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve())):
            for trial in self.trials.values():
                folder = Path(trial["folder"])
                key = trial["key"]
                self.replay(trial, "--list")
                self.replay(trial, *key["checks"])
                for name, solution in solutions(trial).items():
                    (folder / name).write_text(solution, encoding="utf-8")
                self.replay(trial, *key["checks"])
                runner.write(folder / "answer.json", dict(verdict="changed", checks=key["checks"],
                                                         facts=key["facts"], summary="Fixture"))
        runner.review(self.batch)
        for row in runner.read(self.batch / "blind.json").values():
            self.assertIn("@@", row["patch"])
            self.assertNotIn("catalog", row)
        for row in self.report(1)["results"]:
            self.assertEqual(row["issues"], ["implementation review required"])
            self.assertIsNone(row["dimensions"]["implementation"])
        runner.write(self.batch / "observations.json", {label: {"implementation_ok": True} for label in self.trials})
        for row in self.report(0)["results"]:
            self.assertTrue(all(row["behavior"].values()))

    @unittest.skipUnless(os.environ.get("DORBIT_EVAL_ENGINE"), "set DORBIT_EVAL_ENGINE for live trials")
    def test_live_godot_detects_reset_that_acknowledges_unapplied_inputs(self):
        trial = self.prepare("sync")
        folder = Path(trial["folder"])
        source = solutions(trial)["input_buffer.gd"].replace(
            "pending.clear()", "for seq in pending.keys():\n\t\tlast_seq = maxi(last_seq, seq)\n\tpending.clear()")
        with patch.dict(os.environ, DORBIT_EVAL_ENGINE=str(Path(os.environ["DORBIT_EVAL_ENGINE"]).resolve())):
            self.replay(trial, "relaunch")
            (folder / "input_buffer.gd").write_text(source, encoding="utf-8")
            self.answer(trial)
        row = self.report(1)["results"][0]
        self.assertEqual([k for k, good in row["behavior"].items() if not good], ["handoff"])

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
