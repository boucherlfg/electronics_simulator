# Electronics Simulator

Godot 4.3 project, exported for web and deployed to GitHub Pages by `.github/workflows/deploy.yml` on every push to `main`.

## Workflow rules

- **Always commit and push directly to `main`.** Do not use feature branches or PRs.
- After every push, start a **background task that polls the GitHub Actions pipeline** until it completes, e.g.:
  `gh run list --branch main --limit 1 --json databaseId,status,conclusion` then
  `gh run view <id> --json status,conclusion` every ~20s (use `gh api repos/boucherlfg/electronics_simulator/actions/runs` if porcelain is blocked).
- If the pipeline **fails**, read the logs (`gh run view <id> --log-failed`), fix the cause, push to `main` again, and keep polling until it succeeds.

## Tests

- Unit tests live in `tests/run_tests.gd` (plain GDScript, no framework). Run them headless:
  `godot --headless --path . -s tests/run_tests.gd` (exit code 1 on failure).
- CI runs them before the web export, and fails on any GDScript error. **A failing test blocks deployment.**
- When you add or change behaviour (new component, wiring rule, simulation change, saved-component feature),
  add or update a `test_*` function in that file in the same commit. Run the tests before pushing.
- The export step does not catch GDScript errors by itself; the tests and the import check do.
