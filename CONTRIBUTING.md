# Contributing

## Development Setup

```bash
nix develop
```

Or with [direnv](https://direnv.net/):

```bash
echo "use flake" > .envrc && direnv allow
```

Entering the dev shell once installs a pre-push git hook that runs the
full gate before every `git push` (skip a single push with
`git push --no-verify`). The VM integration test's `sshd -T` golden
snapshot is never edited by hand: regenerate it with
`scripts/regen-golden.sh` (refuses a dirty tree, idempotent on an
unchanged config) and review the diff deliberately.

## Making Changes

1. Edit modules in `modules/`
2. Evaluate all systems: `nix flake check --all-systems --no-build`
3. Build + run the native checks: `nix flake check`
4. Format: `nix fmt`
5. Submit a PR

## Gate discipline

- **Never pipe a gate.** `nix flake check … | tail -1` reports the pipe's exit
  code, not nix's — a crashing eval looks green. Run the bare command (or
  `cmd && echo OK`).
- **Claims follow exit codes.** Write "green" (in docs, reports, chat) only
  after the gate's exit code is in hand — never while it is still running.
- **After changing behavior or documented defaults**, grep the docs (README,
  FEATURES, AGENTS, `examples/`) for the old claim before declaring done.

## Checks

All PRs must pass (mirrored by CI):

- `nix flake check --all-systems --no-build` — module evaluation on all supported systems
- `nix flake check` — builds and runs the current system's checks
- `nix fmt -- --fail-on-change` — formatting
- `statix check` — Nix anti-pattern lint

Note: `nix flake check --all-systems` without `--no-build` tries to build
foreign-system check derivations and fails with a platform mismatch on any
single-machine runner.

## Branch protection (maintainer settings)

The repo has no required status checks configured yet. Recommended
Settings → Branches → Add classic branch protection rule for `master`
(maintainer UI work; CI cannot set it):

- [ ] **Require status checks to pass** with exactly one required check:
      `checks-summary` (it aggregates both architecture jobs — requiring
      `check` and `check-aarch64` individually is redundant and blocks
      the summary job's `if: always()` reporting path).
- [ ] **Require branches to be up to date before merging** (reduces the
      "merged but red on master" class the summary job cannot see).
- [ ] **Require linear history** — the release script pushes `master` and
      tags; squash merges keep `git log` one-task-per-commit readable
      (repo convention, not enforcement).
- [ ] Leave **restrict pushes** off: the release script pushes tags from
      a local checkout, so force-push protection only, not push lockdown.
- [ ] Post-protection: enable auto-merge (Settings → General → Pull
      Requests → **Allow auto-merge**), then Dependabot can be switched
      from "auto-commit" to "auto-rebase + auto-merge" (its manifest
      `schedule.day`/groups already live in `.github/dependabot.yml`).
      With `checks-summary` required, a green grouped PR merges without
      manual polling; squashing keeps the one-change-per-commit history.

## Architecture

- `modules/shared/crypto.nix` — single source of truth for all crypto algorithms
- `modules/home-manager/ssh.nix` — client (Home Manager)
- `modules/nixos/ssh.nix` — server (NixOS)
- Crypto algorithms are defined as Nix lists with `*String` variants for comma-separated contexts

## Testing

The test suite includes:

- Module evaluation checks (NixOS + Home Manager, all supported systems)
- Content assertions on both modules via Nix attribute equality (`assertEq` in
  `flake.nix`): crypto lists and forms, host blocks, user inheritance,
  banner, authorized keys, port passthrough, `extraSettings` overrides,
  disabled-state no-op, module assertions, examples
- A QEMU integration test on x86_64-linux (`checks.x86_64-linux.nixos-vm-sshd`):
  boots a real VM, asserts the runtime `sshd -T` config, and performs an
  actual key-based login with the throwaway keypair in `tests/`. Runtime
  budget: roughly a minute per boot, three boots per run — a full
  `nix flake check` including the VM test is a several-minute gate; build
  with `nix build -L` (or read the driver transcript from the store) when a
  green run's per-subtest log lines need to be inspectable.
- Docs-drift guards (`docs-option-inventory`, `docs-check-count`): README's
  option tables must match the modules' real option inventories exactly, and
  FEATURES.md's content-check counts must match the actual number of checks.
  Adding or removing a check, or renaming an option, turns these red until
  README/FEATURES are updated — that is the point.
- Formatting check via treefmt-nix (runs as part of `nix flake check`)

When adding assertions, prove once that they can fail (break the value
deliberately and watch the check go red) — a test that cannot fail is
decoration.

## Conventions

- Status reports and planning docs are plain Markdown in `docs/status/` and
  `docs/planning/` (no HTML reports). Fully resolved reports are annotated
  inline (strikethrough + evidence) and `git mv`'d into `docs/status/archived/`.
- The annotation grammar: a RESOLVED item is struck whole and carries its
  verdict — `~~item~~ done at <hash>` with the commit hash in backticks (it
  must resolve in this repo), `~~item~~ done — <evidence>`,
  `**Won't implement — reason.**` or `**NOT-DO — reason.**`. A ROUTED item is
  NOT struck: it keeps its text and gains the arrow form
  `**→ routed to TODO_LIST <section> <row> row**` (or
  `→ routed to ROADMAP <theme>`) naming the living row that owns it. A struck
  `→ TODO_LIST — still open` is a verdict-less strike and fails
  `docs-gates annotate`. Multi-line strikethroughs are legal in prose lists.
- Strikethrough balance is enforced mechanically: CI (and the local
  equivalent — an awk scan counting `~~` markers per file, code spans and
  fences excluded) fails on any unbalanced pair. The render-check step that
  used to be manual is now a gate.
- There is no `docs/DOMAIN_LANGUAGE.md`: domain terms are defined once, in
  the README's crypto rationale.

## Releases

1. Verify the full local gate (see Checks) — a release gate must include the
   runtime VM test, not just evaluation (v0.1.0 shipped on eval-green alone
   and its headline feature was runtime-broken within the hour).
2. Date the `CHANGELOG.md` `[Unreleased]` section.
3. Create an annotated tag and push it together with `master`.
4. Create the GitHub _Release object_ (`gh release create`) — tags alone do
   not produce one, and compare links in the CHANGELOG 404 until pushed.
5. Watch CI on GitHub (both jobs) after the push.

`scripts/release.sh` automates steps 2–5's mechanical parts (it verifies
the dated CHANGELOG section and compare link, then tags, pushes and
creates the Release object). Preview with `DRY_RUN=1 scripts/release.sh
<version>`; it still refuses a dirty tree and never runs the gate — run
step 1 yourself.
