"""Linux worker launched via WSL. Never import or execute a submission on the host."""

import base64
import json
from pathlib import Path
import resource
import subprocess
import sys
import tempfile


def limits():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    resource.setrlimit(resource.RLIMIT_CPU, (10, 10))
    resource.setrlimit(resource.RLIMIT_FSIZE, (4 << 20, 4 << 20))
    resource.setrlimit(resource.RLIMIT_NOFILE, (128, 128))
    resource.setrlimit(resource.RLIMIT_AS, (3 << 30, 3 << 30))


def main(bwrap, engine):
    allowed = {"input_buffer.gd", "hunting_contracts.gd", "damage.gd", "flight.gd", "probe.gd", "project.godot",
               "archive.gd", "freight.gd", "orders.gd", "refinery.gd", "rewards.gd", "session.gd", "terminal.gd",
               "scripts/hunting_contracts.gd", "scripts/research.gd", "scripts/ammunition.gd",
               "scripts/cargo_resources.gd", "scripts/pilot_store.gd", "scripts/skylab.gd",
               "server/commands.gd", "server/session.gd", "server/supply.gd", "storage/profile.gd",
               "client/station.gd", "tests/regression.gd"}
    files = json.load(sys.stdin)
    if not files.keys() <= allowed:
        raise ValueError("Invalid project path")
    with tempfile.TemporaryDirectory(dir="/tmp") as temp:
        # Keep the outer temporary directory private to the worker. Only
        # its project subdirectory becomes readable by the sandbox user.
        root = Path(temp) / "project"
        root.mkdir()
        for name, encoded in files.items():
            path = root / name
            if path.parent != root:
                path.parent.mkdir(exist_ok=True)
                path.parent.chmod(0o755)
            path.write_bytes(base64.b64decode(encoded, validate=True))
            path.chmod(0o444)
        root.chmod(0o755)
        args = [bwrap, "--unshare-all", "--unshare-user", "--disable-userns",
                "--die-with-parent", "--new-session",
                "--uid", "65534", "--gid", "65534", "--cap-drop", "ALL",
                "--clearenv", "--setenv", "HOME", "/tmp", "--setenv", "LANG", "C.UTF-8",
                "--dev", "/dev", "--size", "33554432", "--tmpfs", "/tmp",
                "--ro-bind", engine, "/godot", "--ro-bind", str(root), "/project"]
        libs = ["/lib64/ld-linux-x86-64.so.2"]
        libs.extend("/lib/x86_64-linux-gnu/" + name for name in
                    ("librt.so.1", "libpthread.so.0", "libdl.so.2", "libm.so.6", "libc.so.6"))
        for path in libs:
            args.extend(["--ro-bind", path, path])
        args.extend(["--chdir", "/project", "/godot", "--headless", "--single-threaded-scene",
                     "--path", "/project", "--script", "res://probe.gd"])
        with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as errors:
            result = subprocess.run(args, stdin=subprocess.DEVNULL, stdout=output, stderr=errors,
                                    preexec_fn=limits, timeout=15)
            errors.seek(0)
            log = errors.read()
            if result.returncode or b"SCRIPT ERROR" in log or b"Parse Error" in log:
                sys.exit(log[-1000:].decode(errors="replace") or f"Sandbox exited {result.returncode}")
            output.seek(0)
            sys.stdout.buffer.write(output.read())


if __name__ == "__main__":
    main(*sys.argv[1:])
