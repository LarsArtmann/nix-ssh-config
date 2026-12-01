# Roadmap

> Long-term direction and raw ideas. Items here are NOT actionable tasks.
> When an idea is refined into bounded work, it moves to `TODO_LIST.md`.

## Themes

### 1. Cross-platform reach

The server module today is NixOS-only. macOS machines are served by the client
module alone.

Raw ideas:

- `darwinModules` output configuring macOS sshd via nix-darwin — parked with
  reason (2026-08-29): effort is a settings _mapping_ onto nix-darwin's
  services.openssh surface plus launchd specifics, and the repo has no Darwin
  CI runner to prove it at runtime (the whole point after v0.1.0). First
  bounded step when revived: a mapping table nix-darwin settings ← our
  crypto/hardening profile, reviewed without code
- Darwin CI coverage for the OrbStack/Colima include logic (needs a Darwin
  runner or a mock of `builtins.pathExists`)

### 2. Ecosystem integration

Raw ideas:

- age / sops-nix integration for private key distribution. Design skeleton:
  (a) never ship private keys in this flake (public output, public repo);
  (b) scope = a _guide_ + example wiring sops-nix secrets for the client's
  identity files, not a new module option; (c) open question: per-host
  key placement via `age.identityPaths` vs HM `sops.secrets` — decide when
  the first consumer needs it
- Flake overlay pinning a specific OpenSSH version alongside the crypto profile
  — decision: parked. Pinning delays security updates and cuts against the
  "profile works over any modern OpenSSH" story; the compatibility matrix +
  `ssh -Q` runtime check already catch support gaps. Revisit only when an
  algorithm we need is newer than what nixpkgs ships
- `nixos-generate-config` interplay study (avoid fighting imperative sshd config)
  — parked with reason: our module only writes `services.openssh.settings` and
  two `/etc` files, all of which nixos-generate-config leaves alone; no fight
  observed in any consumer (2026-08-29). Reopen only if a consumer reports
  generated hardware-configuration interference.
- ~~Retire downstream workarounds once a tagged release ships them~~ telephony
  done (its `extraSettings.KbdInteractiveAuthentication` workaround is gone
  from every `.nix` file, verified 2026-12-01); pbx-artmann still carries the
  belt-and-braces line — TODO_LIST "Open items" row 37

### 3. Test depth

Raw ideas:

- Multi-node NixOS test: this flake's client connecting to this flake's server,
  end-to-end — DONE (2026-08-29: handshake, negotiated ML-KEM, wrong-key
  rejection, banner delivery; 2026-09-18: the remaining delta — putting
  the Home Manager client module itself inside the VM — closed, see
  below)
- `sshd -T` exact-match runtime validation (was part of the removed VM test;
  restore alongside it)
- Positive prompt-path test: deliberately enable a PAM prompt module (or
  `unixAuth`) and prove `KbdInteractiveAuthentication no` blocks a real
  prompted-then-rejected exchange end-to-end. Refined design (2026-08-29):
  VM variant with `kbdInteractiveAuthentication = true` + `usePAM = true` +
  a passwordless-locked test user; drive `ssh -o PreferredAuthentications=
keyboard-interactive` under `sshpass` with a known-wrong password and
  assert refusal in the same run that already asserts the negative path.
  Bounded ~90min task when picked up; the method-list + golden assertions
  are the interim guards
- ~~HM-in-NixOS-VM evaluation~~ DONE (2026-09-18): implemented per
  `docs/designs/hm-in-nixos-vm.md` — activation script, real login
  through the rendered config (module-negotiated ML-KEM, banner), and
  ControlMaster socket in the activation-created dir are runtime-proven
  in `tests/checks.nix`; kill-switch tested (tampered port fails the
  login subtest)
- ~~Table-driven fixture host in the HM eval~~ DONE (2026-09-18) —
  adopted ahead of the "next host-level option" trigger: isolation
  rows asserted by full-block equality in `tests/checks.nix`
  (`hostFixtures`)
- `hmBlock` representation-drift watch: re-verify the `.data` unwrap (and the
  `header`-in-data pin) after every Home Manager lock refresh; also watch
  HM's `matchBlocks`/`enableDefaultConfig` deprecation window (the eval
  fixtures use `settings` natively and may start warning)
- ◇ Data-driven per-node boot-wait table for the VM test (generalize the
  kbd-server `wait_for_unit` and the client route-wait lessons); named
  Python helpers refactor if the subtest list keeps growing; a
  `prohibit-password` variant `sshd -T` golden for the matrix profile;
  golden auto-regen mode behind a label; a crypto property test that no
  algorithm appears twice in the rendered `sshd -T` lists; table-pattern
  uniformity for the NixOS-side eval fixtures

### 4. Post-quantum completion

