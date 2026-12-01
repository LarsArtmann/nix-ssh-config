# Comprehensive status: fastfetch hardening session (fish/zsh/marker, kill-switch matrix) and self-audit

_Date: 2026-12-01 16:54 CET. Scope: this session only — execution of the
2026-12-01 harvest cluster (former TODO rows 5/15/16/17/18/19/20/21/22) on
top of the v0.1.5 line, plus an honest audit of what went wrong. No new
research beyond what this session already proved; every claim below has an
exit code or transcript evidence behind it._

**State at write time**: working tree clean (auto-daemon swept everything,
HEAD `3011cb9` line), `v0.1.5` tagged locally, **nothing pushed**. Gates on
the final tree: `nix fmt -- --fail-on-change` 0, `statix check` 0,
`nix flake check --all-systems --no-build` 0, full `nix flake check` **0**
(completed under host load 111–165; one earlier attempt was `timeout`-killed
at load 146).

## a) FULLY DONE

1. **Fish transport check `nixos-fastfetch-fish`**: both nixpkgs transports
   (`fish/foreign-env/loginShellInit` raw POSIX via foreign-env shim;
   babelfish-translated `fish/loginShellInit.fish` when
   `programs.fish.useBabelfish`) must carry the hook. Greps verified against
   real babelfish output first (`command -v fastfetch` survives translation).
   Counts: 22→23/system, Linux 23→24; `docs-check-count` green on all three
   systems.
2. **Merge-composition check**: consumer's own `environment.loginShellInit`
   coexists with the module hook (`types.lines` concatenation) — row in
   `nixos-fastfetch-login`.
3. **Real-pty zsh subtest**: greeting fires through `zsh -lc` via
   `/etc/zprofile` → `/etc/profile`; bash-specificity excluded.
4. **Nested-login-shell marker subtest**: exactly one greeting per session
   (wrapper greets, exports `SSH_FASTFETCH_SHOWN`, nested login shells
   inherit it) — redesigned mid-session after the probe finding (d-2/c-2).
5. **Kill-switch matrix, 6/6 red where designed, all restored byte-exact**:
   guard-binary sabotage → greeting subtest red (run A); guard clause
   `false` → fish check + guard row red; zsh disabled → zsh line red at
   status 127 with bash greet passing en route (run B); ANSI-strip removed →
   red with the raw colorized `ESC[36mOS ESC[m:` visible (run D); merge
   fixture opt-out → merge row red alone; marker `-z` → `true` → "got 3"
   red (run C3b).
6. **README "Fastfetch Login Greeting" subsection** (install-to-activate,
   four guards, opt-out, no-leak rationale) + `examples/server.nix` opt-out
   comment.
7. **`statix check` in CI** (check + aarch64 jobs), documented in
   CONTRIBUTING + AGENTS Commands.
8. **`tests/README.md` VM runbook**: build/log commands, four pitfalls
   (drv no-op, succeed/execute, `-tt` stdin stall, `-tt` wrapper-login).
