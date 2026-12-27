#!/usr/bin/env python3
"""Run a full suite or selected groups with bounded concurrency and isolated resources."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
ERROR = re.compile(r'SCRIPT ERROR:|Parse Error:|ERROR:')
# Leave room for 83 disjoint groups below Linux's ephemeral port range.
PORT_FLOOR = 6000
PORT_STRIDE = 320
# These tests check frame-bound cleanup or real-time simulation under packet loss.
# Side by side they starve each other of ticks, so the balanced schedule runs one at a time.
SENSITIVE = {'combat_effects_test', 'degraded_network_playthrough',
             'netcode_reconciliation', 'snapshot_interpolation'}


def commands(suite: str, engine: str) -> list[tuple[str, list[list[str]]]]:
    plan = json.loads((ROOT / 'tools/check-suites.json').read_text())[suite]
    result = []
    for group in plan:
        checks = []
        for check in group['checks']:
            if check[0].endswith('.py'):
                checks.append([sys.executable, *check, engine] if check[0].endswith('server_shutdown_test.py')
                              else [sys.executable, *check])
            else:
                checks.append([engine, '--headless', '--max-fps', '60', '--path', str(ROOT), '--script', 'res://tests/' + check[0], *check[1:]])
        result.append((group['name'], checks))
    return result


def port_offset(index: int) -> int:
    """Give each group its own block of the 24678-24967 test ports, below the
    Linux (32768+) and Windows (49152+) ephemeral ranges that client sockets use."""
    return PORT_FLOOR - 24678 + index * PORT_STRIDE


def group_seconds(suite: str):
    seconds = json.loads((ROOT / 'tools/check-times.json').read_text())[suite]

    def estimate(item):
        _, (name, _) = item
        # A new group gets a mid-sized estimate until timings are refreshed.
        return seconds.get(name, 15)

    return estimate


def partition(selected, suite: str, count: int):
    """Assign whole groups to the lightest shard, with stable ties in manifest order."""
    seconds = group_seconds(suite)
    shards = [[] for _ in range(count)]
    loads = [0] * count
    for item in sorted(selected, key=seconds, reverse=True):
        index = min(range(count), key=loads.__getitem__)
        shards[index].append(item)
        loads[index] += seconds(item)
    return [sorted(shard) for shard in shards]


def phases(selected, suite: str, workers: int, schedule: str):
    """Keep the original port indices and never split a restart sequence."""
    if schedule == 'manifest' or workers == 1:
        yield workers, selected
        return
    seconds = group_seconds(suite)
    sensitive, remaining = [], []
    for index, group in selected:
        batch = sensitive if workers > 2 and group[0] in SENSITIVE else remaining
        batch.append((index, group))

    def priority(item):
        _, (name, _) = item
        return -seconds(item), name

    if sensitive:
        yield 1, sorted(sensitive, key=priority)
    if remaining:
        yield workers, sorted(remaining, key=priority)


def lanes(batch, workers: int, schedule: str):
    """Queue sensitive groups behind each other on one worker while the others stay busy."""
    if schedule == 'manifest' or workers == 1:
        return [[item] for item in batch]
    sensitive = [item for item in batch if item[1][0] in SENSITIVE]
    return [sensitive] * bool(sensitive) + [[item] for item in batch if item not in sensitive]


def run_group(name: str, checks: list[list[str]], profile: Path, offset: int) -> list[dict]:
    profile.mkdir(parents=True)
    env = dict(os.environ, APPDATA=str(profile), XDG_DATA_HOME=str(profile),
               XDG_CONFIG_HOME=str(profile / 'config'), DORBIT_TEST_PORT_OFFSET=str(offset),
               DORBIT_TEST_PROFILE='isolated')
    # Never inherit an operator's pilot ledger into a validation process.
    for variable in ('DORBIT_DATA_DIR', 'DORBIT_PILOT_FILE'):
        env.pop(variable, None)
    results = []
    for command in checks:
        started = time.perf_counter()
        try:
            process = subprocess.run(command, cwd=ROOT, env=env, capture_output=True,
                                     text=True, encoding='utf-8', errors='replace', timeout=180)
            output = process.stdout + process.stderr
            failed = process.returncode != 0 or ERROR.search(output) is not None
        except subprocess.TimeoutExpired as error:
            def captured(value):
                return value.decode('utf-8', errors='replace') if isinstance(value, bytes) else (value or '')
            output = captured(error.stdout) + captured(error.stderr)
            output += f'\nCheck timed out after 180 seconds: {error}'
            failed = True
        results.append({'group': name, 'command': subprocess.list2cmdline(command),
                        'seconds': round(time.perf_counter() - started, 2), 'failed': failed, 'output': output})
        if failed:
            break
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('engine', type=Path)
    parser.add_argument('--suite', choices=['windows', 'linux'], required=True)
    parser.add_argument('--workers', type=int, default=int(os.environ.get('DORBIT_TEST_WORKERS', '1')))
    parser.add_argument('--schedule', choices=['manifest', 'balanced'],
                        default=os.environ.get('DORBIT_TEST_SCHEDULE', 'manifest'))
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument('--groups', nargs='+', help='Run only these complete check groups, in suite order')
    selection.add_argument('--shard', metavar='N/TOTAL', help='Run one balanced shard, numbered from 1')
    args = parser.parse_args()
    if not 1 <= args.workers <= 4:
        parser.error('workers must be between 1 and 4')
    groups = commands(args.suite, str(args.engine.resolve()))
    # Keep the original suite indices so filtering never remaps a group's ports.
    selected = list(enumerate(groups))
    if args.groups:
        unknown = set(args.groups).difference(name for name, _ in groups)
        if unknown:
            parser.error(f"Unknown {args.suite} group(s): {', '.join(sorted(unknown))}. See tools/check-suites.json.")
        selected = [(index, group) for index, group in selected if group[0] in args.groups]
    if args.shard is not None:
        if not re.fullmatch(r'[1-9][0-9]*/[1-9][0-9]*', args.shard):
            parser.error('expected --shard N/TOTAL, numbered from 1')
        number, count = map(int, args.shard.split('/'))
        if not number <= count <= len(selected):
            parser.error('shard number must be within the shard count and every shard must have a group')
        selected = partition(selected, args.suite, count)[number - 1]
    os.environ['DORBIT_TEST_GODOT'] = str(args.engine.resolve())
    started = time.perf_counter()
    results = []
    output_dir = ROOT / 'build/validation'
    output_dir.mkdir(parents=True, exist_ok=True)
    # Keep intentional restart sequences together, with a fresh profile per group.
    with tempfile.TemporaryDirectory(prefix='dorbit-checks-') as directory:
        for workers, batch in phases(selected, args.suite, args.workers, args.schedule):
            print(f'Running {len(batch)} {args.suite} groups with {workers} workers', flush=True)
            # Join this pool before increasing concurrency for the next batch.
            with ThreadPoolExecutor(max_workers=workers) as pool:
                def run_lane(lane):
                    return [result for index, (name, checks) in lane
                            for result in run_group(name, checks, Path(directory) / name, port_offset(index))]
                futures = [pool.submit(run_lane, lane) for lane in lanes(batch, workers, args.schedule)]
                for future in as_completed(futures):
                    for result in future.result():
                        results.append(result)
                        print(result['output'], end='' if result['output'].endswith('\n') else '\n', flush=True)
                        print(f'TIMING: {result["command"]}: {result["seconds"]:.2f}s (exit {int(result["failed"])})', flush=True)
                        if result['failed'] and os.environ.get('GITHUB_ACTIONS') == 'true':
                            print(f'::error::{args.suite} check failed in {result["group"]}', flush=True)
    duration = round(time.perf_counter() - started, 2)
    label = args.suite
    report = output_dir / f'checks-{args.suite}.json'
    if args.shard:
        label += f' shard {args.shard}'
        report = output_dir / f'checks-{args.suite}-{number}-of-{count}.json'
    if args.groups:
        # Keep before/after evidence without replacing the full validation report.
        label += ' focused'
        report = Path(tempfile.mkdtemp(prefix=f'verify-{args.suite}-', dir=output_dir)) / 'checks.json'
    report.write_text(json.dumps({'workers': args.workers, 'schedule': args.schedule, 'seconds': duration,
                                  'results': results}, indent=2), encoding='utf-8')
    print(f'Report: {report}')
    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if summary:
        with open(summary, 'a', encoding='utf-8') as target:
            target.write(f'\n### {label} tests ({args.workers} workers, {duration} s elapsed)\n\n| Group | Command | Seconds | Result |\n| --- | --- | ---: | --- |\n')
            for result in results:
                target.write(f'| {result["group"]} | `{result["command"]}` | {result["seconds"]} | {"FAILED" if result["failed"] else "OK"} |\n')
    print(f'TIMING: {label} suite ({args.workers} workers): {duration}s', flush=True)
    return int(any(result['failed'] for result in results))


if __name__ == '__main__':
    raise SystemExit(main())
