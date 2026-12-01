# Session report: fastfetch fish/zsh hardening, kill-switch matrix, and two real bug finds

_Date: 2026-12-01. Continues the fastfetch feature line (reports #1/#2, both
archived). Goal: execute the harvested follow-up cluster (TODO_LIST rows
5/15/16/17/18/19/20/21/22 from the 2026-12-01 docs-health harvest) end to
end: fish transport checks, merge-composition check, zsh + marker VM
subtests, README/examples docs, statix in CI, kill-switch proofs, full doc
sync._

## a) What shipped

- **`nixos-fastfetch-fish` check** (`tests/checks.nix`): both nixpkgs fish
  transports must carry the hook — raw POSIX `fish/foreign-env/loginShellInit`
  and build-time babelfish-translated `fish/loginShellInit.fish`
  (`programs.fish.useBabelfish`). Building the babelfish file also proves the
  hook's POSIX sh translates (babelfish keeps `command -v fastfetch`
  verbatim — verified against nixpkgs' babelfish before writing the check).
- **Merge-composition row** in `nixos-fastfetch-login`: a consumer's own
  `environment.loginShellInit` coexists with the module hook
  (`types.lines` concatenation); neither silently wins.
- **Real-pty zsh subtest**: `ssh -tt … 'zsh -lc true' </dev/null` greets via
  `/etc/zprofile` → `/etc/profile` — the greeting is not bash-specific.
- **Nested-login-shell marker subtest**: exactly one greeting per session
  (see c-2 — the original preset-in-command design is impossible).
