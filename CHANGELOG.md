# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.6] — 2026-12-01

### Changed

- **VM test: the fastfetch greeting subtest now runs a real interactive
  pty session.** The v0.1.5 tag carries the injected-`SSH_TTY`
  approximation; on `master` sshd itself sets `SSH_CONNECTION`/`SSH_TTY`
  for a forced-TTY login, `bash -lc` re-enters `/etc/profile`, the
  assertion is ANSI-stripped (fastfetch colorizes labels on a TTY) and
  stdin is detached with `</dev/null` (a `-tt` session bridged to the
  driver console never EOFs — the root cause of the pty stall)

### Fixed

- **fish login-greeting wording corrected** in the `fastfetchOnLogin`
  option description, module comment and AGENTS.md: fish consumes
  `environment.loginShellInit` through its foreign-env shim by default
  (raw POSIX text in `fish/foreign-env/loginShellInit`);
  `programs.fish.useBabelfish = true` swaps that for a build-time
  babelfish translation (`fish/loginShellInit.fish`). The shipped
  "babelfish-translated" phrasing described only the non-default mode
- **VM test boot race hardened**: the client node now waits for a default
  route before its first client→server contact (`start_all()` does not
  guarantee every node finished booting; the `kbd-server` subtest already
  waited explicitly)
- **VM fastfetch negative assertions were vacuous against colorized
  output** (found by the marker kill-switch, 2026-12-01): a FIRED
  fastfetch colorizes its labels on a real pty (`ESC[36mOS ESC[0m:`), so
  the literal `OS:` never appears in raw output and the
  `"OS:" not in output` checks passed even when the hook fired — the
  marker subtest survived a marker guard removed entirely. All negative
  assertions now ANSI-strip before checking
- **VM test can no longer hang for an hour on a wedged guest**: the test
  driver's default global timeout is one hour, so a guest that stopped
  getting CPU (observed twice on 2026-12-01, both times with the first
  client ssh outstanding) cost an hour of silence before CI reported
  anything. The test now sets `globalTimeout = 900` and its first
  key-auth assertion is bounded to 120 s and reports status plus output

### Added

- SECURITY.md: direct advisory link, response-time targets (7 days
  assessment, 30 days fix) and a security-practices section
- `.buildflow.yml` skips BuildFlow's `dprint-format` step: dprint and
  this repo's treefmt (nixfmt + prettier) disagree on Markdown table
  padding and YAML quote style, so each BuildFlow run flipped the same
  files back and forth (2026-12-01)
- `nixos-fastfetch-fish` check: both fish transports
  (`fish/foreign-env/loginShellInit` raw POSIX, build-time
  babelfish-translated `fish/loginShellInit.fish`) must carry the
  greeting hook; building the babelfish file also proves the hook's
  POSIX sh translates
- `nixos-fastfetch-login` merge row: a consumer's own
  `environment.loginShellInit` coexists with the module hook
  (`types.lines` concatenation) — neither silently wins
- VM subtests: the greeting also fires through a real-pty **zsh**
  login (`/etc/zprofile` → `/etc/profile` path), and a nested-login-
  shell subtest proves once-per-session (the wrapper greets once and
  exports `SSH_FASTFETCH_SHOWN`; nested login shells inherit it —
  exactly one greeting, over-greeting caught red with the marker check
  killed). Discovered en route: sshd runs `-tt` forced commands
  through a login-ish shell, so the greeting fires before the forced
  command — a preset marker inside the command string cannot work
  (env-probe proven)

## [0.1.5] — 2026-09-21

### Changed

- **Keys-only root login now emits `PermitRootLogin "prohibit-password"`
  instead of `"yes"`.** The value is a matrix over the two options:
  `no` when `allowRootLogin = false` (unchanged), `prohibit-password`
  when root login is allowed but `passwordAuthentication` is off,
  `yes` only when both are on. Under keys-only operation the two are
  runtime-identical (root has no password channel either way), but the
  new value is self-defending: if a downstream consumer ever flips
  passwords on, root stays keys-only instead of silently gaining
  password logins. Both production consumers that used
  `allowRootLogin = true` carried inline comments explaining their
  `"yes"` was "really" prohibit-password — the module now encodes that
  posture and the comment debt disappears. Override via
  `extraSettings.PermitRootLogin` if a password-less 2FA root flow
  ever needs plain `"yes"`; the `allowRootLogin` option documentation
  spells out the full matrix
