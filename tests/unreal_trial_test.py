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
    def test_incomplete_assets(self):
        with tempfile.TemporaryDirectory() as folder:
            assets = Path(folder)
            marker = assets / ".ready"
            with patch.multiple(trial, TRIAL=assets, READY=marker):
                (assets / "Outpost.uasset").touch()
                with self.assertRaises(SystemExit):
                    trial.require_assets()
                marker.write_text(json.dumps(["Outpost.uasset", "Waymark.uasset"]))
                (assets / "Data").mkdir()
                (assets / "Data/collision.json").touch()
                with self.assertRaises(SystemExit):
                    trial.require_assets()
                (assets / "Waymark.uasset").touch()
                trial.require_assets()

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