ML-KEM key exchange is deployed; authentication signatures remain classical.

Raw ideas:

- ML-DSA (FIPS 204) signature support the moment OpenSSH ships it — watch
  upstream; no implementation timeline exists today. RECURRING check:
  scan the OpenSSH release notes at each quarterly matrix re-verification
  (next: 2026-12-01); the `ssh -Q` subtest fails the VM the moment a key
  type would be needed but unsupported
- Quarterly re-verification cadence for the README OpenSSH compatibility
  matrix against upstream release notes (watch the OpenSSH release feed).
  RECURRING: next re-verification due 2026-12-01, then quarterly
- Re-evaluate the algorithm lists whenever OpenSSH deprecates entries (the
  single source of truth in `modules/shared/crypto.nix` makes this a one-file
  change)
- Track the sntrup IANA vs `@openssh.com` dual name
  (`sntrup761x25519-sha512` and its `@openssh.com` alias both live in
  `modules/shared/crypto.nix`) until nixpkgs drops one — an input to the
  quarterly matrix procedure

**Quarterly matrix re-verification procedure** (owner: maintainer;
next due 2026-12-01, then quarterly):

1. Read the OpenSSH release notes since the last verified version:
   https://www.openssh.com/releasenotes.html — note every new KEX,
   cipher, MAC, key type, and every deprecation/removal.
2. Diff against `modules/shared/crypto.nix` (all four lists):
   new post-quantum or AEAD entries → add, run the full gate, check
   `ssh -Q` VM coverage; removed/deprecated entries → remove, regen the
   golden (`scripts/regen-golden.sh`), update README's matrix.
3. Trust CI for the pin check: the `ssh -Q supports every configured
algorithm` VM subtest goes red the moment the nixpkgs pin drops or
   renames an entry.
4. Grep the release notes for "ML-DSA" / "FIPS 204"; if present,
   refine a TODO row for signature support.
5. Append the re-verification date to the log below.

Re-verification log: 2026-08-29 (plan-2 session, nixpkgs 2026-08-26
lock) · _2026-12-01 due_.

**ML-DSA watch checklist** (execute at each quarterly re-verification):

- grep the release notes for `ML-DSA`, `FIPS 204`, `mldsa`
- check `ssh -Q hostkey-sig-algs` / release notes for a `mldsa*`
  algorithm name and its exact IANA identifier
- when it lands: add to `modules/shared/crypto.nix` (host-key list +
  `*String` variant), extend the VM test with a negotiation assertion,
  regen the golden, update README's Post-Quantum Status section, cut a
  feature release
- until then: nothing to do — signatures stay classical by design

### 5. Module surface candidates

Raw ideas for options/features, most needing only a design pass before they
become bounded TODO_LIST rows:

- ~~`UsePAM` passthrough option~~ done (`usePam`, v0.1.3 work) ·
  ~~`AuthenticationMethods` option~~ done (v0.1.3 work) ·
  ~~`services.ssh-server.listenAddresses`~~ done (v0.1.3 work) ·
  ~~Host `certificateFile`~~ done (`be698ea`) ·
  ~~Client keepalive/`ControlMaster`/`UpdateHostKeys` as options~~ done
  (`controlMaster`, `updateHostKeys` host options) ·
  ~~`PerSourcePenalties` / `MaxStartups` hardened defaults~~ done (explicit
  defaults, snapshot-guarded) · ~~`sntrup761x25519-sha512` IANA alias~~
  done (`8867c43`)
- Host `match` blocks (`ssh-config.hosts.*.match`) — designed in
  `docs/designs/host-match-blocks.md`, not implemented
- `AuthorizedPrincipalsFile` option (one option + tests); per-user
  authorized keys as a first-class option (the example shows the
  `users.users.<name>.openssh.authorizedKeys.keys` pattern today)
- `nixosConfigurations`-style example host output for copy-paste consumers
  (needs a design line first)
- ◇ fastfetch presentation/preset options (preset, args, minimal theme) for
  the login greeting — only if the look ever matters

### 6. CI & infrastructure

Raw ideas:

- Binary-cache strategy for CI (attic / GitHub Actions cache) so VM-test
  rebuilds stop costing minutes cold; magic-nix-cache has deprecation signals
  and the self-hosted cache flaps (502s observed 2026-08-29)
- Automated release gate: tag → build → VM test → changelog compare-links
  valid → `gh release create`, one flow
- Hermetic dprint revisit: plan 2's D1 chose prettier over dprint because
  dprint's WASM plugins cannot load in the sandboxed CI format check
  (network off). Revisit when either (a) treefmt-nix vendors dprint
  plugins into the nix store (watch treefmt-nix releases for dprint
  plugin support) or (b) nixpkgs ships dprint plugins as store packages.
  Until then prettier stays; the `dprint.json` removal is not up for
  reconsideration in itself
