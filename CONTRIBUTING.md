# Contributing

Thanks for considering a contribution. This project uses a simple GitHub-flow
workflow: `main` is always deployable, all changes land via pull request, CI must
pass, and history stays linear (no merge commits).

Please also read the [Code of Conduct](CODE_OF_CONDUCT.md). Security issues
should go through [SECURITY.md](SECURITY.md) instead of a public issue.

## Setup

```bash
git clone https://github.com/tachyontec/pi-sd-monitor.git
cd pi-sd-monitor
ansible-galaxy collection install -r ansible/requirements.yml
pip install ansible-lint "molecule[docker]" molecule-plugins[docker]
```

Checks CI runs, so you can run them the same way locally:

```bash
# from the repo root — each line is self-contained (subshells, so you stay put)
shellcheck -x scripts/*.sh *.sh ansible/*.sh
(cd ansible && ansible-lint)
(cd ansible/roles/pi_sd_monitor && molecule test)
```

`ansible-lint` reads `ansible/ansible.cfg`, which points at `~/.ansible/vault-pass`;
run `ansible/bootstrap-vault-pass.sh` once if you haven't (CI does the same).

## Workflow

1. Branch off `main` using `<type>/<short-description>`:
   `git checkout -b fix/collector-cron-drift`

   Types match the PR labels that drive the release notes: `fix/` (`bug`), `feat/`
   (`enhancement`), `docs/` (`documentation`), `chore/` (`chore`). Nothing enforces
   this — it just keeps the branch list readable and makes the right label obvious.
2. Make your change, keep commits scoped and readable
3. Before opening (and again before requesting a final review), bring your branch
   up to date by **rebasing on `main`**, not merging:

   ```bash
   git fetch origin
   git rebase origin/main
   git push --force-with-lease
   ```

   Use `--force-with-lease` (never plain `--force`) — it refuses to overwrite
   work if someone else pushed to your branch since you last fetched.

4. Open a PR against `main`. CI (shellcheck, ansible-lint, molecule) must pass
   before it can merge — this is enforced by a branch ruleset, not just convention.
   Contributions from outside the maintainer team also need a maintainer's approval.
5. PRs are merged with **squash merge** — this is enabled at the repo level, so
   you don't need to manually clean up or interactively rebase your own commit
   history first. Squash merge collapses your branch into a single commit on
   `main` regardless of how messy the in-progress commits were; your job is just
   to keep the branch conflict-free and reviewable, not to hand-craft a perfect
   commit log.
6. Delete your branch after merge (GitHub can do this automatically on merge).

**Why rebase instead of merge for step 3:** merging `main` into your branch adds
a merge commit and can make the PR diff show unrelated commits from `main`,
which is confusing to review. Rebasing replays your commits on top of the latest
`main`, so the PR diff stays exactly "your change, on current `main`."

## Documentation

This project's docs are indexed by [Context7](https://context7.com/), which serves
them to AI coding assistants. That means a docs change here reaches people who never
open the repo, so a behaviour change isn't finished until the docs match it.

Indexed: `README.md`, `FAQ.md`, `ansible/README.md`, and
`ansible/roles/pi_sd_monitor/README.md`. Everything else — including this file — is
excluded in `context7.json`.

When your change touches user-facing behaviour:

- **Update [`FAQ.md`](FAQ.md)** if you add or rename a flag, `.env` setting, Ansible
  variable, port, metric, or alert. It carries the reference tables (the `.env` ↔
  Ansible variable mapping, ports, metrics, alerts) that the README doesn't.
- **Update `rules` in [`context7.json`](context7.json)** if you add a command or
  variable a user would need to know about. Those strings are handed to coding agents
  directly, ahead of any documentation lookup, so a stale rule actively misleads.
- **Prefer a concrete, copy-pasteable example** over prose describing it. Retrieval
  returns chunks, and a fenced command block is far more useful out of context than a
  sentence explaining which variable to edit.

Note that `inventory.yml.example` and `.env.example` are *not* indexed — Context7 only
parses Markdown. They're still the canonical, commented references for humans, but
anything a user genuinely needs to discover has to be mirrored into `FAQ.md` as well.

## Commit messages / PR titles

No strict format required, but a clear one-line summary helps a lot, since
release notes are auto-generated from merged PR titles. Label your PR (`bug`,
`enhancement`, `documentation`, `breaking-change`, `chore`) if you have
permission to — it controls which section of the release notes it lands in.