9. **Fish wording fixed** everywhere it shipped wrong ("babelfish-
   translated" → foreign-env shim by default): module option description,
   module comment, AGENTS gotcha.
10. **Doc sync**: FEATURES rows (fastfetch, counts 23/24, VM four-subtest
    proof), AGENTS counts row, CHANGELOG `### Fixed` (fish wording,
    vacuous negatives) + `### Added` (fish check, merge row, VM subtests,
    wrapper-login discovery).
11. **TODO_LIST surgery**: rows 5/15/16/17/19/20/22 removed (done),
    row 18 declined with rationale (Resolved decisions), row 21 narrowed to
    the fish remainder, "Executed 2026-12-01" note.
12. **Session status report** (this file) + `docs-gates`-compatible corpus
    (no strikethroughs, markdown).

## b) PARTIALLY DONE

1. **Once-per-session proof** (row 22's spirit): nested login shells prove
   the exported-marker inheritance path, but the literal `su -` and tmux
   paths remain unproven — they need an interactive session the test
   driver cannot drive today.
2. **Fish runtime proof** (row 21): narrowed, not done — non-interactive
   `fish -c` never reads `config.fish`, so CI's honest ceiling is the
   eval-level transport check; an interactive-pty fish harness was scoped
   (Low/M) and parked.
3. **tests/README runbook** (row 12's neighbor): run + pitfalls added, but
   kbd-server fixture docs, reserved driver names, `sudo -u client -H`
   rationale (row 12 proper) still open.
4. **Host-load resilience**: `timeout` caps adopted ad hoc for every VM
   invocation this session; nothing codified in CI config or tests/README.
5. **Red-first discipline**: held for 6/7 new assertions; the marker
   subtest was green-designed first and red-proved after (see d-1).

## c) NOT STARTED

1. **Push** `master` (+ `v0.1.5` tag) — never authorized; consumer bumps
   (telephony, SystemNix, pbx-artmann), the consumer-compat canary on the
   new tree, and host installs all wait behind it.
2. **v0.1.6 release** — CHANGELOG `[Unreleased]` is now substantial (2
   Fixed + 5 Added); undated, untagged.
3. Remaining harvested TODO rows: 1–4 (incl. concurrency group, shellcheck
   on `scripts/*.sh`), 6 (consecutive-reds policy), 7 (cache-API 418
   resilience), 8/9 (knownHosts + unixAuth upstream filings), 10/11 (canary
   hardening + docs), 12 (kbd fixture docs), 13 (cross-link designs), 14
   (strikethrough lint in the pre-push hook), 21 (fish runtime node),
   23 (`-tt` stall upstream filing), 24 (login-latency measurement),
   25–39 (AGENTS conventions, release-guard gotcha, root-login VM node,
   untested eval combos, docServerRefs symmetry, kbd golden, key injection,
   README collapse, semver rule, artifact proof, release-body notes, plan
   archiving, three consumer repos).
4. Session-derived, not yet rowed: VM `timeout` in CI, colorization audit
   of other greps, README anchor verification (e-3), daemon-commit diff
   review ritual (e-4).

## d) TOTALLY FUCKED UP (own failures, chronologically honest)

1. **The marker subtest shipped un-runnable and I green-designed it before
   red-proving it.** I wrote "preset `SSH_FASTFETCH_SHOWN=1` inside the
   `-tt` command" without checking the mechanism first; it is IMPOSSIBLE —
   sshd runs `-tt` forced commands through a login-ish shell, so the
   profile (and greeting) fires before the command (env-probe proven). The
   repo convention is red-FIRST; I violated the order for exactly the one
   assertion whose design was wrong, and the final full gate paid for it.
   Cost: 5 extra VM runs (C, C′, probe, C3, C3b) to find and fix what a
   red-first run would have caught immediately.
2. **A 35-minute background hang with no timeout cap.** I launched VM runs
   bare (`nix build -L …`) and one wedged at "key auth succeeds" under host
   load 146 until you flagged it. `timeout` caps should have been attached
   from the first VM run, not adopted after being burned. (The stall itself
   was environmental — its bounded rerun completed normally — but the
   unbounded wait was mine.)
3. **Launched a "final" gate while knowing edits were still pending.** The
   first full check started before the TODO_LIST/report markdown was
   written; treefmt covers markdown, so that gate was invalid by
   construction. I caught and killed it immediately, but it was a
   gate-final-tree violation in spirit.
4. **Four stale-read edit failures** (CHANGELOG, checks.nix, TODO_LIST ×2):
   the daemon + prettier reflow files continuously, and I batched edits
   against reads made minutes earlier. Each failure cost a re-read +
   retry cycle; in this repo the rule must be read-immediately-before-edit.
5. **Blocked waits on background jobs** (`job_output wait=true`) several
   times where polling would have kept other work moving (e.g. the report
   could have been drafted during run C3 instead of after its kill).

## e) WHAT WE SHOULD IMPROVE

1. **Red-first ordering as a mechanical step**: design the kill-switch
   BEFORE the assertion's green form; the first VM run for any new subtest
   should be the red run.
2. **Bounded everything**: `timeout` on every VM/flake invocation locally;
   consider `testTimeoutSeconds`-style bounds (or a CI step timeout) so a
   host stall fails bounded instead of eating runner minutes.
3. **Verify the README anchor**: the new subsection link
   (`#fastfetch-login-greeting`) was never anchor-checked; CI's lychee pass
   may or may not check intra-doc fragments — verify locally once.
4. **Daemon-commit diff review ritual**: this session the daemon committed
   intermediate sabotage states; a post-restoration `git show --stat`
   glance per sweep would catch a daemon committing an unintended tree.
5. **Colorization audit**: the vacuous-negative-assertion class (raw-text
   greps against TTY-colorized output) deserves a one-pass audit over all
   other VM output greps (banner assertions are plain text — likely clean,
   but unproven this session).
6. **Environment-aware gating**: under load > 100 the 3-VM test crawls; a
   pre-gate load check (documented threshold + "suspect the box" note in
   tests/README) would prevent repeat 25-minute non-conclusions.
7. **Report-then-gate ordering**: write docs first, gate once on the final
   tree, then patch only result lines (markdown-only, treefmt-covered) —
   the working sequence this session ended on; make it the default.

## f) Up to 50 things to get done next

_Session-critical (1–6):_

1. Push `master` + `v0.1.5` (gates green locally; CI validates on arrival).
2. Watch the pushed CI run end-to-end (both arch jobs + canary + summary).
3. Consumer bumps after push: telephony → v0.1.5+, SystemNix lock refresh,
   pbx-artmann follow.
4. Date + tag v0.1.6 from the current `[Unreleased]` (2 Fixed + 5 Added),
   push, GitHub Release object (release.sh DRY_RUN first).
5. Verify README anchor `#fastfetch-login-greeting` resolves (lychee mode
   check).
6. Add VM/flake `timeout` discipline to tests/README + CI step timeouts.

_Marker/proof depth (7–12):_

7. Prove the `su -` silent path inside the VM (local console login, no
   sshd dependency) — closes b-1's literal-su gap.
8. Prove tmux-pane silence (tmux new-session inside an already-greeted
   session, assert no second greeting).
9. Kill-switch the zsh status assert separately from the OS-detection
   assert (today only the pair was proven via ZSH-KILL).
10. Audit every remaining raw-output grep in the VM script for the
    colorization class (c-1 follow-up); document the audit in the report
    or row it.
11. Design the interactive-pty fish harness (python `pty` driving `fish -l`
    inside the VM) — decision gate for TODO row 21.
12. Bundle the `-tt` wrapper-login discovery into the row-23 upstream
    filing draft (test-driver docs/issues).

_Remaining harvested TODO rows (13–43; titles per TODO_LIST):_

13. Row 1. 14. Row 2. 15. Row 3 — CI `concurrency:` group.
14. Row 4 — `shellcheck` + `bash -n` over `scripts/*.sh`.
15. Row 6 — consecutive-reds policy for scheduled CI.
16. Row 7 — cache-API 418 retry/fallback resilience.
17. Row 8 — file the Home Manager `knownHosts` upstream request.
18. Row 9 — file the nixpkgs `unixAuth`↔`PasswordAuthentication` coupling.
19. Row 10 — canary hardening (host enumeration, workflow_dispatch input).
20. Row 11 — CONTRIBUTING/README canary documentation.
21. Row 12 — tests/README kbd fixture + driver reserved names + sudo
    rationale.
22. Row 13 — cross-link `docs/designs/*` from README.
23. Row 14 — strikethrough lint into the devShell pre-push hook.
24. Row 21 — fish runtime-proof node (pending 11's decision).
25. Row 23 — `-tt` stdin stall upstream filing (minimal repro first).
26. Row 24 — measure and document hook login latency.
27. Row 25 — AGENTS conventions: `nix-store -r` pitfall, PIPESTATUS,
    fmt-after-edit, daemon-amend protocol.
28. Row 26 — release-guard chicken-and-egg gotcha + buildflow row in
    Commands.
29. Row 27 — VM node with `allowRootLogin = true` runtime assertion.
30. Row 28 — eval combos: `usePam=false`+kbd, `extraSettings.PermitRootLogin`
    escape-hatch, 2FA root.
31. Row 29 — kill-switch second root-login assertion + hostFixtures header
    pin; `docServerRefs` path rejection symmetry.
32. Row 30 — kbd-server golden capture + regen-instructions drift check.
33. Row 31 — inject the test key via `builtins` instead of install.
34. Row 32 — collapse README root-login redundancy.
35. Row 33 — semver rule codified in CONTRIBUTING.
36. Row 34 — prove the failure-transcript artifact upload path.
37. Row 35 — release-body disclosure notes for the next tag.
38. Row 36 — annotate + archive the two executed plan docs.
39. Row 37 — (pbx-artmann) replace the inlined evo-x2 key.
40. Row 38 — (SystemNix) rpi3 import cleanup.
41. Row 39 — guard AGENTS' per-system check-count claim mechanically
    (today only FEATURES counts are guarded — AGENTS' "23/24" text is
    grep-unguarded; this session's bump had to be manual).

_Session-derived improvements (44–50):_

44. `docs-option-inventory`-style guard for the README fastfetch
    subsection's four guard tokens vs the module hook text (drift guard
    for prose claims, mirroring docs-check-count).
45. Make the fish check assert both transports' guard tokens, not just
    `command -v fastfetch` (tighter against partial drift).
46. Codify "one gate on the final tree" in CONTRIBUTING gate discipline.
47. Add `timeout` usage to the pre-push hook's gate lines (host-load
    safety).
48. Consider a load-aware skip/retry note for VM steps in CI (ties to
    row 6).
49. Sweep `docs/status/archived/` fastfetch reports for any claim now
    superseded by the wrapper-login discovery (annotation pass).
50. Decide and record whether `PermitRootLogin`-style matrices deserve a
    README table (row 32's deeper form) — or explicitly Not-Do it.

## g) Three questions I cannot answer myself

1. **Push**: shall I push `master` + `v0.1.5` now? Everything downstream
   (consumer bumps, canary on the new tree, host installs, v0.1.6) waits
   on it, and I will not push without your explicit word.
2. **Release cadence**: cut v0.1.6 immediately after the push (the
   `[Unreleased]` section is already release-shaped), or let more land
   first (e.g. the fish runtime node if you greenlight f-11)?
3. **Fish runtime depth**: is an interactive-pty fish harness worth
   building (real login-shell fish proof in CI), or do you accept the
   eval-level transport ceiling for row 21 — and should the `-tt`
   wrapper-login discovery ride along in the row-23 upstream filing, or
   stay repo-local?

**WAITING FOR INSTRUCTIONS.**