- **`nix-systems` input removed.** The supported systems
  (`aarch64-darwin`, `x86_64-linux`, `aarch64-linux`) are now a
  literal list in `flake.nix`; the input existed only to filter out
  `x86_64-darwin`, and dropping it removes one node from every
  consumer's input graph

### Added

- **fastfetch greeting on interactive SSH logins (`fastfetchOnLogin`,
  default on).** Every interactive SSH login now runs fastfetch — but
  only when the binary is installed on the host, so hosts without it
  behave exactly as before and the option is safe to leave on
  everywhere. The hook lives in `environment.loginShellInit` (the one
  hook bash, zsh and fish all execute for login shells — NixOS's
  `/etc/profile` never sources `/etc/profile.d`) and guards on
  `SSH_CONNECTION`, `SSH_TTY` and a once-per-session marker: scp, sftp
  subsystems, remote commands, local logins and scheduled jobs stay
  silent. Asserted by the new `nixos-fastfetch-login` eval check
  (content checks now 22 per system, 23 on Linux) and runtime-proven
  in the VM (fires on a forced-TTY login through real sshd, silent
  for non-interactive commands and local shells). Opt out with
  `services.ssh-server.fastfetchOnLogin = false`
- **Table-driven host fixtures in the Home Manager eval**: the single
  kitchen-sink `full` host is replaced by an isolation table in which
  every host-level option gets its own host that sets only that option,
  and every row is asserted by full-block equality — whole-block
  comparison catches directives leaking into the wrong host block,
  which per-field lookups never could. On its first run the stronger
  assertion immediately surfaced that Home Manager stores the block
  header line (`Host <alias>`) inside the block data alongside the
  directives; that header is now pinned too. The three `hm-host-*`
  check families are generated from the table; check count unchanged
  (21 per system, 22 on Linux)
- **The Home Manager client module now runs inside the VM integration
  test (HM-in-NixOS)**: the client node activates the module for a
  `client` user, so the module — not just a plain ssh binary — gets
  runtime proof: the activation script creates `~/.ssh/sockets` with
  mode 700, the rendered `~/.ssh/config` drives a real key login
  against the hardened server (negotiating ML-KEM through the module's
  own crypto defaults, banner delivered), and a ControlMaster socket
  lands in the activation-created dir. The existing root-driven
  subtests remain as the no-HM control path. Kill-switch-proven:
  a tampered host port fails exactly the login subtest (design:
  `docs/designs/hm-in-nixos-vm.md`)
- Root-login emission coverage: the new `nixos-root-login-modes`
  check family asserts both non-default matrix cells
  (`prohibit-password` for keys-only root, `yes` with passwords) via
  two dedicated eval fixtures — the `allowRootLogin = true` branch
  every production consumer uses previously had zero check coverage.
  Content checks now number 21 per system (22 on Linux)
- Consumer-compat canary CI job: evals the public
  nix-international-telephony NixOS configurations against this
  repository's checkout via `--override-input`, so breaking module
  changes fail CI before a consumer updates. Runs per push, per PR and
  weekly; wired into the checks-summary aggregation gate
- README "Consumers & Versioning" (float vs pin-to-tag policy, the
  canonical `follows` block, the `builtins.attrValues sshKeys`
  pattern, the hypothetical-2.0 rename heads-up) and "Verify Your
  Wiring" (eval one-liners for effective sshd settings, the
  authorized_keys `0444` copy-mode guarantee, the rendered Home
  Manager config, plus the vacuous-without-`enable` trap); the server
  example now shows the `attrValues` key pattern and documents the
  root-login matrix

### Fixed

- The VM prompt-path positive control no longer races kbd-server's
  boot: the subtest now explicitly waits for the variant node's sshd
  before probing it. It previously relied on earlier subtests being
  slow enough — a fast client (the new HM-in-NixOS activation and
  subtests finish in under a second) reached the probe while
  kbd-server was still booting ("Connection refused", observed
  2026-09-18)
- `docs-option-inventory` no longer treats file paths as option
  references: AGENTS.md's consumer table cites the SystemNix module
  file `programs/ssh-config.nix`, and the `/` before `ssh-config.`
  slipped past the flake-name guard and failed the check with a
  phantom `ssh-config.nix` option. Path components are now rejected
  alongside the `nix-ssh-config.*` flake name

## [0.1.4] — 2026-09-17

### Fixed

