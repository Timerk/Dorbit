#!/usr/bin/env python3
"""Reuse only imports whose source, settings, dependencies and context match."""
import argparse
from collections import Counter
from contextlib import contextmanager
import errno
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import time
from urllib.parse import unquote

VERSION = 2
EXTENSIONS = {'.png', '.jpg', '.jpeg', '.svg', '.webp', '.glb', '.gltf', '.ogg', '.wav', '.mp3', '.ttf', '.otf', '.hdr', '.exr'}


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def context(project: Path) -> str:
    # Web playback latency affects the worklet queue, not imported audio.
    # Defer the header so a latency-only section matches pre-audio manifests.
    lines = []
    section = ''
    pending_audio = False
    for raw in (project / 'project.godot').read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith(';'):
            continue
        if line.startswith('['):
            section = line
            pending_audio = section == '[audio]'
            if pending_audio:
                continue
        if section == '[application]' and line.startswith('run/flush_stdout_on_print='):
            continue
        if section == '[audio]' and line.startswith('driver/output_latency.web='):
            continue
        if pending_audio:
            lines.append('[audio]')
            pending_audio = False
        lines.append(line)
    settings = '\n'.join(lines)
    return digest(f'{VERSION}\n{sys.platform}\nGodot-4.7.2\n{settings}'.encode())


def dependencies(project: Path, path: Path, seen: set[Path]) -> list[tuple[str, str]]:
    path = path.resolve()
    if not path.is_relative_to(project) or path in seen:
        return []
    seen.add(path)
    if not path.is_file() or path.is_symlink():
        return [(path.relative_to(project).as_posix(), 'missing')]
    data = path.read_bytes()
    result = [(path.relative_to(project).as_posix(), digest(data))]
    if path.suffix in {'.gd', '.import', '.gltf', '.tscn', '.tres'}:
        text = data.decode('utf-8')
        for reference in re.findall(r"res://([^\"'\n]+)", text):
            if not reference.startswith('.godot/'):
                result += dependencies(project, project / reference, seen)
    if path.suffix in {'.gltf', '.glb'}:
        try:
            if path.suffix == '.glb':
                length = struct.unpack_from('<I', data, 12)[0]
                document = json.loads(data[20:20 + length])
            else:
                document = json.loads(data)
            for reference in document.get('buffers', []) + document.get('images', []):
                uri = reference.get('uri', '')
                if uri and not uri.startswith('data:'):
                    dependency = path.parent / unquote(uri)
                    result += dependencies(project, dependency, seen)
                    metadata = Path(str(dependency) + '.import')
                    if metadata.is_file():
                        result += dependencies(project, metadata, seen)
        except (ValueError, struct.error):
            pass  # Godot reports malformed assets during the mandatory import.
    return result


def inputs(project: Path) -> dict:
    resources = {}
    for path in sorted((project / 'assets').rglob('*')):
        if not path.is_file() or path.is_symlink() or path.suffix == '.import':
            continue
        metadata = Path(str(path) + '.import')
        if path.suffix not in EXTENSIONS and not metadata.is_file():
            continue
        values = dependencies(project, path, set())
        if metadata.is_file():
            # Preserve every import parameter; each OS uses its own cache.
            values += dependencies(project, metadata, set())
        else:
            values.append((metadata.relative_to(project).as_posix(), 'missing'))
        resources[path.relative_to(project).as_posix()] = digest(json.dumps(sorted(values)).encode())
    return {'version': VERSION, 'context': context(project), 'resources': resources}


def partitions(snapshot: dict) -> tuple[dict, dict]:
    """Keep the original context and full dependency fingerprints in both keys."""
    general, aliens = {}, {}
    for source, fingerprint in snapshot['resources'].items():
        bucket = aliens if source.startswith('assets/aliens/') else general
        bucket[source] = fingerprint
    return dict(snapshot, resources=general), dict(snapshot, resources=aliens)


def cache_key(snapshot: dict) -> str:
    return digest(json.dumps(snapshot, sort_keys=True).encode())


