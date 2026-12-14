"""Exercise the Windows launch boundary without opening a game window."""
from pathlib import Path
import subprocess
import sys
import unittest


LAUNCHER = Path(__file__).resolve().parents[1] / "tools/background.py"
PROBE = """
import ctypes as ct
import os
import sys
user = ct.windll.user32
user.GetThreadDesktop.restype = ct.c_void_p
desktop = user.GetThreadDesktop(ct.windll.kernel32.GetCurrentThreadId())
name = ct.create_unicode_buffer(256)
if not user.GetUserObjectInformationW(ct.c_void_p(desktop), 2, name, ct.sizeof(name), None):
    raise ct.WinError()
print(name.value)
print(sys.argv[1])
print(os.environ["APPDATA"])
print("diagnostic", file=sys.stderr)
sys.exit(17)
"""


@unittest.skipUnless(sys.platform == "win32", "Windows desktops")
class BackgroundTest(unittest.TestCase):
    def test_cancelling_launcher_stops_hidden_process(self):
        import _winapi

        child = "import os, time; print(os.getpid(), flush=True); time.sleep(30)"
        with subprocess.Popen([sys.executable, LAUNCHER, sys.executable, "-c", child],
                              stdout=subprocess.PIPE) as launcher:
            pid = int(launcher.stdout.readline())
            handle = _winapi.OpenProcess(0x100000, False, pid)  # SYNCHRONIZE
            try:
                launcher.kill()
                self.assertEqual(_winapi.WaitForSingleObject(handle, 5000), 0)
            finally:
                _winapi.CloseHandle(handle)

    def test_isolated_desktop_profile_and_process_output(self):
        result = subprocess.run(
            [sys.executable, LAUNCHER, "--temporary-profile", sys.executable, "-c", PROBE, "two words"],
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(result.returncode, 17, result.stderr)
        desktop, argument, profile = result.stdout.splitlines()
        self.assertRegex(desktop, r"^Dorbit-[0-9a-f]{32}$")
        self.assertEqual(argument, "two words")
        self.assertIn("diagnostic", result.stderr)
        self.assertTrue(Path(profile).name.startswith("dorbit-render-"))
        self.assertFalse(Path(profile).exists())
