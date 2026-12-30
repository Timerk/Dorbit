# Development workflow

Dorbit is a Godot 4.7.2 space game with a Windows client and a dedicated Linux server. Read [GAME_PLAN.md](GAME_PLAN.md) before changing gameplay, architecture or scope. Update it when the user agrees to a design change.

This is a Windows checkout; use PowerShell. Linux-only commands, such as the server checks, run in WSL (see "Start a server in Ubuntu / WSL2" in the README).

Use Claude Opus 5.6 (`claude-opus-5-6`) for all Claude work on Dorbit,
including reviews, delegated tasks and evaluations. Select the full model ID
when launching sessions outside this checkout. If unavailable, report it
before switching models. The project's Claude Code settings also direct
the Opus, Sonnet and Haiku aliases, background work and subagents to Opus 5.6.

## Checks

- Keep Windows agent tests off the user's desktop. Use `--headless` whenever possible. For rendered tests and screenshots use `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 background --script res://tests/flight_playthrough.gd` with the appropriate script. For exported games use `python tools/background.py build/windows/Dorbit.exe --audio-driver Dummy` with a bounded test. Never fall back to a visible launch unless the user asks for one.
- Client: `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 check`. Run `setup` once first; `run` plays the game from source.
- For a fresh Windows worktree, use `powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev.ps1 import` before direct Godot checks. This shares validated imports across worktrees. Never share a writable `.godot` directory.
- Server, in WSL: `bash tools/server.sh check`.
- Repository and tooling: `py -3 -m unittest discover -s tests -p '<name>_test.py'` for the affected test. `repo_hygiene_test.py` and `docs_consistency_test.py` run on every PR. Deployment tests need Linux.
- For gameplay or visual changes, also run the game and check the affected interaction when possible. Add focused tests for meaningful behavior. Report any checks you could not run.

## Branches and pull requests

- Start new work on a branch from current `origin/main` and open a PR against `main`. Keep follow-up fixes for an open PR on that PR's branch.
- Name PRs `<type>: <description>` and branches `<type>/<kebab-case-description>`, using the same lowercase type: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build`, `ci`, `perf` or `revert`. For example, `fix/target-selection` pairs with `fix: correct target selection`.
- In the PR description, cover the resulting behavior, the checks you ran and any remaining limitations. Leave merging to the user.
- `main` only accepts a branch that is up to date and green. When `main` moves, run `gh pr update-branch <number>` and wait for the checks before reporting the PR as ready.
- Commit with the Git identity the repository is configured with. Never set a placeholder `user.name` or `user.email`: squash merges list every commit author as a co-author on `main`, and the pull request policy check rejects addresses without a real domain.

## Art sources

- Authoring art lives in a local archive, normally the `Dorbit art` folder on the current user's desktop, not in Git: Blender sources, art-only GLB exports, concept and review images, and art generator scripts and prompts. Never commit an `art/` directory, `.blend` files, or `.blend1` backups.
- Art tools in `tools/` (such as `build_station.py`, `export_ships.py` and `render_ship_preview.gd`) read and write `art/`. To run them, copy the archive into the checkout's ignored `art/` directory, and copy updated sources back afterwards.
- Only runtime files the game loads belong in the repository, under `assets/`. Keep documentation screenshots under `docs/`, few and compressed. Refer to archive files by plain-text path, such as `art/ship-review/README.md` in the art archive.
- Keep new images under `docs/` at or below 1.5 MB and each tracked file at or below 50 MB.
- Every replaced model or texture stays in Git history for good. Iterate on art in the archive, and commit runtime assets once their design is settled. A PR may add at most 40 MB of new or changed binary files; a larger one needs the user to add the `art-approved` label.
