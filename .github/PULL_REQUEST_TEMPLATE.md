## What

<!-- What does this change do, in a sentence or two? -->

## Why

<!-- What problem does this solve, or what prompted it? -->

## How was this tested

<!-- e.g. `molecule test`, `shellcheck scripts/*.sh`, manual run on a Pi -->

## Checklist

- [ ] Branch is rebased on the latest `main` (no merge commits)
- [ ] `shellcheck` / `ansible-lint` pass locally (CI will also check)
- [ ] `molecule test` passes if the role changed
- [ ] `README.md` / `ansible/README.md` updated if behavior or setup steps changed
- [ ] `FAQ.md` updated if a flag, `.env` setting, role variable, port, metric or alert
      was added or renamed
- [ ] `rules` in `context7.json` updated if a command or variable was added — those
      strings go to AI coding agents ahead of any docs lookup
