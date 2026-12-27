"""Check the UE trial launcher without requiring a Windows SDK or signing key."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("trial", ROOT / "Unreal/trial.py")
trial = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(trial)


class TrialLauncherTest(unittest.TestCase):
    def test_map_play_defaults_to_full_hd_with_optional_small_window(self):
        with patch.object(trial, "engine_dir", return_value=Path("Engine")), \
                patch.object(trial, "require_assets"), patch.object(trial, "run") as run:
            for args, display in [
                ([], ("-fullscreen", "-ResX=1920", "-ResY=1080")),
                (["--small"], ("-windowed", "-ResX=1152", "-ResY=648")),
            ]:
                with patch.object(trial.sys, "argv", ["trial.py", "play", *args]):
                    trial.main()
                self.assertEqual(run.call_args.args[3:6], display)

    def test_incomplete_assets(self):
        with tempfile.TemporaryDirectory() as folder:
            assets = Path(folder)
            marker = assets / ".ready"
            with patch.multiple(trial, TRIAL=assets, READY=marker):
                (assets / "Outpost.uasset").touch()
                with self.assertRaises(SystemExit):
                    trial.require_assets()
                files = ["Outpost.uasset", "Waymark.uasset", "M_Vent.uasset", "M_Solid_BasaltWedge.uasset",
                         "M_ShieldCell.uasset", "M_Strike.uasset", "M_Tracer.uasset", "M_Spall.uasset",
                         "HullFin.uasset", "HullWedge.uasset", "HullKeel.uasset"]
                marker.write_text(json.dumps(files))
                for name in files[2:]:
                    (assets / name).touch()
                (assets / "Data").mkdir()
                (assets / "Data/collision.json").touch()
                with self.assertRaises(SystemExit):
                    trial.require_assets()
                (assets / "Waymark.uasset").touch()
                with self.assertRaises(SystemExit):
                    trial.require_assets()
                (assets / "Data/map1.json").touch()
                trial.require_assets()
                # Reject a complete manifest produced before the new effects.
                for missing in files[2:]:
                    with self.subTest(missing=missing):
                        marker.write_text(json.dumps([name for name in files if name != missing]))
                        with self.assertRaisesRegex(SystemExit, "prepare"):
                            trial.require_assets()

    def test_successful_flight_still_rejects_material_fallback(self):
        with tempfile.TemporaryDirectory() as folder:
            saved = Path(folder)
            (saved / "Flight-123.log").write_text(
                "LogMaterial: Warning: M_Spall missing usage flag Nanite!\n"
                "LogFlightTrial: Display: DORBIT_TRIAL_SMOKE_OK\n", encoding="utf-8")
            with patch.object(trial, "SAVED", saved), patch.object(trial.time, "time_ns", return_value=123), \
                    patch.object(trial, "run"), self.assertRaisesRegex(SystemExit, "Errors in"):
                trial.editor_job(Path("Engine"), "Flight", "-game")

    def test_signing_requires_explicit_certificate(self):
        with patch.object(trial, "run") as run:
            for value in (None, "", "a" * 39, "g" * 40, "../anything"):
                with self.assertRaises(SystemExit):
                    trial.sign_modules(value)
            run.assert_not_called()

    def test_signing_targets_and_verifies_only_project_modules(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            tool = root / "Windows Kits/10/bin/10.0.26100.0/x64/signtool.exe"
            tool.parent.mkdir(parents=True)
            tool.touch()
            modules = root / "Binaries/Win64"
            modules.mkdir(parents=True)
            files = [modules / f"UnrealEditor-{name}.dll" for name in ("Dorbit", "DorbitEditor")]
            (modules / "Unrelated.dll").touch()
            cert = "1" * 40
            with patch.dict(trial.os.environ, {"ProgramFiles(x86)": folder}), \
                    patch.object(trial, "PROJECT", root), patch.object(trial, "run") as run:
                with self.assertRaises(SystemExit):
                    trial.sign_modules(cert)
                run.assert_not_called()
                for file in files:
                    file.touch()
                trial.sign_modules(cert)
                self.assertEqual([call.args for call in run.call_args_list], [
                    (tool, "sign", "/s", "My", "/sha1", cert, "/fd", "SHA256", *files),
                    (tool, "verify", "/pa", files[0]),
                    (tool, "verify", "/pa", files[1]),
                ])
