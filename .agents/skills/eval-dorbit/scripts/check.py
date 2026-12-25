"""Request a check from the local evaluation coordinator, without network access."""

import json
from pathlib import Path
import sys
import time
import uuid


def request(names):
    root = Path(__file__).resolve().parent
    if (root / "exercise.json").is_file() and names != ["--list"]:
        sys.dont_write_bytecode = True
        from exercise import run
        names = run(root, names)
    ticket = uuid.uuid4().hex
    pending = root / (ticket + ".pending")
    reply = root / (ticket + ".reply")
    pending.write_text(json.dumps(names), encoding="utf-8")
    pending.rename(root / (ticket + ".request"))
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if reply.exists():
            # A Windows file scanner can briefly lock a newly published reply.
            # Retry this ticket only. Reposting would duplicate a completed run.
            try:
                result = json.loads(reply.read_text(encoding="utf-8"))
                reply.unlink()
            except PermissionError:
                time.sleep(0.05)
                continue
            if "error" in result:
                sys.exit(result["error"])
            print(result["output"])
            return
        time.sleep(0.05)
    sys.exit("Coordinator unavailable. Report this to the session host.")


if __name__ == "__main__":
    request(sys.argv[1:])