- **PAM-backed two-factor auth actually prompts now.** Enabling
  `services.ssh-server.kbdInteractiveAuthentication` for 2FA was silently
  broken on current nixpkgs: upstream ties the sshd PAM service's
  `unixAuth` flag to `PasswordAuthentication`, so a keys-only host's sshd
  PAM auth stack degraded to plain `pam_deny` and every
  keyboard-interactive prompt was refused before PAM could question the
  user. The module now forces `security.pam.services.sshd.unixAuth = true`
  when the prompt path is explicitly enabled (and `usePam` is not `false`).
  Found by the new VM prompt-path positive control; guarded by a new
  `nixos-kbd-interactive` eval assertion

### Added

- Prompt-path runtime proof: a second VM sshd node deliberately enables
  the keyboard-interactive + PAM recipe for a LOCKED test user; the test
  drives `sshpass` end-to-end, requires a real `keyboard-interactive/pam`
  exchange in the sshd journal, and requires the wrong password to be
  refused — while the hardened default node must refuse the exchange
  outright (no kbd-interactive lines in its journal). The positive
  control's kill-switch (give the user the probed password → subtest red)
  is exactly what exposed the PAM bug above
- Port property tests: `nixos-port-bounds` and `hm-port-bounds` prove via
  `builtins.tryEval` that out-of-range ports (`65536`, `-1`) are rejected
  at evaluation time on every port-carrying option — server `port`,
  `listenAddresses` sub-ports, and client host blocks — forcing the real
  consumer wiring, not just the type declarations
- Docs & DRY: README recipes for `listenAddresses` and the
  `usePam`/`authenticationMethods` two-factor setup; the pre-push gate
  hook and the new `scripts/regen-golden.sh` documented in CONTRIBUTING;
  stale AGENTS check counts corrected; the VM testScript's seven repeated
  ssh option strings hoisted into one variable; the server example now
  shows the full 2FA recipe including the PAM `unixAuth` pin
- Process: the strikethrough lint lives in
  `scripts/check-strikethrough.sh` (one source for local and CI), a new
  `release-script` CI job proves `scripts/release.sh` refuses an existing
  tag and verifies the CHANGELOG compare link resolves (HTTP check)
  before tagging, the CI check job runs on a pinned `ubuntu-24.04` plus a
  Sunday cron gate and uploads the VM transcript on failure,
  `SECURITY.md` names GitHub private vulnerability reporting as the
  disclosure channel, and `.github/RELEASE_NOTES_TEMPLATE.md` skeletons
  hand-written release notes

## [0.1.3] — 2026-08-29

### Added

- VM runtime proof for the headline claims: the integration test now asserts
  the client actually **negotiates** `mlkem768x25519-sha256` (`ssh -vv`
  transcript), that the installed OpenSSH supports every configured KEX,
  cipher and MAC (`ssh -Q` cross-check against the crypto lists), that an
  unauthorized key is rejected with the publickey-only method list, and that
  the legal banner is delivered to connecting clients — post-quantum KEX is
  a tested runtime fact, not a config claim
- Docs-drift guards: `docs-option-inventory` requires README's option tables
  to match the modules' real option inventories exactly (both directions),
  and `docs-check-count` requires FEATURES.md's per-system content-check
  counts to match the actual checks — the drift class behind "13 checks" and
  stale option tables now fails CI mechanically
- Client runtime proof: `hm-ssh-g-preview` runs `ssh -G` against the rendered
  `~/.ssh/config` and asserts the effective settings a real client would use
  (hostname, user, port plus the full AEAD cipher, ETM MAC and post-quantum
  KEX lists), and `hm-rendered-config` pins the generated file's section
  headers and crypto directive text
- VM golden snapshot: `tests/sshd-t-golden.txt` captures the effective
  `sshd -T` output of every directive the server module controls; the VM
  test fails with a precise key-by-key diff if runtime behavior drifts
- Option wins: server `listenAddresses` (bind specific `addr:port` pairs)
  and an explicit hardened `LoginGraceTime = 30` default (upstream: 120s
  plus random jitter since OpenSSH 9.9); client host `certificateFile`;
  the sntrup761 IANA alias (`sntrup761x25519-sha512`) is configured
  alongside the `@openssh.com` name; `examples/server.nix` now shows the
  evaluated per-user authorized-keys pattern