- **README "Fastfetch Login Greeting" subsection** (what users see,
  install-to-activate, the four guards, opt-out, "leaks nothing an
  authenticated shell could not read" rationale), `examples/server.nix`
  opt-out comment.
- **`statix check` wired into CI** (check + aarch64 jobs), documented in
  CONTRIBUTING + AGENTS; `tests/README.md` VM runbook (build/log commands +
  three pitfalls).
- **Fish wording fixed** ("babelfish-translated" → foreign-env shim by
  default, babelfish only with `programs.fish.useBabelfish`) in the module
  option description, module comment, and AGENTS gotcha.
- **Check counts 22→23/system (Linux 23→24)**; FEATURES/AGENTS synced —
  `docs-check-count` green on all three systems.

## b) Kill-switch matrix (every new assertion proven able to fail)

| #   | Sabotage                                                              | Target                      | Result                                                                                                                                                                        |
| --- | --------------------------------------------------------------------- | --------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | `command -v fastfetch-KILL-SWITCH`                                    | VM greeting                 | Run A: red exactly at "fastfetch greets interactive SSH logins when installed" (`fastfetch did not greet the login`) — fish check stays green (grep prefix matches, expected) |
| 2   | `false # FISH-KILL-SWITCH` replaces the guard clause                  | fish check + eval guard row | both red: greps fail; guard row `[true,true,true,false]`                                                                                                                      |
| 3   | `programs.zsh.enable = false` (`ZSH-KILL-SWITCH`)                     | zsh subtest                 | Run B: red at "zsh forced-TTY login failed (status 127)"; bash greet passed en route (positive control)                                                                       |
| 4   | ANSI-strip removed (`STRIP-KILL-SWITCH`)                              | greeting assertion          | Run D: red with the raw colorized label visible in the failure output (`ESC[1mESC[36mOS ESC[m:`) — the strip is load-bearing                                                  |
| 5   | `fastfetchOnLogin = false` in the merge fixture (`MERGE-KILL-SWITCH`) | merge row                   | `nixos-fastfetch-login` red listing only the merge row (`expected true, got false`)                                                                                           |
| 6   | marker `-z` check → `true` (`MARKER-KILL-SWITCH`)                     | marker subtest              | Run C′ (after c-1 fix): red exactly at the marker subtest, "expected exactly one greeting per session, got 3"                                                                 |

All sabotages restored byte-exact after each run (`grep KILL-SWITCH` = 0).
One extra VM run (C3) was killed as a host-load hang (load average 146,
other sessions' Go builds dominating the box); its bounded rerun (C3b)
completed normally and produced the row-6 result — the stall did not
reproduce.

## c) Two real findings

1. **The original negative assertions were vacuous.** The first
   MARKER-KILL run (C) PASSED with the marker guard removed entirely: a
   FIRED fastfetch colorizes its labels on a real pty, so raw output never
   contains the literal `OS:` — every `"OS:" not in output` check passed
   even when the hook fired. Fixed: all negative assertions strip ANSI
   before checking; the marker proof asserts a count on stripped text.
   Logged in CHANGELOG `### Fixed`.
2. **sshd runs `-tt` forced commands through a login-ish shell.** A PRE/POST
   env probe (temporary debug VM run, since reverted) printed fastfetch's
   logo BEFORE the command's first `echo`, and `PRE: 1` — the wrapper had
   already run `/etc/profile` and exported the marker. Therefore a preset
   `SSH_FASTFETCH_SHOWN=1` inside a `-tt` command string can never suppress
   the greeting; the once-per-session property is honestly proven by a
   nested login shell instead (wrapper greets once, nested `bash -lc`
   shells inherit the exported marker). This corrects AGENTS.md's earlier
   "sshd runs commands through a non-login shell" claim: true for non-pty
   commands, false for `-tt` pty commands.

## d) Docs / memory sync

- FEATURES.md: fastfetch row (fish check, merge row, zsh + marker proof),
  counts line 23/24, VM row (four fastfetch subtests).
- AGENTS.md: fish wording, count row, statix CI status, `-tt` gotcha
  extended with the wrapper-login discovery (c-2).
- CHANGELOG `[Unreleased]`: fish wording under Fixed; fish check, merge
  row, VM subtests under Added; vacuous-negative-assertions fix under
  Fixed.
- TODO_LIST: rows 5/15/16/17/19/20/22 removed (done, CHANGELOG carries
  history), row 18 declined (Resolved decisions: VM execution subsumes a
  `sh -n` gate; babelfish translation separately build-proven), row 21
  narrowed to the fish runtime-proof remainder (non-interactive `fish -c`
  never reads `config.fish`; eval-level transport checks are CI's honest
  ceiling), "Executed 2026-12-01" note added.

## e) Gates

- `nix fmt -- --fail-on-change` exit 0 (after applying prettier/nixfmt).
- `statix check` exit 0.
- `nix flake check --all-systems --no-build` exit 0 (all three systems,
  including the new counts and docs guards).
- Full `nix flake check` **exit 0** on the final tree (completed despite
  the host load spiking to 165 mid-run; the first attempt had hit a 25 min
  `timeout` kill with the VMs crawling under load 146 — an environment
  limit, not a repo fault). `nix fmt -- --fail-on-change` and
  `statix check` re-verified exit 0 on the same tree after this section
  was written (markdown-only delta, treefmt-covered).

## f) Open items

- **Push**: `master` (+ v0.1.5 from the prior session) is NOT pushed —
  never authorized; consumer bumps (telephony, SystemNix, pbx-artmann)
  stay blocked on it.
- TODO row 21 remainder: fish runtime-proof node (interactive pty fish
  login) — parked, Low/M.
- One host-load hang observed (b/#6 note): if VM tests stall at the first
  ssh under load > 100, suspect the box, not the repo; bounded
  (`timeout`) reruns are the working recipe.
- TODO row 24 (login-latency measurement) untouched, out of scope.

## g) Questions

1. Push `master` + `v0.1.5` now? Everything downstream (consumer bumps,
   canary, host installs) waits on it.
2. Cut v0.1.6 after this lands on `master`, or fold into a later release?
3. The `-tt`-wrapper-login discovery would make a good nixpkgs/test-driver
   doc note (row 23's upstream-filing theme) — want it bundled into that
   upstream filing, or kept repo-local?
