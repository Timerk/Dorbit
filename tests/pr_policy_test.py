"""Pull request policy: binary growth budget and commit identities."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('pr_policy', ROOT / 'tools' / 'pr-policy.py')
policy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)

MB = 1_000_000


def commit(sha, author=('Tim', '1+Timerk@users.noreply.github.com'), committer=('GitHub', 'noreply@github.com'),
           message='feat: something'):
    return {'sha': sha * 8, 'commit': {'author': {'name': author[0], 'email': author[1]},
                                       'committer': {'name': committer[0], 'email': committer[1]},
                                       'message': message}}


class BinaryGrowthTest(unittest.TestCase):
    def test_counts_only_new_and_changed_binary_files(self):
        base = {'assets/ships/a.glb': ('s1', 10 * MB), 'assets/ui/b.png': ('s2', 2 * MB),
                'scripts/hud.gd': ('s3', 1 * MB), 'assets/old.png': ('s4', 9 * MB)}
        head = {'assets/ships/a.glb': ('s1', 10 * MB),   # unchanged
                'assets/ui/b.png': ('s5', 3 * MB),       # changed
                'assets/sector/c.GLB': ('s6', 5 * MB),   # new, extension case ignored
                'scripts/hud.gd': ('s7', 2 * MB)}        # text, and assets/old.png removed
        total, grown = policy.binary_growth(base, head)
        self.assertEqual(total, 8 * MB)
        self.assertEqual(grown, [('assets/sector/c.GLB', 5 * MB), ('assets/ui/b.png', 3 * MB)])

    def test_moved_and_copied_content_costs_nothing(self):
        base = {'assets/ships/a.glb': ('s1', 30 * MB), 'assets/ships/b.glb': ('s2', 30 * MB)}
        head = {'assets/ships/hulls/a.glb': ('s1', 30 * MB),   # moved
                'assets/ships/b.glb': ('s2', 30 * MB),
                'assets/ships/b-copy.glb': ('s2', 30 * MB)}    # copied
        self.assertEqual(policy.binary_growth(base, head), (0, []))

    def test_copies_of_a_new_blob_count_once(self):
        head = {'assets/c.glb': ('new', 15 * MB), 'assets/b.glb': ('new', 15 * MB),
                'assets/a.glb': ('new', 15 * MB)}
        self.assertEqual(policy.binary_growth({}, head), (15 * MB, [('assets/a.glb', 15 * MB)]))
        self.assertEqual(policy.review({}, head, [commit('a')], set())[0], [])

    def test_over_budget_fails_unless_approved(self):
        head = {'assets/sector/station.glb': ('new', policy.BINARY_BUDGET_BYTES + 1)}
        failures, _ = policy.review({}, head, [commit('a')], set())
        self.assertEqual(len(failures), 1)
        self.assertIn(policy.ART_APPROVED_LABEL, failures[0])
        failures, summary = policy.review({}, head, [commit('a')], {policy.ART_APPROVED_LABEL})
        self.assertEqual(failures, [])
        self.assertTrue(any('approved' in line for line in summary))

    def test_budget_is_inclusive(self):
        head = {'assets/a.png': ('new', policy.BINARY_BUDGET_BYTES)}
        self.assertEqual(policy.review({}, head, [commit('a')], set())[0], [])


class IdentityTest(unittest.TestCase):
    def test_real_identities_pass(self):
        for email in ('149791526+Timerk@users.noreply.github.com', 'noreply@anthropic.com', 'noreply@github.com',
                      'pilot@mail.example.co.uk'):
            self.assertEqual(policy.identity_problem('Name', email), '', email)

    def test_placeholders_fail(self):
        for email in ('x@x', 'x', '', 'agent@localhost', 'bot@example.com', 'a@b.test', 'me@host.invalid'):
            self.assertNotEqual(policy.identity_problem('x', email), '', email)

    def test_commit_problems_cover_authors_committers_and_trailers(self):
        commits = [
            commit('a'),
            commit('b', author=('x', 'x@x')),
            commit('c', committer=('x', 'x@x')),
            commit('d', message='fix: y\n\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\n'
                                'Co-authored-by: x <x@x>\n'),
        ]
        problems = policy.commit_problems(commits)
        self.assertEqual([line.split()[:2] for line in problems],
                         [['bbbbbbbb', 'author'], ['cccccccc', 'committer'], ['dddddddd', 'co-author']])
        failures, _ = policy.review({}, {}, commits, set())
        self.assertEqual(len(failures), 1)
        self.assertIn('x@x', failures[0])


if __name__ == '__main__':
    unittest.main()
