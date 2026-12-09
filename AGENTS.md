# Development workflow

Read [GAME_PLAN.md](GAME_PLAN.md) before changing gameplay, architecture or scope. Update it when the user agrees to a design change.

## Branches and pull requests

- Start new work on a branch from current `origin/main` and open a PR against `main`. Keep follow-up fixes for an open PR on that PR's branch.
- Name PRs `<type>: <description>` and branches `<type>/<kebab-case-description>`, using the same lowercase type: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build`, `ci`, `perf` or `revert`. For example, `fix/target-selection` pairs with `fix: correct target selection`.
- In the PR description, cover the resulting behavior, the checks you ran and any remaining limitations. Leave merging to the user.

## Art sources

- Authoring art lives in the local archive `C:\Users\timbe\Desktop\Dorbit art`, not in Git: Blender sources, art-only GLB exports, concept and review images, and art generator scripts and prompts. Never commit an `art/` directory, `.blend` files, or `.blend1` backups.
- Art tools in `tools/` (such as `build_station.py`, `export_ships.py` and `render_ship_preview.gd`) read and write `art/`. To run them, copy the archive into the checkout's ignored `art/` directory, and copy updated sources back afterwards.
- Only runtime files the game loads belong in the repository, under `assets/`. Keep documentation screenshots under `docs/`, few and compressed. Refer to archive files by plain-text path, such as `art/ship-review/README.md` in the art archive.
- CI runs `tests/repo_hygiene_test.py` on all PRs. Keep new images under `docs/` at or below 1.5 MB and each tracked file at or below 20 MB.

## Validation

- For gameplay or visual changes, run the game and check the affected interaction when possible. Add focused tests for meaningful behavior. Report any checks you could not run.
- Prefix shell commands with `rtk`. Use `rtk proxy <command>` when you need unfiltered output.
