# Electronics Simulator

Godot 4.3 project, exported for web and deployed to GitHub Pages by `.github/workflows/deploy.yml` on every push to `main`.

## Workflow rules

- **Always commit and push directly to `main`.** Do not use feature branches or PRs.
- After every push, start a **background task that polls the GitHub Actions pipeline** until it completes, e.g.:
  `gh run list --branch main --limit 1 --json databaseId,status,conclusion` then
  `gh run view <id> --json status,conclusion` every ~20s (use `gh api repos/boucherlfg/electronics_simulator/actions/runs` if porcelain is blocked).
- If the pipeline **fails**, read the logs (`gh run view <id> --log-failed`), fix the cause, push to `main` again, and keep polling until it succeeds.