def read_manifest(cache: Path) -> dict:
    try:
        manifest = json.loads((cache / 'manifest.json').read_text())
        return manifest if isinstance(manifest, dict) and manifest.get('version') == VERSION and isinstance(manifest.get('entries'), dict) else {}
    except (OSError, ValueError):
        return {}


def safe_output(name: str) -> bool:
    return isinstance(name, str) and bool(name) and Path(name).name == name and '/' not in name and '\\' not in name and name not in {'.', '..'}


def import_directory(project: Path) -> Path:
    imported = project / '.godot/imported'
    if imported.is_symlink() or imported.resolve() != project / '.godot/imported':
        raise ValueError('Imported resources must be inside the project')
    imported.mkdir(parents=True, exist_ok=True)
    return imported


def restore(imported: Path, cache: Path, current: dict, alien_cache: Path | None = None) -> int:
    def matching_entries(directory):
        manifest = read_manifest(directory)
        return manifest['entries'] if manifest.get('context') == current['context'] else {}

    general = matching_entries(cache)
    aliens = matching_entries(alien_cache) if alien_cache else {}
    reused = 0
    restored_bytes = 0
    misses = Counter()
    for source, fingerprint in current['resources'].items():
        # A v2 fallback from before the split can still seed both partitions.
        use_alien = source.startswith('assets/aliens/') and source in aliens
        entry = (aliens if use_alien else general).get(source, {})
        directory = (alien_cache if use_alien else cache) / 'imported'
        parts = Path(source).parts
        kind = (parts[1] if len(parts) > 2 else 'assets') + Path(source).suffix
        misses[kind] += 1
        if not isinstance(entry, dict):
            continue
        outputs = entry.get('outputs', {})
        if entry.get('fingerprint') != fingerprint or not isinstance(outputs, dict) or not outputs:
            continue
        if not all(safe_output(name) and (directory / name).is_file()
                   and not (directory / name).is_symlink()
                   and digest((directory / name).read_bytes()) == expected
                   for name, expected in outputs.items()):
            continue
        for name in outputs:
            shutil.copyfile(directory / name, imported / name)
            restored_bytes += (imported / name).stat().st_size
        misses[kind] -= 1
        reused += 1
    print(f'IMPORT CACHE: reused {reused}/{len(current["resources"])} resources', flush=True)
    print(f'IMPORT CACHE: {restored_bytes} bytes restored, misses by directory and type: {dict(+misses)}', flush=True)
    return reused


def prepare(project: Path, cache: Path, alien_cache: Path | None = None) -> dict:
    current = inputs(project)
    imported = import_directory(project)
    # Only CI resets existing outputs. Local worktrees never call prepare.
    for path in imported.iterdir():
        if path.is_file() or path.is_symlink():
            path.unlink()
    restore(imported, cache, current, alien_cache)
    (project / '.godot/ci-import-inputs.json').write_text(json.dumps(current), encoding='utf-8')
    return current


def capture(project: Path, cache: Path, snapshot=None) -> dict:
    if snapshot is None:
        snapshot = json.loads((project / '.godot/ci-import-inputs.json').read_text())
    target = cache / 'imported'
    target.mkdir(parents=True, exist_ok=True)
    if target.is_symlink() or target.resolve() != cache / 'imported':
        raise ValueError('Cache outputs must be inside the cache directory')
    # Drop old outputs, including removed resources; cache keys remain immutable.
    for path in target.iterdir():
        if path.is_file() or path.is_symlink():
            path.unlink()
    # Index once. A glob per resource repeatedly enumerates the same directory.
    by_prefix = {}
    for path in (project / '.godot/imported').iterdir():
        match = re.match(r'^(.+-[a-f0-9]{32}\.)', path.name)
        if match and not path.is_symlink() and path.is_file():
            by_prefix.setdefault(match[1], []).append(path)
    entries = {}
    for source, fingerprint in snapshot['resources'].items():
        resource = 'res://' + source
        prefix = Path(source).name + '-' + hashlib.md5(resource.encode()).hexdigest() + '.'
        outputs = {}
        for path in by_prefix.get(prefix, []):
            shutil.copyfile(path, target / path.name)
            outputs[path.name] = digest(path.read_bytes())
        if outputs:
            entries[source] = {'fingerprint': fingerprint, 'outputs': outputs}
    result = {'version': VERSION, 'context': snapshot['context'], 'entries': entries}
    # The manifest is written last; a failed build never calls capture.
    (cache / 'manifest.json').write_text(json.dumps(result, sort_keys=True), encoding='utf-8')
    print(f'IMPORT CACHE: captured {len(entries)} resources', flush=True)
    return result


