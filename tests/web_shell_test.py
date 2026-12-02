"""Every inline script in web/shell.html must parse, with the export's
placeholders filled in. A syntax error leaves the page stuck before Godot loads.
"""

import json
from pathlib import Path
import re
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
PLACEHOLDERS = {"$GODOT_CONFIG": "{}", "$GODOT_THREADS_ENABLED": "false"}


class ShellScriptsTest(unittest.TestCase):
    def test_inline_scripts_parse(self):
        node = shutil.which("node")
        if node is None:
            raise AssertionError("Node.js is required to check the page shell's scripts")
        shell = (ROOT / "web/shell.html").read_text(encoding="utf-8")
        scripts = re.findall(r"<script(?: id=\"[^\"]*\")?>\n(.*?)</script>", shell, re.S)
        self.assertGreaterEqual(len(scripts), 2, "web/shell.html should hold the shader hook and the loader")
        for name, value in PLACEHOLDERS.items():
            scripts = [script.replace(name, value) for script in scripts]
        harness = ("const vm = require('vm'); let data = ''; process.stdin.on('data', c => data += c);"
                   "process.stdin.on('end', () => { JSON.parse(data).forEach((code, i) => {"
                   " try { new vm.Script(code, { filename: 'shell-script-' + i + '.js' }); }"
                   " catch (e) { console.error(e.stack.split(String.fromCharCode(10)).slice(0, 3).join(' ')); process.exitCode = 1; } }); });")
        result = subprocess.run([node, "-e", harness], input=json.dumps(scripts), capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
