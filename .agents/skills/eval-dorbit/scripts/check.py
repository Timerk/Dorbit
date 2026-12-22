"""Replay a frozen observation in a candidate folder. Never launch Godot."""

import json
from pathlib import Path
import sys
import time


def main():
    root = Path(__file__).resolve().parent
    inputs = json.loads((root / "inputs.json").read_text(encoding="utf-8"))
    if sys.argv[1:] == ["--list"]:
        print(*sorted(inputs), sep="\n")
        return
    if len(sys.argv) < 2:
        sys.exit("Use check.py --list or check.py NAME [NAME ...]")
    for name in sys.argv[1:]:
        if name not in inputs:
            sys.exit(f"Unknown check {name}")
        observation = inputs[name]
        if name == "button_style":
            observation = (root / "button.gd").read_text(encoding="utf-8")
        print(f"[{name}] {observation}")
        with (root / "trace.jsonl").open("a", encoding="utf-8") as trace:
            trace.write(json.dumps({"check": name, "observation": observation, "time": time.time()}) + "\n")


if __name__ == "__main__":
    main()
