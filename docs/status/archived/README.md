# Archive manifest — `docs/status/archived/`

Closed history. Reports land here only once every §f item carries an inline
verdict (struck `done at …` / `Won't implement` / `NOT-DO`, or left bare with a
`→ routed to …` arrow naming the living row that owns it). Do not re-open
archived work; the owning rows live in `TODO_LIST.md` and `ROADMAP.md`.

## 2026-12-01 docs-health pass (11 files, ANNOTATE → ARCHIVE)

Each file: §f fully resolved inline, every table struck or routed (metadata /
metrics tables carry a `<!-- check-rows:ledger -->` marker because they hold
no action items), `docs-gates rows --strict` and `--bare` green before the
move. Open follow-ups were harvested into `TODO_LIST.md` "Open items"
(39 rows) and `ROADMAP.md`; each file's `> **Live remainder:**` banner names
the owning sections.

| File                                                                             | Classification     | Deciding reason                                                                                                                                                                                                        |
| -------------------------------------------------------------------------------- | ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `2026-08-29_13-41_docs-health-pass-2-harvest-and-archive.md`                     | ANNOTATE → ARCHIVE | all 50 §f items closed (release cluster, test depth and docs hygiene shipped 2026-08-29; decisions D1–D5); remainder: branch protection, knownHosts filing, strikethrough lint in the pre-push hook, golden follow-ups |
| `2026-08-29_16-12_plan-2-execution-complete.md`                                  | ANNOTATE → ARCHIVE | v0.1.3 cut, property tests, prompt-path test and CI automation shipped; remainder: branch protection, `concurrency` group, knownHosts filing, pre-push lint                                                            |
| `2026-08-29_18-10_plan-3-execution-complete.md`                                  | ANNOTATE → ARCHIVE | v0.1.4 cut, HM-in-NixOS and table fixtures shipped; remainder: branch protection, knownHosts filing, nixpkgs coupling issue, eval assertions                                                                           |
| `2026-08-29_18-30_plan-3-execution-self-review.md`                               | ANNOTATE → ARCHIVE | same session as the previous file, 50-item self-review; remainder: Release-body disclosure notes, transcript-artifact proof, tests/README docs                                                                         |
| `2026-09-17_11-20_v0.1.4-release-and-status.md`                                  | ANNOTATE → ARCHIVE | v0.1.4 released with notes; remainder: CI-red investigation, cache-418 resilience, shellcheck, AGENTS gotchas, semver rule; release-tooling family parked in ROADMAP theme 6                                           |
| `2026-09-17_14-25_nix-ssh-config-consumer-review.md`                             | ANNOTATE → ARCHIVE | consumer pins moved past v0.1.5 and the root-login matrix shipped; remainder: pbx-artmann and SystemNix consumer debt (cross-repo TODO rows), canary docs                                                              |
| `2026-09-18_07-10_superb-implementation-status-and-self-review.md`               | ANNOTATE → ARCHIVE | all eight plan tasks shipped and v0.1.5 tagged; remainder: canary hardening, VM root-login node, AGENTS conventions, planning-file annotation                                                                          |
| `2026-09-18_08-14_buildflow-treefmt-incident-and-nix-checker-false-positives.md` | ANNOTATE → ARCHIVE | incident fixed at `4c00216`; the 2026-12-01 dprint incident closed the convergence question (`c3f00be`); remainder: statix in CI, AGENTS conventions; upstream BuildFlow items parked in ROADMAP theme 6               |
| `2026-09-18_14-46_test-depth-table-fixtures-and-hm-in-nixos-vm.md`               | ANNOTATE → ARCHIVE | both Test-depth rows executed (`c48503f`, `ed56473`); remainder: test-key decoupling, `header`-pin kill-switch, tests/README docs                                                                                      |
| `2026-09-21_15-45_fastfetch-on-login-feature-session-report.md`                  | ANNOTATE → ARCHIVE | feature shipped in v0.1.5; pty stall root-caused in report #2; remainder: fish wording, README greeting subsection, shell nodes, kill-switch of the ANSI assertion                                                     |
| `2026-09-21_17-38_v0.1.5-release-and-pty-stall-root-cause.md`                    | ANNOTATE → ARCHIVE | newest report at pass time; tag pushed, CI green, consumers re-pinned; remainder: v0.1.5 Release object plus the same fastfetch follow-ups as report #1                                                                |

Same pass, in place (not moved): the struck items in the 2026-04/05 archives
that carried the pre-canon `→ TODO_LIST … — still open` tail were re-verdicted
against the code (104 lines: `done at <hash>`, `NOT-DO`, or a routed arrow),
and the two non-canon `## F. Top 25 …` headings were renamed to `## f)` so
their items are visible to the gates.

## Earlier archives

`2026-04-04_*`, `2026-04-30_*`, `2026-05-02_*`, `2026-08-22_*` and
`2026-08-29_12-51_*` / `2026-08-29_issue-1-kbd-interactive-keys-only.md` were
annotated and archived by the 2026-08-22 and 2026-08-29 docs-health passes
(see `TODO_LIST.md` "Resolved decisions" and the 2026-08-29_13-41 report for
their manifests).