- Option batch 2: server `usePam` (null leaves the NixOS default true,
  false is a PAM-free host) and `authenticationMethods` (comma-chained
  two-factor auth) options; client per-host `controlMaster` and
  `updateHostKeys` overrides; explicit `MaxStartups = "10:30:60"` and
  `PerSourcePenalties = true` defaults (both overridable via
  `extraSettings`)
- flake.lock refreshed (nixpkgs 2026-08-26, home-manager 2026-08-27) with
  the full gate green on the new lock; a weekly PR-based update workflow
  and `scripts/release.sh` (dry-run capable) round off the release flow
- `SECURITY.md` as a pointer to the README-owned threat model, with a
  private disclosure path; TODO_LIST reduced to the remaining bounded
  test-depth work after the 2026-08-29 execution pass

### Changed

- The check suite moved out of `flake.nix` into `tests/checks.nix` (a
  flake-parts module). `flake.nix` shrinks to ~60 lines of inputs, outputs,
  formatting and the dev shell; adding a test no longer means spelunking a
  900-line file. All check names and counts are unchanged
- CI: a `checks-summary` job aggregates both architecture gates into a
  single required status; caching is explicitly best-effort (`continue-on-error`,
  FlakeHub opted out) so a cache outage slows a run instead of failing it
- CI automation: Dependabot keeps the pinned Actions SHAs current, and a
  weekly workflow opens a labeled `nix flake update` PR for manual review
- Docs hygiene is now self-enforcing: prettier joins nixfmt in treefmt
  (`nix fmt` formats Markdown/JSON/YAML; the CI `format` check verifies it),
  replacing the unused `dprint.json` whose WASM plugins cannot load in the
  sandboxed CI. `CHANGELOG.md` itself is excluded (append-only by policy).
  README gains CI/release badges, and a strikethrough-balance lint guards
  the report annotation grammar

## [0.1.2] — 2026-08-29

### Fixed

