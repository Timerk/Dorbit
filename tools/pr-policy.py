#!/usr/bin/env python3
"""Check a pull request's binary growth and commit identities before it merges.

PRs merge as squash commits, so only the net difference between the base and
the head enters main's history, and every distinct commit author becomes a
Co-authored-by trailer on that commit. Both are checked through the GitHub API,
so the job needs no checkout of the repository's large assets.

- Binary growth: new or changed binary files may add at most BINARY_BUDGET_BYTES.
  Every replaced model or texture stays in Git history for good, so art should
  land once its design is settled, not after each iteration. A maintainer can
  approve a larger change with the ART_APPROVED_LABEL label.
- Identities: commit authors and committers need a real email address. Agent
  worktrees once committed as `x <x@x>`, which main now carries as co-author.
"""
import json
import os
from pathlib import PurePosixPath
import re
import sys
import urllib.parse
import urllib.request

BINARY_BUDGET_BYTES = 40_000_000
ART_APPROVED_LABEL = 'art-approved'
BINARY_EXTENSIONS = {
    '.bin', '.blend', '.blend1', '.bmp', '.dds', '.exr', '.fbx', '.glb', '.hdr', '.jpeg', '.jpg',
    '.ktx', '.ktx2', '.mp3', '.mp4', '.obj', '.ogg', '.otf', '.pck', '.png', '.psd', '.res', '.scn',
    '.tga', '.tif', '.tiff', '.ttf', '.wav', '.webm', '.webp', '.woff', '.woff2', '.zip',
}
# GitHub's own addresses are real; everything else needs a plausible mailbox domain.
EMAIL = re.compile(r'^[^@\s]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,}$')
PLACEHOLDER_DOMAINS = {'example.com', 'example.org', 'example.net', 'localhost', 'invalid', 'test'}
CO_AUTHOR = re.compile(r'^co-authored-by:\s*(.*?)\s*<([^>]*)>\s*$', re.I | re.M)


def is_binary(path):
    return PurePosixPath(path.lower()).suffix in BINARY_EXTENSIONS


def binary_growth(base_tree, head_tree):
    """Bytes of binary blobs that the head adds or changes, largest first.

    Trees map path to (sha, size). Git stores each blob once. Report the
    first binary path alphabetically for each blob absent from the base.
    """
    seen = {sha for sha, _ in base_tree.values()}
    grown = []
    for path, (sha, size) in sorted(head_tree.items()):
        if sha not in seen and is_binary(path):
            grown.append((path, size))
            seen.add(sha)
    grown.sort(key=lambda item: (-item[1], item[0]))
    return sum(size for _, size in grown), grown


def identity_problem(name, email):
    """Why a commit identity is unusable, or an empty string."""
    domain = email.rsplit('@', 1)[-1].lower() if '@' in email else ''
    if not EMAIL.match(email or ''):
        return f'"{name} <{email}>" has no real email address'
    if domain in PLACEHOLDER_DOMAINS or domain.endswith(('.example', '.invalid', '.localhost', '.test')):
        return f'"{name} <{email}>" uses a placeholder domain'
    return ''


def commit_problems(commits):
    """Identity problems in API commit objects, one line each."""
    problems = []
    for commit in commits:
        sha = commit['sha'][:8]
        detail = commit['commit']
        people = [('author', detail['author']['name'], detail['author']['email']),
                  ('committer', detail['committer']['name'], detail['committer']['email'])]
        people += [('co-author', name, email) for name, email in CO_AUTHOR.findall(detail.get('message', ''))]
        for role, name, email in people:
            problem = identity_problem(name, email)
            if problem:
                problems.append(f'{sha} {role} {problem}')
    return problems


def megabytes(size):
    return f'{size / 1_000_000:.1f} MB'


def review(base_tree, head_tree, commits, labels):
    """Failure messages and summary lines for one pull request."""
    failures = []
    growth, grown = binary_growth(base_tree, head_tree)
    summary = [f'Binary growth: {megabytes(growth)} across {len(grown)} distinct blobs '
               f'(budget {megabytes(BINARY_BUDGET_BYTES)}).']
    summary += [f'- {path}: {megabytes(size)}' for path, size in grown[:10]]
    if growth > BINARY_BUDGET_BYTES:
        if ART_APPROVED_LABEL in labels:
            summary.append(f'Over budget, approved with the {ART_APPROVED_LABEL} label.')
        else:
            failures.append(
                f'This PR adds {megabytes(growth)} of new or changed binary files, over the '
                f'{megabytes(BINARY_BUDGET_BYTES)} budget. Each replaced asset stays in Git history for good: '
                f'land art once its design is settled, or ask the maintainer to add the '
                f'{ART_APPROVED_LABEL} label.')
    problems = commit_problems(commits)
    if problems:
        failures.append('Commit identities must be real, because squash merges list every author as a '
                        'co-author on main. Recommit with the repository identity:\n' + '\n'.join(problems))
    else:
        summary.append(f'Commit identities: {len(commits)} commits checked.')
    return failures, summary


def api(path, token):
    request = urllib.request.Request(f'https://api.github.com/{path}', headers={
        'Accept': 'application/vnd.github+json', 'Authorization': f'Bearer {token}',
        'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'dorbit-pr-policy'})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def tree(repository, sha, token):
    data = api(f'repos/{repository}/git/trees/{urllib.parse.quote(sha)}?recursive=1', token)
    if data.get('truncated'):
        raise SystemExit(f'The tree of {sha} is too large for one API response.')
    return {entry['path']: (entry['sha'], entry.get('size', 0)) for entry in data['tree'] if entry['type'] == 'blob'}


def pull_commits(repository, number, token):
    commits = []
    for page in range(1, 11):  # The API lists at most 250 commits per PR.
        batch = api(f'repos/{repository}/pulls/{number}/commits?per_page=100&page={page}', token)
        commits += batch
        if len(batch) < 100:
            break
    return commits


def main():
    event = json.loads(open(os.environ['GITHUB_EVENT_PATH'], encoding='utf-8').read())
    pull = event['pull_request']
    repository = os.environ['GITHUB_REPOSITORY']
    token = os.environ['GITHUB_TOKEN']
    # Read labels live: a re-run replays the original event, with its old labels.
    current = api(f"repos/{repository}/pulls/{pull['number']}", token)
    labels = {label['name'] for label in current.get('labels', [])}
    # Measure from where the branch left main: later main changes are not this PR's.
    compare = api(f"repos/{repository}/compare/{pull['base']['sha']}...{pull['head']['sha']}", token)
    merge_base = compare['merge_base_commit']['sha']
    failures, summary = review(tree(repository, merge_base, token), tree(repository, pull['head']['sha'], token),
                               pull_commits(repository, pull['number'], token), labels)
    # Workflow commands end at a newline, so multi-line annotations encode it.
    report = '\n'.join(summary + ['::error::' + failure.replace('%', '%25').replace('\n', '%0A') for failure in failures])
    print(report)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as handle:
            handle.write('\n'.join(['## Pull request policy', *summary, *[f'**Failed:** {failure}' for failure in failures]]) + '\n')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
