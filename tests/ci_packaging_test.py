"""Exercise the real packaging helper against a disposable Git repository."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BASH = shutil.which("bash") or ("C:/Program Files/Git/bin/bash.exe" if os.name == "nt" else None)


def workflow_job(job):
    workflow = (ROOT / '.github/workflows/validate.yml').read_text()
    return re.split(r'\n  \S', workflow.split(f'\n  {job}:\n', 1)[1], maxsplit=1)[0]


def checkout_patterns(job):
    block = workflow_job(job)
    # Read the literal checkout input without adding a YAML dependency to CI tests.
    match = re.search(r'^          sparse-checkout: (.+)\n((?:            .+\n)*)', block, re.M)
    if not match:
        return None
    assert '          sparse-checkout-cone-mode: false' in block
    return [line.strip() for line in match[2].splitlines()] if match[1] == '|' else [match[1]]


class SparseCheckoutTest(unittest.TestCase):
    def test_workflow_patterns_preserve_job_inputs_and_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE)
            files = ['project.godot', 'export_presets.cfg', 'README.md', 'docs/ci-performance.md',
                     'assets/sector/README.md', 'scripts/flight_session.gd', 'scripts/sector.gd',
                     '.github/workflows/validate.yml', 'assets/runtime.svg', 'tools/ci-deploy.py',
                     'tools/import-cache.py', 'tools/check-game.py', 'tools/check-suites.json',
                     'tests/ci_performance_test.py', 'tests/docs_consistency_test.py',
                     'tests/ci_packaging_test.py', 'tests/network_test.gd']
            files += ['docs/sector-art/.gdignore', 'docs/sector-art/reference.png']
            for name in files:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('fixture')
            git('init', '-q')
            git('add', '.')
            git('-c', 'user.name=CI', '-c', 'user.email=ci@example.test', 'commit', '-qm', 'fixture')
            for job in ('changes', 'linux-server', 'windows-tests', 'windows', 'release'):
                with self.subTest(job=job):
                    patterns = checkout_patterns(job)
                    if patterns is None:
                        git('sparse-checkout', 'disable')
                    else:
                        git('sparse-checkout', 'set', '--no-cone', *patterns)
                    present = {name for name in files if (root / name).is_file()}
                    if job == 'changes':
                        expected = {
                            'README.md', 'docs/ci-performance.md', 'assets/sector/README.md',
                            'scripts/flight_session.gd', 'tests/network_test.gd',
                            'tests/ci_performance_test.py', 'tests/docs_consistency_test.py',
                            'tools/ci-deploy.py', 'tools/import-cache.py', 'tools/check-game.py',
                            'tools/check-suites.json',
                        }
                    elif job == 'release':
                        expected = {'tools/ci-deploy.py'}
                    else:
                        expected = set(files)
                    self.assertEqual(present, expected)
                    # Packaging archives the revision independently of the working checkout.
                    self.assertIn(b'assets/runtime.svg', git('archive', '--format=tar', 'HEAD'))


@unittest.skipUnless(BASH, "Bash is required to exercise the Windows gate")
class WindowsGateTest(unittest.TestCase):
    def test_only_complete_plans_can_reach_packaging(self):
        windows = workflow_job('windows')
        self.assertIn('needs: [changes, windows-tests]', windows)
        self.assertIn('if: always() && !cancelled()', windows)
        gate = windows.split('Verify Windows test dependencies', 1)[1].split('run: |\n', 1)[1].split('\n      - ', 1)[0]
        for state, expected in [
                ('success/false/docs/skipped', True), ('success/true/single/skipped', True),
                ('success/true/sharded/success', True), ('success/true/sharded/skipped', False),
                ('success/true/sharded/failure', False), ('success/true/sharded/cancelled', False),
                ('success/true/sharded/', False), ('failure/false/docs/skipped', False),
                ('success/true/docs/skipped', False), ('success/true//skipped', False)]:
            with self.subTest(state=state):
                env = dict(zip(('CHANGES', 'BUILD', 'PLAN', 'TESTS'), state.split('/')))
                result = subprocess.run([BASH, '-c', gate], env={**os.environ, **env}, capture_output=True)
                self.assertEqual(result.returncode == 0, expected, result.stderr)

    def test_shards_have_distinct_indices_and_cannot_publish(self):
        tests = workflow_job('windows-tests')
        indices = json.loads(re.search(r'^        shard: (.+)$', tests, re.M)[1])
        self.assertEqual(sorted(indices), list(range(1, len(indices) + 1)))
        self.assertIn('check --shard ${{ matrix.shard }}/${{ strategy.job-total }}', tests)
        self.assertIn('fail-fast: false', tests)
        self.assertNotIn('actions/cache@', tests)
        self.assertNotIn('actions/cache/save@', tests)
        self.assertNotIn('actions/upload-artifact@', tests)


@unittest.skipUnless(BASH, "Bash is required to exercise Linux packaging")
class PackagingTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "tools").mkdir()
        shutil.copyfile(ROOT / "tools/deploy-server.sh", self.root / "tools/deploy-server.sh")
        shutil.copyfile(ROOT / "tools/import-cache.py", self.root / "tools/import-cache.py")
        (self.root / "project.godot").write_text('config_version=5\n')
        # The fake checker proves which files and cache the real helper provides.
        (self.root / "tools/server.sh").write_text('''#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
if [[ "$1" == setup ]]; then
  test -f .tools/godot-linux/pinned.zip
elif [[ "$1" == build ]]; then
  echo built >> "$CHECK_CALLS"
  [[ "${FAIL_BUILD:-0}" == 0 ]] || exit 8
  mkdir -p build/linux
  echo executable > build/linux/DorbitServer.x86_64
  echo exported > build/linux/DorbitServer.pck
  echo notices > build/linux/THIRD_PARTY_NOTICES.txt
  echo template > .tools/godot-linux/linux_release.x86_64
else
  test "$(cat source.txt)" = committed
  echo checked >> "$CHECK_CALLS"
  [[ "${FAIL_CHECK:-0}" == 0 ]] || exit 9
  mkdir -p .godot/imported
  if [[ "${EXPECT_CACHE:-0}" == 1 ]]; then test -f .godot/imported/seed; fi
  echo imported > .godot/imported/result
fi
''', encoding="utf-8", newline="\n")
        for name in ("tools/run_server.py", "tools/pilots.py", "tools/check-server-export.py", "deploy/dorbit.service",
                     "assets/ships/catalog.json", "assets/skylab/balance-v1.json", "assets/ui/fonts/OFL.txt"):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("fixture")
        (self.root / "source.txt").write_text("committed")
        self.git("init", "-q")
        self.git("config", "core.autocrlf", "false")
        self.git("add", "tools", "source.txt", "assets", "deploy", "project.godot")
        self.git("-c", "user.name=CI", "-c", "user.email=ci@example.test", "commit", "-qm", "fixture")
        self.sha = self.git("rev-parse", "HEAD").strip()
        (self.root / "source.txt").write_text("dirty checkout must not enter release")
        tools = self.root / ".tools/godot-linux"
        tools.mkdir(parents=True)
        (tools / "pinned.zip").write_bytes(b"fixture archive")
        self.calls = self.root / "calls"
        self.cache = self.root / "cache"
        self.env = dict(os.environ, CHECK_CALLS=self.calls.as_posix(),
                        DORBIT_IMPORT_CACHE=self.cache.as_posix())

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def package(self):
        return subprocess.run([BASH, "tools/deploy-server.sh", self.sha], cwd=self.root,
                              env=self.env, capture_output=True, text=True)

    def test_checks_committed_release_once_and_publishes_cold_cache(self):
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        release = self.root / "build/server-releases" / self.sha
        self.assertFalse((release / "source.txt").exists(), "Raw source must not enter the deployed release")
        self.assertFalse((release / ".godot").exists())
        self.assertFalse((release / ".tools").exists())
        self.assertEqual((release / "runtime/DorbitServer.pck").read_text().strip(), "exported")
        self.assertTrue((release / "tools/run_server.py").is_file())
        self.assertTrue((release / "deploy/dorbit.service").is_file())
        self.assertTrue((release / "assets/skylab/balance-v1.json").is_file())
        self.assertEqual((release / "REVISION").read_text().strip(), self.sha)
        self.assertEqual(self.calls.read_text().splitlines(), ["checked", "built"])
        self.assertEqual((self.cache / "result").read_text().strip(), "imported")
        self.assertNotEqual(self.package().returncode, 0, "Existing releases must not be overwritten")

    def test_seeds_imports_and_refreshes_cache_after_success(self):
        self.cache.mkdir()
        (self.cache / "seed").write_text("cached")
        self.env["EXPECT_CACHE"] = "1"
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue((self.cache / "result").is_file())

    def test_failed_check_publishes_neither_release_nor_cache(self):
        self.env["FAIL_CHECK"] = "1"
        self.assertNotEqual(self.package().returncode, 0)
        self.assertFalse((self.root / "build/server-releases" / self.sha).exists())
        self.assertFalse(self.cache.exists())
        self.assertEqual(list((self.root / "build/server-releases").glob(".prepare.*")), [])

    def test_failed_export_publishes_neither_release_nor_cache(self):
        self.env["FAIL_BUILD"] = "1"
        self.assertNotEqual(self.package().returncode, 0)
        self.assertFalse((self.root / "build/server-releases" / self.sha).exists())
        self.assertFalse(self.cache.exists())

    def test_validated_cache_captures_only_after_success(self):
        self.env["DORBIT_VALIDATED_IMPORT_CACHE"] = self.cache.as_posix()
        aliens = self.root / "aliens"
        self.env["DORBIT_ALIEN_IMPORT_CACHE"] = aliens.as_posix()
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        manifest = json.loads((self.cache / "manifest.json").read_text())
        self.assertEqual(manifest["version"], 2)
        self.assertEqual(json.loads((aliens / "manifest.json").read_text())["context"], manifest["context"])
        self.assertIn("IMPORT CACHE: reused", result.stdout)
        self.assertIn("IMPORT CACHE: captured", result.stdout)

    def test_failed_build_does_not_publish_validated_cache(self):
        self.env["DORBIT_VALIDATED_IMPORT_CACHE"] = self.cache.as_posix()
        aliens = self.root / "aliens"
        self.env["DORBIT_ALIEN_IMPORT_CACHE"] = aliens.as_posix()
        self.env["FAIL_BUILD"] = "1"
        self.assertNotEqual(self.package().returncode, 0)
        self.assertFalse(self.cache.exists())
        self.assertFalse(aliens.exists())


@unittest.skipUnless(BASH, "Bash is required to exercise Linux checks")
class TimingTest(unittest.TestCase):
    def test_zero_exit_godot_error_still_fails_and_is_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "tools").mkdir()
            shutil.copyfile(ROOT / "tools/server.sh", root / "tools/server.sh")
            engine = root / ".tools/godot-linux/Godot_v4.7.2-stable_linux.x86_64"
            engine.parent.mkdir(parents=True)
            engine.write_text('#!/usr/bin/env bash\necho "SCRIPT ERROR: fixture"\nexit 0\n', newline="\n")
            engine.chmod(0o755)
            summary = root / "summary.md"
            result = subprocess.run([BASH, "tools/server.sh", "check"], cwd=root,
                                    env=dict(os.environ, GITHUB_STEP_SUMMARY=summary.as_posix()),
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("TIMING:", result.stdout)
            self.assertIn("(exit 1)", result.stdout)
            self.assertIn("--editor --import", summary.read_text())
            self.assertIn("| 1 |", summary.read_text())


@unittest.skipUnless(BASH, "Bash is required to exercise the packaged service entry point")
class ExportedLauncherTest(unittest.TestCase):
    def test_packaged_runtime_skips_import_and_incomplete_release_fails_closed(self):
        with tempfile.TemporaryDirectory(prefix="dorbit package ") as directory:
            root = Path(directory)
            (root / "tools").mkdir()
            (root / "runtime").mkdir()
            shutil.copyfile(ROOT / "tools/server.sh", root / "tools/server.sh")
            (root / "tools/run_server.py").write_text("import json, sys; print(json.dumps(sys.argv[1:]))")
            binary = root / "runtime/DorbitServer.x86_64"
            binary.write_text("#!/usr/bin/env bash\nexit 0\n", newline="\n")
            binary.chmod(0o755)
            pack = root / "runtime/DorbitServer.pck"
            pack.write_text("fixture")
            result = subprocess.run([BASH, "tools/server.sh", "run", "--port=24568"], cwd=root,
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            args = json.loads(result.stdout)
            self.assertTrue(args[0].endswith("runtime/DorbitServer.x86_64"))
            self.assertNotIn("--path", args)
            self.assertNotIn("--import", args)
            self.assertEqual(args[-3:], ["--", "--server", "--port=24568"])
            pack.unlink()
            (root / "project.godot").write_text("fallback must not run")
            failed = subprocess.run([BASH, "tools/server.sh", "run"], cwd=root,
                                    capture_output=True, text=True)
            self.assertNotEqual(failed.returncode, 0)
            self.assertIn("Incomplete exported server", failed.stderr)


if __name__ == "__main__":
    unittest.main()