- Track the maintainer's `~/.config/crush/skills` agent-tooling directory
  in a dotfiles repo (decision D5, plan 3: yes — the docs-health tooling
  exists only untracked in the home dir; creating the repo is maintainer
  setup work, outside this repo's scope)
- age / sops identity guide: OUTLINED (2026-08-29) —
  `docs/designs/sops-identities-guide-outline.md` (scope frozen: guide +
  example, no module option; per-host placement decision tree inside)
- BuildFlow watch: re-check upstream for a per-rule findings suppression key
  before un-skipping `nix-checker` or `dprint-format` in `.buildflow.yml`
  (whole-tool skip is the only mechanism; `dprint-format` skipped at
  `c3f00be` after the 2026-12-01 formatter incident); file the
  port-collision false-positive issue upstream (client `port` options are
  not binders; VM test ports live in isolated namespaces); consider
  `deadnix` parity with the consumers' pre-commit sets; a negative control
  for the format gate
- Release-tooling hardening family: `scripts/verify-release.sh` (release
  exists, isLatest, non-empty body, compare links resolve) wired on
  `release` events; a synthetic new-version path for the `release-script`
  CI job; a `tags: ['v*']` trigger decision; a CHANGELOG lint (every
  `Fixed` entry names its guard; dates never in the future); `release.sh`
  asserting `[Unreleased]` is empty before tagging; `bats` tests for the
  refusal paths; a release-runbook appendix in CONTRIBUTING
- Upstream contributions: nixpkgs docs candidates for the `settings`
  freeform-vs-option split (lists vs pre-joined strings) and the
  `listenAddresses` `atom` type surprise; an HM docs note that a `settings`
  block's `.data` carries its `header` line
- Canary: also eval the consumer's test VM configs (`tests/ssh.nix` hosts)
  — they exercise different option paths than the production hosts;
  single-source the pre-push hook content with the CI gate list
- VM cost watch: measure the `check` job duration after the HM client node
  and the kbd-server node; if the VM test passes ~6 min in CI, split the
  suite (`nixos-vm-sshd` vs a separate HM-client VM check). Also consider a
  separate fast `--all-systems --no-build` eval job for quicker feedback,
  and skipping the VM in the pre-push hook for docs-only changes
- ~~`nix flake update` cadence decision (inputs move on nixos-unstable)~~ decided 2026-08-29: the weekly GitHub workflow (`.github/workflows/update-flake-lock.yml`) opens a labeled PR every Monday; merge only with green checks. Security-relevant consumers pin release tags (see nix-internatial-telephony's `v0.1.2` pin) rather than chasing branches

## Non-goals

Things we are deliberately NOT pursuing and why:

- **Legacy-OpenSSH fallback KEX (e.g. `diffie-hellman-group14-sha256`):** the
  modern-only lists are the point; the README documents the OpenSSH >= 6.5
  requirement and `extraOptions`/`extraSettings` exist as escape hatches.
- **`x86_64-darwin` support:** deprecated in Nixpkgs 26.05; filtered out of
  `systems`.
- **Makefile / justfile task runners:** `flake.nix` is the single task runner in
  LarsArtmann projects.
- **Renaming the `ssh-config.*` option namespace to dotted Nix convention:** a
  breaking API change with no functional gain; deferred to a hypothetical v2.0
  if ever.

## Open questions

Settled: the "keep or remove the `home-manager` flake input" question was
resolved — keep, it powers the Home Manager evaluation checks via
`homeManagerConfiguration` and has already caught real issues.

Also settled (recorded with rationale in `TODO_LIST.md` "Resolved
decisions", plan 2 D1–D5): v0.1.0 disposition (leave it), `sshKeys` output
future (keep), SECURITY.md (pointer file, created 2026-08-29), ARCHITECTURE
placement (stay in AGENTS.md), dprint policy (prettier via treefmt).

Still open (maintainer calls, no code change implied):

- **`aarch64-darwin` CI runner**: `aarch64-darwin` is a supported system but
  its checks never run in CI (x86_64-linux + aarch64-linux only); a macOS
  runner costs money — buy one or keep darwin eval-only (also the
  precondition for revisiting `darwinModules`).
- **Client-side greeting for unmanaged hosts**: evaluate
  `RemoteCommand`/`LocalCommand` hacks for a fastfetch greeting on hosts
  that do not run the server module, and almost certainly reject them as a
  non-goal (product call; today only the server module greets).
- **SystemNix pinning**: `nix-ssh-config` floats on `master` there (the
  canary covers telephony, not SystemNix) — pin to a release tag or keep
  floating (repo: SystemNix; TODO_LIST "Open items" row 38 holds the
  module-adoption half).