@contextmanager
def cache_lock(cache: Path):
    """The OS releases the lock even if the worker exits during a cold import."""
    cache.mkdir(parents=True, exist_ok=True)
    with (cache / 'import.lock').open('a+b') as handle:
        if sys.platform == 'win32':
            import msvcrt
            handle.seek(0)
            waiting = False
            while True:
                try:
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError as error:
                    if error.errno != errno.EACCES:
                        raise
                    if not waiting:
                        print('IMPORT CACHE: waiting for another worktree', flush=True)
                        waiting = True
                    time.sleep(0.25)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def local_import(project: Path, cache: Path, run_import):
    """Share one cold build. Each worktree keeps private, writable engine files."""
    imported = import_directory(project)
    if any(imported.iterdir()):
        return run_import()
    with cache_lock(cache):
        if any(imported.iterdir()):
            raise RuntimeError('Another import started in this worktree')
        # A cold builder can take minutes. Hash after waiting so edits made in
        # the queue cannot restore an older version of an import hook.
        snapshot = inputs(project)
        if restore(imported, cache, snapshot) < len(snapshot['resources']):
            run_import()
            if inputs(project) == snapshot:
                capture(project, cache, snapshot)
            else:
                print('IMPORT CACHE: inputs changed during import, skipping publication')
            return
    # No writer needed. Other worktrees can restore while Godot finishes scanning.
    run_import()


def import_engine(project: Path, engine: str):
    result = subprocess.run([engine, '--headless', '--path', str(project), '--editor', '--import'],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    sys.stdout.buffer.write(result.stdout)
    sys.stdout.buffer.flush()
    if result.returncode or b'ERROR:' in result.stdout.upper():
        raise SystemExit(result.returncode or 1)


def local_cache(project: Path) -> Path:
    common = subprocess.check_output(['git', 'rev-parse', '--git-common-dir'], cwd=project, text=True)
    repo = os.path.normcase(str((project / common.strip()).resolve()))
    return Path(os.environ['LOCALAPPDATA']) / 'Dorbit' / 'import-cache' / digest(repo.encode())[:16]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('task', choices=['prepare', 'capture', 'key', 'keys', 'local'])
    parser.add_argument('--engine')
    parser.add_argument('--project', type=Path, default=Path.cwd())
    parser.add_argument('--cache', type=Path, default=Path('.ci/import-cache'))
    args = parser.parse_args()
    project, cache = args.project.resolve(), args.cache.resolve()
    alien_path = os.environ.get('DORBIT_ALIEN_IMPORT_CACHE')
    alien_cache = Path(alien_path).resolve() if alien_path else None
    if args.task == 'local':
        if not args.engine:
            parser.error('local requires --engine')
        local_import(project, local_cache(project), lambda: import_engine(project, args.engine))
    elif args.task == 'key':
        print(cache_key(inputs(project)))
    elif args.task == 'keys':
        general, aliens = partitions(inputs(project))
        print(f'key={cache_key(general)}')
        print(f'aliens={cache_key(aliens)}')
    elif args.task == 'prepare':
        prepare(project, cache, alien_cache)
    elif alien_cache:
        snapshot = json.loads((project / '.godot/ci-import-inputs.json').read_text())
        general, aliens = partitions(snapshot)
        capture(project, cache, general)
        capture(project, alien_cache, aliens)
    else:
        capture(project, cache)


if __name__ == '__main__':
    main()