- **Keys-only now means keys-only.** The server module never set
  `KbdInteractiveAuthentication`, so the NixOS default (`yes`, with `UsePAM
  yes`) survived `passwordAuthentication = false` and PAM-serviced prompts
  stayed available over keyboard-interactive — on configurations whose sshd
  PAM service permits Unix passwords (and on any host adding PAM modules
  such as OTP/2FA), account passwords were still accepted (issue #1). New
  option `services.ssh-server.kbdInteractiveAuthentication` defaults to
  `passwordAuthentication` and is emitted into `services.openssh.settings`;
  set it to `true` explicitly for PAM-backed two-factor auth. Guarded by the
  new `nixos-kbd-interactive` eval check, extended
  `nixos-password-auth-disabled`/`nixos-custom-settings` assertions, and two
  new VM subtests (`sshd -T` plus an end-to-end assertion that the server
  offers publickey auth only); every new assertion was deliberately broken
  once to prove it fails

## [0.1.1] — 2026-08-22

The global-keys bugfix release. v0.1.0's `services.ssh-server.authorizedKeys`
never worked at runtime; if you rely on it, pin `v0.1.1` or later.

### Fixed

- **Global authorized keys now actually authorize.** The
  `/etc/ssh/authorized_keys` file was symlinked into `/nix/store`, and sshd's
  StrictModes silently rejects any AuthorizedKeysFile whose realpath crosses
  the world-writable store — every key-based login against a module-configured
  server failed while the keys looked present on disk. The file is now copied
  into `/etc` (`mode = "0444"`, the same mechanism upstream NixOS uses for
  `/etc/ssh/authorized_keys.d/*`). Found by the restored VM integration test
  on its first run

### Added

- QEMU integration test (`checks.x86_64-linux.nixos-vm-sshd`): boots a real
  VM, asserts the runtime `sshd -T` hardening, and performs an actual
  key-based login (restored from the pre-flake-parts suite, which had never
  tested login)
- Host convenience options: `proxyJump`, `forwardX11`, `localForwards`,
  `remoteForwards`, `dynamicForwards` — structured values handed to Home
  Manager's native renderer
- `examples.client` / `examples.server` flake outputs (copy-ready modules,
  exercised by a check on every system)
- Banner hardening: `bannerText` rejects control characters at evaluation
  time; the default banner moved to `modules/shared/banner.nix`
- Markdown link checking (lychee) and a native aarch64-linux CI job

### Changed

- Test assertions are Nix attribute equality (`assertEq`) instead of
  serialized-JSON grepping; every assertion family was deliberately broken
  once to prove it fails
- Test fixtures use a throwaway keypair (`tests/test-key{,.pub}`), never
  personal keys
- README's OpenSSH compatibility matrix verified against upstream release
  notes 6.5 → 10.0, with corrections (ML-KEM available by default since 9.9,
  sntrup761 disabled by default upstream) and documented nixpkgs pinning
  guidance

## [0.1.0] — 2026-08-22

First tagged release. Everything below is the net difference between the
initial commit and this tag.

### Added

- Home Manager SSH client module (`homeManagerModules.ssh`): hardened global
  defaults, per-host blocks with user inheritance, GitHub.com preset,
  OrbStack/Colima includes on Darwin, `~/.ssh/sockets` activation script
- NixOS SSH server module (`nixosModules.ssh`): hardened sshd defaults, global
  authorized keys, legal banner, user allow-list, `extraSettings` escape hatch
- `modules/shared/crypto.nix` — single source of truth for all SSH crypto
  algorithms (Nix lists plus comma-joined `*String` variants), imported by both
  modules
- `modules/shared/banner.nix` — the default legal banner as an importable
  constant (byte-identical to the original inline default)
- Banner validation: `services.ssh-server.bannerText` rejects control
  characters (anything outside printable ASCII, newline and tab) at evaluation
  time, because they can corrupt the sshd banner channel
- `sshKeys` flake output exposing tracked public keys (`lars`, `lars-evo-x2`)
- Content test suite (`nix flake check`), all Nix attribute-equality based
  (`assertEq`, no serialized-JSON grepping):
  - client: real `programs.ssh.settings` forcing, `*` global defaults,
    `github.com` preset, host blocks, user inheritance, per-host
    port/identityFile/keepalives, `extraOptions` merging
  - server: crypto lists and string forms (guards the list-vs-string settings
    quirk), authorized keys file, banner path and text, custom port,
    `extraSettings` override, disabled-state no-op, module assertion suite
  - every assertion family was kill-switch tested (deliberately broken once
    to prove it fails)
- Formatting via treefmt-nix/nixfmt (`nix fmt`), enforced as a `checks.*.format`
  derivation and in CI
- `devShells.default` with the `nil` Nix language server
- CI pipeline (`.github/workflows/check.yml`)
- Documentation: `CONTRIBUTING.md`, `CHANGELOG.md`, `AGENTS.md`, `TODO_LIST.md`,
  `ROADMAP.md`, `FEATURES.md`; README crypto rationale, OpenSSH compatibility
  matrix (verified against upstream release notes 6.5 → 10.0), post-quantum
  status, and nixpkgs pinning guidance
- `.envrc` (direnv) and `.editorconfig`
- flake-parts based flake architecture with `nix-systems` system list

### Changed

- Host `user` is optional — inherits from `ssh-config.user`, which defaults to
  `config.home.username` (was hardcoded to a personal username)
- `types.port` (0–65535) instead of `types.int` for port options
- `extraSettings` now validates types (str, int, bool only)
- Banner path uses `lib.mkDefault` for composability
- Home Manager client migrated from deprecated `matchBlocks` to
  `programs.ssh.settings` with upstream PascalCase directive names
- Dropped `x86_64-darwin` from supported systems (deprecated in Nixpkgs 26.05);
  supported: `aarch64-darwin`, `x86_64-linux`, `aarch64-linux`

### Fixed

- CI `Check` workflow: `nix flake check --all-systems` attempted to build
  foreign-system check derivations (e.g. `aarch64-darwin` on an x86_64-linux
  runner), failing every run since inception with "platform mismatch". The
  workflow now evaluates all systems with `--no-build` and builds only the
  native-system checks. Verified green on GitHub — the first passing runs in
  the repository's history
- Home Manager eval check forced `matchBlocks`, which has been empty since the
  settings migration — the client module had zero effective coverage while
  appearing green
- Test evals embedded a personal public key; replaced with a throwaway
  ed25519 key that exists only for CI

### Removed

- `MIGRATION_TO_NIX_FLAKES_PROPOSAL.md` — all decisions implemented or
  documented elsewhere

[Unreleased]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.6...HEAD
[0.1.6]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.5...v0.1.6
[0.1.5]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.4...v0.1.5
[0.1.4]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.3...v0.1.4
[0.1.3]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/LarsArtmann/nix-ssh-config/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/LarsArtmann/nix-ssh-config/releases/tag/v0.1.0
