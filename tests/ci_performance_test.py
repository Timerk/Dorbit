"""Cache invalidation, test isolation/coverage, and documentation gating checks."""
from concurrent.futures import ThreadPoolExecutor
import importlib.util
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]


def module(name):
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), ROOT / 'tools' / f'{name}.py')
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


cache_tool = module('import-cache')
runner = module('check-game')
changes = module('ci-changes')


class CacheTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'project'
        self.root.mkdir()
        self.cache = Path(self.temp.name) / 'cache'
        (self.root / 'project.godot').write_text('config_version=5\n[application]\nconfig/name="Fixture"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
        (self.root / 'assets').mkdir()
        (self.root / 'tools').mkdir()
        (self.root / 'tools/import.gd').write_text('print("hook")\n')
        for name in ('a.glb', 'b.svg'):
            (self.root / 'assets' / name).write_bytes(b'source')
            hook = '\nimport_script/path="res://tools/import.gd"' if name.endswith('glb') else ''
            (self.root / 'assets' / (name + '.import')).write_text('[params]\nroot_scale=1.0' + hook)
        cache_tool.prepare(self.root, self.cache)
        for source in ('a.glb', 'b.svg'):
            prefix = source + '-' + hashlib.md5(('res://assets/' + source).encode()).hexdigest()
            for extension in ('.scn', '.md5'):
                (self.root / '.godot/imported' / (prefix + extension)).write_bytes(b'derived')
        cache_tool.capture(self.root, self.cache)

    def restored(self):
        cache_tool.prepare(self.root, self.cache)
        return sorted(p.name.split('-')[0] for p in (self.root / '.godot/imported').glob('*.scn'))

    def test_same_inputs_and_runtime_only_changes_reuse(self):
        project = self.root / 'project.godot'
        project.write_text(project.read_text().replace('config/name="Fixture"', 'config/name="Fixture"\nrun/flush_stdout_on_print=true'))
        (self.root / 'assets/README.md').write_text('New documentation')
        (self.root / 'game.gd').write_text('Changed runtime script')
        self.assertEqual(self.restored(), ['a.glb', 'b.svg'])

    def test_web_output_latency_keeps_pre_audio_cache(self):
        project = self.root / 'project.godot'
        original = project.read_text()
        for latency in (85, 42):
            audio = f'[audio]\n; Web worklet queue\ndriver/output_latency.web={latency}\n\n'
            project.write_text(original.replace('[rendering]', audio + '[rendering]'))
            self.assertEqual(self.restored(), ['a.glb', 'b.svg'])
        project.write_text(project.read_text().replace('[audio]', '[audio]\nnew_import_setting=true'))
        self.assertEqual(self.restored(), [])

    def test_output_latency_in_another_section_still_invalidates(self):
        project = self.root / 'project.godot'
        project.write_text(project.read_text() + 'driver/output_latency.web=85\n')
        self.assertEqual(self.restored(), [])

    def test_source_and_settings_invalidate_only_affected_asset(self):
        for filename in ('b.svg', 'b.svg.import'):
            with self.subTest(filename=filename):
                path = self.root / 'assets' / filename
                original = path.read_bytes()
                path.write_bytes(original + b' changed')
                self.assertEqual(self.restored(), ['a.glb'])
                path.write_bytes(original)

    def test_hook_and_its_dependencies_invalidate_scenes(self):
        (self.root / 'tools/import.gd').write_text("preload('res://tools/helper.gd')\n")
        helper = self.root / 'tools/helper.gd'
        helper.write_text('initial dependency')
        self.assertEqual(self.restored(), ['b.svg'])
        initial = cache_tool.inputs(self.root)['resources']['assets/a.glb']
        helper.write_text('changed dependency')
        self.assertNotEqual(cache_tool.inputs(self.root)['resources']['assets/a.glb'], initial)

    def test_external_gltf_images_and_their_import_settings(self):
        source = self.root / 'assets/external.gltf'
        source.write_text(json.dumps({'images': [{'uri': 'b.svg'}]}))
        initial = cache_tool.inputs(self.root)['resources']['assets/external.gltf']
        (self.root / 'assets/b.svg.import').write_text('[params]\nchanged=true')
        self.assertNotEqual(cache_tool.inputs(self.root)['resources']['assets/external.gltf'], initial)

    def test_renderer_change_invalidates_all(self):
        (self.root / 'project.godot').write_text('config_version=5\n[rendering]\nrenderer/rendering_method="forward_plus"')
        self.assertEqual(self.restored(), [])

    def test_corruption_and_unsafe_paths_are_not_restored(self):
        manifest = json.loads((self.cache / 'manifest.json').read_text())
        entry = manifest['entries']['assets/a.glb']
        output = next(iter(entry['outputs']))
        (self.cache / 'imported' / output).write_bytes(b'corrupted')
        self.assertEqual(self.restored(), ['b.svg'])
        entry['outputs'] = {'../escape': 'bad'}
        (self.cache / 'manifest.json').write_text(json.dumps(manifest))
        self.assertEqual(self.restored(), ['b.svg'])

    def test_missing_manifest_is_a_cold_cache(self):
        (self.cache / 'manifest.json').write_text('{invalid')
        self.assertEqual(self.restored(), [])

    def test_removed_asset_is_not_restored(self):
        (self.root / 'assets/b.svg').unlink()
        self.assertEqual(self.restored(), ['a.glb'])

    def test_split_keys_follow_dependencies_and_project_context(self):
        aliens = self.root / 'assets/aliens'
        aliens.mkdir()
        hull = aliens / 'ship.glb'
        hull.write_bytes(b'hull')
        (aliens / 'ship.glb.import').write_text('import_script/path="res://tools/import.gd"')

        def keys():
            return tuple(map(cache_tool.cache_key, cache_tool.partitions(cache_tool.inputs(self.root))))

        general, ships = keys()
        (self.root / 'assets/new-sector.png').write_bytes(b'texture')
        self.assertNotEqual(keys()[0], general)
        self.assertEqual(keys()[1], ships)
        general = keys()[0]
        hull.write_bytes(b'changed')
        self.assertEqual(keys()[0], general)
        self.assertNotEqual(keys()[1], ships)
        before = keys()
        (self.root / 'tools/import.gd').write_text('changed hook shared with a.glb')
        self.assertTrue(all(a != b for a, b in zip(before, keys())))
        before = keys()
        (self.root / 'project.godot').write_text('config_version=5\n')
        self.assertTrue(all(a != b for a, b in zip(before, keys())))

    def test_migrate_combined_cache_and_validate_each_partition(self):
        alien_cache = self.cache.parent / 'aliens'
        ship = 'assets/aliens/ship.glb'
        (self.root / ship).parent.mkdir()
        (self.root / ship).write_bytes(b'hull')
        imported = self.root / '.godot/imported'
        output = 'ship.glb-' + hashlib.md5(('res://' + ship).encode()).hexdigest() + '.scn'
        (imported / output).write_bytes(b'derived hull')
        cache_tool.capture(self.root, self.cache, cache_tool.inputs(self.root))

        def run(task):
            return subprocess.check_output(
                [sys.executable, cache_tool.__file__, task, '--project', self.root, '--cache', self.cache],
                env=dict(os.environ, DORBIT_ALIEN_IMPORT_CACHE=str(alien_cache)), text=True)

        self.assertRegex(run('keys'), r'^key=[a-f0-9]{64}\naliens=[a-f0-9]{64}\n$')
        self.assertIn('reused 3/3', run('prepare'))  # Previous combined fallback.
        run('capture')
        self.assertNotIn(ship, cache_tool.read_manifest(self.cache)['entries'])
        self.assertFalse((self.cache / 'imported' / output).exists())
        self.assertEqual(list(cache_tool.read_manifest(alien_cache)['entries']), [ship])
        (self.root / 'assets/new-sector.png').write_bytes(b'texture')
        self.assertIn('reused 3/4', run('prepare'))
        self.assertEqual((imported / output).read_bytes(), b'derived hull')
        (alien_cache / 'imported' / output).write_bytes(b'corrupt')
        self.assertIn('reused 2/4', run('prepare'))
        self.assertFalse((imported / output).exists())
        (alien_cache / 'imported' / output).write_bytes(b'derived hull')
        (self.root / ship).write_bytes(b'different hull')
        self.assertIn('reused 2/4', run('prepare'))
        self.assertFalse((imported / output).exists())

    def fresh_project(self, name):
        project = self.root.parent / name
        shutil.copytree(self.root, project, ignore=shutil.ignore_patterns('.godot'))
        return project

    def test_local_concurrent_cold_import_has_one_builder_and_private_copies(self):
        projects = [self.fresh_project(name) for name in ('one', 'two')]
        cache = self.root.parent / 'shared'
        barrier = threading.Barrier(2)
        cold = []

        def worker(project):
            def engine():
                imported = project / '.godot/imported'
                if not list(imported.glob('*.scn')):
                    cold.append(project)
                    for output in (self.root / '.godot/imported').iterdir():
                        shutil.copyfile(output, imported / output.name)
            barrier.wait(timeout=10)
            cache_tool.local_import(project, cache, engine)
            return sorted((project / '.godot/imported').glob('*.scn'))

        with ThreadPoolExecutor(max_workers=2) as pool:
            first, second = pool.map(worker, projects)
        self.assertEqual(len(cold), 1)
        self.assertEqual(len(first), 2)
        self.assertEqual(len(second), 2)
        first[0].write_bytes(b'changed locally')
        self.assertEqual(second[0].read_bytes(), b'derived')
        self.assertEqual((cache / 'imported' / first[0].name).read_bytes(), b'derived')

    def test_full_hit_runs_engine_and_preserves_existing_worktrees(self):
        project = self.fresh_project('warm')
        calls = []

        def engine():
            calls.append(sorted((project / '.godot/imported').glob('*.scn')))

        with patch.object(cache_tool, 'capture', side_effect=AssertionError('unexpected publication')):
            cache_tool.local_import(project, self.cache, engine)
            self.assertEqual(len(calls[0]), 2)
            calls[0][0].write_bytes(b'local import')
            cache_tool.local_import(project, self.cache, engine)
            self.assertEqual(calls[1][0].read_bytes(), b'local import')

    def test_failed_or_racing_local_import_keeps_previous_cache(self):
        before = (self.cache / 'manifest.json').read_bytes()
        for case in ('failure', 'race'):
            project = self.fresh_project(case)
            changed = project / 'tools/import.gd'
            changed.write_text('new import hook')

            def engine():
                restored = list((project / '.godot/imported').glob('*.scn'))
                self.assertEqual([p.name.split('-')[0] for p in restored], ['b.svg'])
                if case == 'failure':
                    raise SystemExit(1)
                changed.write_text('edited during import')

            if case == 'failure':
                with self.assertRaises(SystemExit):
                    cache_tool.local_import(project, self.cache, engine)
            else:
                cache_tool.local_import(project, self.cache, engine)
            self.assertEqual((self.cache / 'manifest.json').read_bytes(), before)
            self.assertEqual(self.restored(), ['a.glb', 'b.svg'])

    def test_local_engine_rejects_nonzero_exit_and_errors_on_success(self):
        for code, output in [(1, b'failed'), (0, b'Parse Error: test'), (0, b'SCRIPT ERROR: test')]:
            result = subprocess.CompletedProcess([], code, output)
            with self.subTest(code=code, output=output), patch.object(sys, 'stdout'):
                with patch.object(cache_tool.subprocess, 'run', return_value=result):
                    with self.assertRaises(SystemExit):
                        cache_tool.import_engine(self.root, 'godot')


class ValidationTest(unittest.TestCase):
    def test_shards_cover_every_group_once_and_keep_ports_and_restarts(self):
        for suite, count, workers in (('windows', 4, 2), ('linux', 2, 4)):
            with self.subTest(suite=suite):
                selected = list(enumerate(runner.commands(suite, 'godot')))
                shards = runner.partition(selected, suite, count)
                self.assertEqual(shards, runner.partition(selected, suite, count))
                self.assertEqual(sorted(item for shard in shards for item in shard), selected)
                seconds = runner.group_seconds(suite)
                loads = [sum(map(seconds, shard)) for shard in shards]
                self.assertLessEqual(max(loads) - min(loads), max(map(seconds, selected)))
                for shard in shards:
                    batches = list(runner.phases(shard, suite, workers, 'balanced'))
                    self.assertEqual(batches[-1][0], workers)
                    self.assertEqual(sorted(group for _, batch in batches for group in batch), shard)
                    for _, batch in batches:
                        self.assertEqual(list(map(seconds, batch)), sorted(map(seconds, batch), reverse=True))

    def test_shard_cli_fails_closed_and_keeps_separate_reports(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'tools').mkdir()
            script = root / 'tools/check-game.py'
            shutil.copyfile(runner.__file__, script)
            (root / 'tools/check-times.json').write_text('{"windows":{"long":40,"short":2}}')
            (root / 'tools/check-suites.json').write_text(json.dumps({'windows': [
                {'name': name, 'checks': [['probe.py', name]]} for name in ('short', 'long', 'new')]}))
            (root / 'probe.py').write_text(
                'import sys\nif sys.argv[1] == "short": print("ERROR: fixture")\n')
            def invoke(*args):
                return subprocess.run([sys.executable, script, 'engine', '--suite', 'windows', '--shard', *args],
                                      env=dict(os.environ, GITHUB_STEP_SUMMARY=''), capture_output=True, text=True)
            for args in [('0/2',), ('1/4',), ('3/2',), ('1',), ('1/2', '--groups', 'long')]:
                self.assertEqual(invoke(*args).returncode, 2, args)
            self.assertFalse((root / 'build').exists())
            for number, expected in [(1, ['long']), (2, ['short', 'new'])]:
                process = invoke(f'{number}/2')
                self.assertEqual(process.returncode, int(number == 2), process.stderr)
                self.assertIn(f'windows shard {number}/2 suite', process.stdout)
                report = root / f'build/validation/checks-windows-{number}-of-2.json'
                self.assertCountEqual([row['group'] for row in json.loads(report.read_text())['results']], expected)
            self.assertFalse((root / 'build/validation/checks-windows.json').exists())

    def test_balanced_phases_preserve_every_group_command_and_port(self):
        for suite in ('windows', 'linux'):
            selected = list(enumerate(runner.commands(suite, 'godot')))
            phases = list(runner.phases(selected, suite, 4, 'balanced'))
            self.assertEqual([workers for workers, _ in phases], [1, 4])
            self.assertEqual({name for _, (name, _) in phases[0][1]},
                             {'combat_effects_test', 'degraded_network_playthrough',
                              'netcode_reconciliation', 'snapshot_interpolation'})
            seconds = runner.group_seconds(suite)
            self.assertEqual(seconds(phases[1][1][0]), max(map(seconds, phases[1][1])))
            self.assertEqual(sorted(group for _, batch in phases for group in batch), selected)
            self.assertEqual(list(runner.phases(selected, suite, 2, 'manifest')), [(2, selected)])
            self.assertEqual(list(runner.phases(selected, suite, 1, 'balanced')), [(1, selected)])

    def test_sensitive_groups_never_run_side_by_side(self):
        for suite in ('windows', 'linux'):
            selected = list(enumerate(runner.commands(suite, 'godot')))
            for count in (1, 2, 4):
                for shard in runner.partition(selected, suite, count):
                    for workers in (2, 4):
                        for size, batch in runner.phases(shard, suite, workers, 'balanced'):
                            lanes = runner.lanes(batch, size, 'balanced')
                            self.assertEqual(sorted(item for lane in lanes for item in lane), sorted(batch))
                            shared = [lane for lane in lanes if any(name in runner.SENSITIVE for _, (name, _) in lane)]
                            self.assertTrue(size == 1 or len(shared) <= 1, shared)
            self.assertEqual(runner.lanes(selected, 2, 'manifest'), [[item] for item in selected])

    def test_balanced_focused_checks_report_failures_from_either_phase(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'tools').mkdir()
            (root / 'tools/check-times.json').write_text('{"windows":{"short":1}}')
            groups = ['short', 'unused', 'combat_effects_test', 'new']
            (root / 'tools/check-suites.json').write_text(json.dumps({'windows': [
                {'name': name, 'checks': [['probe.py', name]]} for name in groups]}))
            script = root / 'tools/check-game.py'
            shutil.copyfile(runner.__file__, script)
            (root / 'probe.py').write_text(
                'import os, pathlib, sys\n'
                'done = pathlib.Path("done")\n'
                'if sys.argv[1] == "combat_effects_test": done.touch()\n'
                'else: assert done.exists()\n'
                'print(os.environ["DORBIT_TEST_PORT_OFFSET"])\n'
                'sys.exit(int(sys.argv[1] == os.environ["FAIL_GROUP"]))\n')
            for failure in ('combat_effects_test', 'new'):
                with self.subTest(failure=failure):
                    (root / 'done').unlink(missing_ok=True)
                    result = subprocess.run(
                        [sys.executable, script, 'unused', '--suite', 'windows', '--groups',
                         'new', 'combat_effects_test', 'short'],
                        env=dict(os.environ, DORBIT_TEST_SCHEDULE='balanced', DORBIT_TEST_WORKERS='4',
                                 GITHUB_STEP_SUMMARY='', FAIL_GROUP=failure), text=True, capture_output=True)
                    self.assertEqual(result.returncode, 1, result.stderr)
                    report = Path(re.search(r'^Report: (.+)$', result.stdout, re.M)[1])
                    checks = json.loads(report.read_text())['results']
                    self.assertEqual([r['group'] for r in checks if r['failed']], [failure])
                    self.assertCountEqual([r['group'] for r in checks], ['new', 'combat_effects_test', 'short'])
                    self.assertEqual(checks[0]['group'], 'combat_effects_test')
                    for check in checks:
                        self.assertEqual(int(check['output']), runner.port_offset(groups.index(check['group'])))

    def test_timeout_preserves_captured_diagnostics(self):
        with tempfile.TemporaryDirectory() as directory:
            error = subprocess.TimeoutExpired(['fixture'], 180, output=b'last checkpoint\n', stderr=b'SCRIPT ERROR: fixture\n')
            with patch.object(runner.subprocess, 'run', side_effect=error):
                result = runner.run_group('fixture', [['fixture']], Path(directory) / 'profile', 1500)[0]
            self.assertTrue(result['failed'])
            self.assertIn('last checkpoint', result['output'])
            self.assertIn('SCRIPT ERROR: fixture', result['output'])
            self.assertIn('timed out after 180 seconds', result['output'])

    def test_real_git_diff_gates_docs_and_preserves_main_builds(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE).decode().strip()
            git('init', '-q')
            git('config', 'user.name', 'CI fixture')
            git('config', 'user.email', 'ci-fixture@example.invalid')
            (root / 'README.md').write_text('initial docs')
            (root / 'assets/ships').mkdir(parents=True)
            (root / 'assets/ships/runtime.svg').write_text('runtime source')
            git('add', '.')
            git('commit', '-qm', 'fixture base')
            base = git('rev-parse', 'HEAD')
            git('remote', 'add', 'origin', str(root))
            (root / 'README.md').write_text('updated docs')
            git('commit', '-qam', 'fixture docs')
            # Match the changes job: neither side of this diff is checked out.
            git('sparse-checkout', 'set', '--no-cone', '/tools/',
                '/tests/ci_performance_test.py', '/tests/*.gd')
            self.assertFalse((root / 'README.md').exists())
            self.assertFalse((root / 'assets/ships/runtime.svg').exists())
            output = root / 'output'
            env = dict(os.environ, GITHUB_EVENT_NAME='pull_request', PR_BASE_SHA=base, GITHUB_OUTPUT=str(output))
            def classify():
                output.write_text('')
                subprocess.run([sys.executable, str(ROOT / 'tools/ci-changes.py')], cwd=root, env=env,
                               check=True, capture_output=True)
                return output.read_text().strip()
            self.assertEqual(classify(), 'plan=docs')
            env['GITHUB_EVENT_NAME'] = 'push'
            self.assertEqual(classify(), 'plan=import')
            env['GITHUB_EVENT_NAME'] = 'pull_request'
            git('sparse-checkout', 'disable')
            (root / 'game.gd').write_text('code')
            git('add', 'game.gd')
            git('commit', '-qm', 'fixture code')
            self.assertEqual(classify(), 'plan=warm')
            # Both sides of a rename must be classified, even into an ignored tree.
            (root / 'art').mkdir()
            git('mv', 'assets/ships/runtime.svg', 'art/reference.svg')
            git('commit', '-qm', 'fixture rename')
            git('sparse-checkout', 'set', '--no-cone', '/tools/',
                '/tests/ci_performance_test.py', '/tests/*.gd')
            self.assertFalse((root / 'art/reference.svg').exists())
            self.assertEqual(classify(), 'plan=import')

    def test_import_changes_warm_the_caches_before_fanning_out(self):
        for path in ('project.godot', 'assets/ships/example.glb', 'assets/aliens/wisp.glb.import',
                     'tools/import_alien_materials.gd'):
            self.assertEqual(changes.build_plan(['game.gd', path]), 'import')
        self.assertEqual(changes.build_plan(['assets/audio/talk.ogg', 'assets/ui/close.png']), 'warm')
        self.assertEqual(changes.build_plan([]), 'import')
        self.assertEqual(changes.build_plan(['README.md']), 'docs')

    def test_documentation_allowlist_requires_runtime_changes(self):
        self.assertTrue(changes.documentation_only(['README.md', 'docs/ci-performance.md', 'art/ship-review/reference.png']))
        self.assertTrue(changes.documentation_only(['docs/ammo-art/laser-x1.png', 'docs/sector-art/asteroid-detail.png']))
        for path in ('assets/ui/new.svg', 'project.godot', 'tools/server.sh', 'tests/network_test.gd',
                     '.github/workflows/validate.yml', 'art/.gdignore', 'docs/sector-art/.gdignore', 'docs/ammo-art/.gdignore'):
            self.assertFalse(changes.documentation_only(['README.md', path]), path)
        self.assertFalse(changes.documentation_only([]))

    def test_restart_sequences_keep_their_order(self):
        plan = json.loads((ROOT / 'tools/check-suites.json').read_text())
        windows = plan['windows']
        settings = next(group for group in windows if group['name'] == 'settings')['checks']
        for script in ('connection_menu_test.gd', 'display_test.gd', 'graphics_test.gd'):
            checks = [check for check in settings if check[0] == script]
            self.assertEqual(checks[:2], [[script], [script, '--', '--restart']])
        self.assertEqual([check[-1] for check in settings if '--filter-restart' in check], ['2', '3', '4'])
        for suite in plan.values():
            names = [group['name'] for group in suite]
            self.assertEqual(len(names), len(set(names)), 'Suite groups must be unique')
            checks = [check for group in suite for check in group['checks']]
            commands = [tuple(check) for check in checks]
            self.assertEqual(len(commands), len(set(commands)), 'Suite commands must be unique')
            self.assertEqual(checks.count(['alien_assets_test.gd']), 1)
            self.assertEqual(checks.count(['hud_customization_test.gd']), 1)
            self.assertEqual(checks.count(['station_assets_test.gd']), 1)
            for script in ('skylab_test.gd', 'skylab_persistence_test.gd', 'skylab_ui_test.gd', 'extras_test.gd'):
                self.assertEqual(checks.count([script]), 1)
            self.assertEqual(checks.count(['rocket_test.gd']), 1)
            self.assertEqual(checks.count(['quickslots_test.gd']), 1)

    def test_network_fixtures_map_explicit_connection_ports(self):
        plan = json.loads((ROOT / 'tools/check-suites.json').read_text())
        pending = {check[0] for groups in plan.values() for group in groups
                   for check in group['checks'] if check[0].endswith('.gd')}
        seen = set()
        while pending:
            script = pending.pop()
            if script in seen:
                continue
            seen.add(script)
            text = (ROOT / 'tests' / script).read_text(encoding='utf-8')
            parent = re.search(r'^extends "res://tests/(.+?)"', text)
            if parent:
                pending.add(parent[1])
            # Factory ports are deliberately unshifted; connection ports are shifted once.
            raw = re.findall(r'session\.(?:join\([^,]+,|host\()\s*(\d{4,5})', text)
            self.assertEqual(raw, [], script)

    def test_process_profiles_ports_and_zero_exit_errors(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            code = 'import os; print(os.environ["APPDATA"], os.environ["DORBIT_TEST_PORT_OFFSET"]); print("SCRIPT ERROR: fixture")'
            results = runner.run_group('fixture', [[sys.executable, '-c', code]], root / 'profile', 1500)
            self.assertTrue(results[0]['failed'])
            self.assertIn(str(root / 'profile'), results[0]['output'])
            self.assertIn('1500', results[0]['output'])

    def test_focused_checks_keep_restart_state_ports_and_separate_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            tools = root / 'tools'
            tools.mkdir()
            script = tools / 'check-game.py'
            shutil.copyfile(runner.__file__, script)
            groups = [
                {'name': 'other', 'checks': [['unselected.py']]},
                {'name': 'settings', 'checks': [['probe.py'], ['probe.py', '--restart']]},
            ]
            (tools / 'check-suites.json').write_text(json.dumps({'windows': groups}))
            (root / 'probe.py').write_text(
                'import os, pathlib, sys\n'
                'state = pathlib.Path(os.environ["APPDATA"]) / "state"\n'
                'assert state.exists() == ("--restart" in sys.argv)\n'
                'assert "DORBIT_PILOT_FILE" not in os.environ and "DORBIT_DATA_DIR" not in os.environ\n'
                'state.touch()\n'
                'print(os.environ["DORBIT_TEST_PORT_OFFSET"])\n'
            )
            target = root / 'build/validation'
            target.mkdir(parents=True)
            full = target / 'checks-windows.json'
            full.write_text('prior full run')
            env = dict(os.environ, DORBIT_PILOT_FILE='private', DORBIT_DATA_DIR='private',
                       GITHUB_STEP_SUMMARY='', DORBIT_TEST_WORKERS='1')
            command = [sys.executable, script, 'unused', '--suite', 'windows', '--groups', 'settings']
            invalid = subprocess.run([*command, 'typo'], env=env, capture_output=True, text=True)
            self.assertNotEqual(invalid.returncode, 0)
            self.assertIn('typo', invalid.stderr)
            self.assertEqual(list(target.iterdir()), [full])

            first = subprocess.run(command, env=env, capture_output=True, text=True, check=True)
            report, = target.glob('verify-windows-*/checks.json')
            self.assertIn(str(report), first.stdout)
            results = json.loads(report.read_text())['results']
            self.assertEqual([item['group'] for item in results], ['settings', 'settings'])
            self.assertEqual([item['output'].strip() for item in results], [str(runner.port_offset(1))] * 2)

            (root / 'probe.py').write_text('print("SCRIPT ERROR: fixture")\n')
            failed = subprocess.run(command, env=env, capture_output=True, text=True)
            self.assertEqual(failed.returncode, 1)
            second, = set(target.glob('verify-windows-*/checks.json')) - {report}
            failure, = json.loads(second.read_text())['results']
            self.assertTrue(failure['failed'])
            self.assertEqual(json.loads(report.read_text())['results'], results)
            self.assertEqual(full.read_text(), 'prior full run')

    def test_group_ports_stay_disjoint_below_ephemeral_ranges(self):
        # Client sockets take ephemeral ports (Linux 32768+, Windows 49152+), which
        # can occupy a fixed server port and fail ENet host creation.
        bases = [int(port) for script in (ROOT / 'tests').glob('*.gd')
                 for port in re.findall(r'\b(24[6-9]\d\d)\b', script.read_text(encoding='utf-8'))]
        low, high = min(bases), max(bases)
        self.assertLess(high - low, runner.PORT_STRIDE)
        for suite in json.loads((ROOT / 'tools/check-suites.json').read_text()).values():
            blocks = [(low + runner.port_offset(index), high + runner.port_offset(index)) for index in range(len(suite))]
            self.assertGreaterEqual(blocks[0][0], 1024)
            self.assertLess(blocks[-1][1], 32768)
            for previous, current in zip(blocks, blocks[1:]):
                self.assertLess(previous[1], current[0])


if __name__ == '__main__':
    unittest.main()
