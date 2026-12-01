# nix-ssh-config

A Nix flake providing modular, hardened SSH client & server configurations for NixOS and nix-darwin. Secure by default, post-quantum ready (ML-KEM hybrid key exchange). Consumed as a flake input by other NixOS/Home Manager configurations.

---

## Commands

```bash
nix flake check --all-systems --no-build   # Evaluate checks on ALL supported systems (no building)
nix flake check                            # Build + run the current system's checks
nix fmt                                    # Format all files (treefmt via treefmt-nix)
nix fmt -- --fail-on-change                # CI-mode: fail if files need formatting
nix develop                                # Dev shell with nil (Nix LSP)
statix check                               # Nix anti-pattern linter (CI: check job; keep clean locally too)
```

Pre-push pre-flight (one command, run all local gates in CI order):

```bash
nix fmt -- --fail-on-change && statix check && nix flake check --all-systems --no-build && nix flake check
```

CI (`.github/workflows/check.yml`) has five jobs: `check` (x86_64-linux, runs the gates above — fmt, statix, both nix flake checks — plus a lychee markdown-link check), `check-aarch64` (native arm64 runner, same gate), `consumer-compat` (canary: evals the public nix-international-telephony configs against this checkout via `--override-input`), `release-script` (guard-logic proof), and `checks-summary` (aggregation gate for branch protection). All steps must pass.

### Supported systems

`aarch64-darwin`, `x86_64-linux`, `aarch64-linux`, as a literal `systems` list in `flake.nix`. **`x86_64-darwin` is excluded** (deprecated in Nixpkgs 26.05). The list was inlined (2026-09-18) from the former `nix-systems` input + filter — one less input for consumers to follow.

### Why `--all-systems` needs `--no-build`

`nix flake check --all-systems` alone tries to **build** foreign-system check derivations (e.g. `aarch64-darwin` `runCommand` on an `x86_64-linux` runner) and fails with `platform mismatch`. Evaluate all systems with `--no-build`, build only the native system. Do not "simplify" this back to bare `--all-systems` — it broke every CI run until it was fixed.

---

## Architecture

```
modules/
├── shared/crypto.nix        # Single source of truth for ALL crypto algorithms
├── shared/banner.nix        # Default legal banner constant (byte-stable)
├── home-manager/ssh.nix     # Client config  → homeManagerModules.ssh
└── nixos/ssh.nix            # Server config  → nixosModules.ssh
tests/
├── checks.nix               # The whole check suite as a flake-parts module
└── test-key{,.pub}          # Throwaway CI keypair (fixtures + VM test)
examples/                    # Copy-ready client/server modules → examples.*
```

- **`modules/shared/crypto.nix`** — Defines four algorithm lists (`pqKex`, `aeadCiphers`, `etmMacs`, `modernHostKeys`) and their comma-joined `*String` variants. Both client and server import this. Any crypto change happens here and propagates to both.
- **Client** (`home-manager/ssh.nix`) — Options under `ssh-config.*`. Generates `programs.ssh.settings` blocks (`*` global defaults, `github.com`, plus user hosts). Has a Home Manager activation script that creates `~/.ssh/sockets` with mode 700.
- **Server** (`nixos/ssh.nix`) — Options under `services.ssh-server.*`. Generates `services.openssh.settings` plus `environment.etc` entries for authorized keys and banner. Guards everything with `lib.mkIf config.services.ssh-server.enable`.
- **Flake** — Built with flake-parts (`mkFlake { inherit inputs; }` receiving an attrset, not a bare module list) plus the treefmt-nix flakeModule. `flake.nix` stays small (~100 lines: inputs, modules/examples/sshKeys outputs, treefmt, devShell); **every check lives in `tests/checks.nix`** (imported as a flake-parts module) — new tests go there, not into flake.nix.

### Flake outputs

| Output                                | What                                                                                                                                                                                                                                                                                                                                                                           |
| ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `homeManagerModules.ssh`              | SSH client module (Home Manager)                                                                                                                                                                                                                                                                                                                                               |
| `nixosModules.ssh`                    | SSH server module (NixOS)                                                                                                                                                                                                                                                                                                                                                      |
| `examples.client` / `examples.server` | Ready-to-use example modules, exercised by `checks.*.examples-evaluate`                                                                                                                                                                                                                                                                                                        |
| `sshKeys`                             | Attrset of tracked public keys (`lars`, `lars-evo-x2`) — consumed as `nix-ssh-config.sshKeys.lars` etc.                                                                                                                                                                                                                                                                        |
| `checks.<system>.*`                   | 23 eval/content checks (24 on Linux: assertion checks are Linux-only) + one `format` (treefmt) gate; on x86_64-linux additionally `nixos-vm-sshd` (QEMU integration test — its client node runs the HM client module itself via HM-in-NixOS, so client config gets runtime proof). `docs-option-inventory`/`docs-check-count` red-flag README/FEATURES drift when these change |
| `devShells.<system>.default`          | `mkShellNoCC` with `nil` only — formatting comes from treefmt, not the shell                                                                                                                                                                                                                                                                                                   |
| `formatter.<system>`                  | treefmt (via treefmt-nix `flakeModule`, nixfmt enabled)                                                                                                                                                                                                                                                                                                                        |

There is **no** `apps` output. The VM integration test was restored (2026-08-22) and immediately caught a real runtime bug (see the StrictModes gotcha below).

---

## Critical gotchas

### NixOS sshd settings: lists vs strings (DO NOT get this wrong)

`services.openssh.settings` treats keys differently depending on whether they are **explicit NixOS options** or **freeform keys**:

| Directive                                       | Form expected                                         | Why                                   |
| ----------------------------------------------- | ----------------------------------------------------- | ------------------------------------- |
| `Ciphers`, `Macs`, `KexAlgorithms`              | **Nix list** — NixOS joins with commas                | Explicit options                      |
| `HostKeyAlgorithms`, `PubkeyAcceptedAlgorithms` | **Pre-joined string** (`crypto.modernHostKeysString`) | Freeform keys                         |
| `AuthorizedKeysFile`                            | **Space-separated string**                            | `sshd_config` format (multiple paths) |

This is why `crypto.nix` exports both list and `*String` variants. The server module uses lists for Ciphers/Macs/KexAlgorithms but strings for HostKeyAlgorithms/PubkeyAcceptedAlgorithms. Getting this wrong produces malformed `sshd_config`. Documented inline at `modules/nixos/ssh.nix`.

### Home Manager uses strings everywhere

The HM client uses `programs.ssh.settings` (freeform), so **all** crypto directives take the `*String` (comma-joined) form. Note the key name is `MACs` (mixed case) on the HM side, not `Macs`.

### `extraSettings` merges last (can override defaults)

On the server, `config.services.ssh-server.extraSettings` is merged with `//` **after** the hardcoded defaults. Consumers can override any default (e.g. `LoginGraceTime`). Keep this ordering when editing.

### `lib.mkIf` on `environment.etc` attrs, not on `.text`

The server uses `lib.optionalAttrs` wrapped around the `environment.etc` attrset, conditioned on whether keys/banner are provided. Do not move the condition onto `.text` — that produces a broken `environment.etc` entry.

### Global authorized_keys MUST be a copy, not a symlink (runtime-breaking)

`environment.etc."ssh/authorized_keys"` carries `mode = "0444"`. This is load-bearing: any mode other than `"symlink"` makes NixOS **copy** the file into `/etc`, while the default symlinks into `/nix/store`. sshd's StrictModes rejects every `AuthorizedKeysFile` whose realpath crosses the world-writable (1777) `/nix/store` — a symlinked global keys file is silently ignored at runtime ("Authentication refused: bad ownership or modes for directory /nix/store"), all key logins fail. Upstream NixOS uses the same copy trick for `/etc/ssh/authorized_keys.d/*`. The eval check `nixos-authorized-keys` and the VM subtest "not a symlink" both guard this; do not remove the mode.

### NixOS `/etc/profile` never sources `/etc/profile.d` (use `environment.loginShellInit`)

Debian instinct does not transfer: NixOS's generated `/etc/profile` sources only `set-environment` (which embeds `environment.extraInit`), `/etc/profile.local`, and `/etc/bashrc` — a file dropped in `environment.etc."profile.d/..."` is inert. The hook that bash (`/etc/profile`), zsh (`/etc/zprofile`) and fish (foreign-env shim by default, babelfish-translated when `programs.fish.useBabelfish` is set) all execute for **login shells only** is `environment.loginShellInit`. This is where the `fastfetchOnLogin` greeting lives (2026-09-21). Guard contract: `SSH_CONNECTION` (it is SSH) + `SSH_TTY` (interactive session with a TTY) + `command -v fastfetch` (installed) + `SSH_FASTFETCH_SHOWN` marker (once per session; survives `su` without `-` and tmux panes). scp/sftp subsystems and non-pty remote commands never source the hook (sshd runs them through a non-login shell), but `-tt` pty commands DO — sshd runs them through a login-ish wrapper, so `/etc/profile` (and the greeting) fires BEFORE the forced command (env-probe proven 2026-12-01: fastfetch's logo was emitted before the command's first `echo`, and a preset `SSH_FASTFETCH_SHOWN=1` inside the command string cannot suppress it — the once-per-session marker is therefore VM-proven via a nested login shell: wrapper greets once, nested `bash -lc` shells inherit the exported marker); local logins and `su -` lack `SSH_CONNECTION`. VM proof: `ssh -tt host 'bash -lc true' </dev/null` drives the full interactive path (real pty, sshd-set `SSH_CONNECTION`/`SSH_TTY`, login shell re-entering `/etc/profile`). The `</dev/null` is **load-bearing**: `-tt` bridges local stdin into the remote pty and the test driver's console stdin never EOFs, so every un-redirected `-tt` form stalls until the driver timeout (124) regardless of the remote command — proven by a variant matrix on 2026-09-21 (`tt true`/`tt bash -c`/`tt bash -lc` all stall; `tt true </dev/null` passes). When a `-tt` subtest hangs, suspect stdin first.

### `sshd -T` prints PascalCase

Modern OpenSSH prints effective config directives in documented PascalCase (`PasswordAuthentication no`), not lowercase. `grep 'passwordauthentication no'` matches nothing — use `grep -i` in tests.

### Home Manager wraps `settings` blocks in an internal structure

`programs.ssh.settings.<block>` is `{ before, after, data, header }`; the actual directives live under `.data` (same as the old `matchBlocks`). The flake's `hmBlock` helper unwraps it. If HM changes representation, that helper is what needs updating. Additionally, `.data` itself carries a `header` key (`"Host <alias>"`) next to the directives — the table-driven `hostFixtures` rows in `tests/checks.nix` assert full-block equality INCLUDING that header; comparing directives alone will not match (found 2026-09-18 by the first full-block run).

### VM testScript: `succeed` swallows output, `execute` returns it

In `nixosTest` scripts, `machine.succeed(cmd)` returns only stdout and hides failures behind an exception; `machine.execute(cmd)` returns `(status, output)` and is the only way to assert on a command's _failure_ text (e.g. the exact `Permission denied (publickey)` message). Append `2>&1` inside the command or ssh's stderr never reaches `output`.

`succeed` also passes `timeout=None` to `execute`, and the driver's read of the guest console has no timeout of its own — an unbounded `succeed` on a hung command blocks the run until the test's **global** timeout, which defaults to ONE HOUR (`Test will time out and terminate in 3600.0 seconds`). This repo sets `globalTimeout = 900` and bounds the first key-auth ssh to 120 s: on 2026-12-01 a guest that stopped getting CPU (its clock froze at 921 s while the run burned a full hour, both times with that same ssh outstanding) cost an hour of silence before CI reported anything. When adding a subtest that can block, pass `timeout=dt.timedelta(...)` to `execute` (it wraps the guest command in `timeout N`; a frozen guest is still caught only by `globalTimeout`) and assert with the returned status and output.

### `cache.home.lan` 502s are machine-local, not a repo problem

Local builds may show `unable to download 'https://cache.home.lan/monitor365/...': HTTP error 502` retries. Root cause: the maintainer's LAN nix substituter is down — that substituter comes from machine-local nix.conf, nothing in this repo. Nix retries 5×, disables the cache for 60s, and proceeds from cache.nixos.org; builds stay green. CI has the same best-effort policy by design: the `magic-nix-cache-action` step runs with `continue-on-error: true`, so a cache outage slows the run but never turns it red (decided 2026-08-29, M5 of plan 2).

### PerSourcePenalties deferred window vs sequential VM subtests

`PerSourcePenalties = true` (a module default) makes sshd record a **deferred 5-second penalty** per client IP after an auth failure — visible in the VM transcript as `srclimit_penalise: ... deferred penalty of 5.000 seconds`. Observed behavior (2026-08-29, prompt-path work): the subtest immediately after the wrong-key rejection still connected and succeeded — a _deferred_ penalty does not drop the next connection within the window, so the wrong-key test cannot flake against its neighbors. The kbd-server subtests are immune anyway: it is a second sshd with its own penalty state. When ADDING subtests that expect repeated auth failures against the same node, put them before network-success probes or space them past 5s; if a mysterious `Connection refused`/drop shows up after a failure-heavy subtest, suspect the penalty window first, not the config. Related flake source, seen once on 2026-08-29: `pam_unix`'s fail-delay (~2-4s per failed prompt auth) can stretch a keyboard-interactive refusal until sshd closes the connection before the client prints `Permission denied` — refusal assertions therefore accept `Permission denied` **or** `Connection closed` (the property is _not accepted_, not the exact string). Also note the nixos test driver reserves the name `log` (an AbstractLogger) — a testScript variable named `log` fails the driver's Python type-check with a confusing error; use `jlog` or similar. Second flake class, seen 2026-09-18 after the HM-in-NixOS client made the script faster: `start_all()` does NOT guarantee every node finished booting — a node first contacted late in the script (kbd-server) can still be mid-boot when its subtest runs, surfacing as `Connection refused`. Every node needs its own `wait_for_unit`/`wait_for_open_port` before first contact; the kbd subtest now waits explicitly.

### BuildFlow `nix-checker` port-collision findings are false positives (skip is deliberate)

`buildflow`'s in-process nix-checker emits 24 error-severity `port-collision` findings against `examples/client.nix`, `modules/home-manager/ssh.nix`, and `tests/checks.nix` ("Port 2222 is assigned in 4 places..."). All are false positives: client configs and HM host blocks never bind a port, and repeated ports inside `tests/checks.nix` belong to independent `nixosTest` VMs with isolated network namespaces — no two of the flagged assignments can ever collide on one host. Do NOT renumber test ports or example ports to please the analyzer. `.buildflow.yml` exists solely to `skip_steps: [nix-checker]` (whole-tool skip is BuildFlow's only suppression mechanism; there is no per-rule ignore key). Real nix quality stays enforced by the nix-build/statix/treefmt steps and CI. Before un-skipping, check BuildFlow upstream for per-rule suppression or a scope-aware rule (surfaced 2026-09-18, first run where nix-checker executed — earlier runs died at nix-build before this step).

---

### BuildFlow `dprint-format` fights treefmt over Markdown and YAML (skip is deliberate)

BuildFlow's `dprint-format` step (markdown + pretty-yaml plugins) is not the same formatter as this repo's `nix fmt` (treefmt: nixfmt + prettier, which is also the CI `format` gate and the pre-push hook). dprint rewrites Markdown table padding (`| # |` → `| #   |`) and YAML quote style (`'*'` → `"*"`); treefmt/prettier rewrites them back. Each `buildflow --fix` followed by a push flipped the same ~22 files (2026-12-01: a BuildFlow run was auto-committed, the pre-push treefmt gate then failed on that diff and blocked the push, and `git sync` left a `Git Town WIP` stash). `.buildflow.yml` therefore skips `dprint-format` whole, same mechanism and reason as `nix-checker`: **treefmt is the only formatter here**. Do not run `dprint` by hand in this repo, and do not un-skip unless dprint's output is made byte-identical to prettier's.

---

## Conventions

- **Option namespaces**: client options live under `ssh-config.*` (hyphen, not dots — a known deviation from Nix convention; deferred to a hypothetical v2.0). Server options live under `services.ssh-server.*`.
- **Types**: ports use `types.port` (0–65535), not `types.int`. `extraSettings` is constrained to `attrsOf (oneOf [str int bool])` — not `anything`.
- **Composability**: the `Banner` path uses `lib.mkDefault` so downstream modules can override it.
- **User inheritance**: `ssh-config.hosts.*.user` defaults to `null` and inherits from `ssh-config.user` (which defaults to `config.home.username`).
- **State versions in tests**: use `lib.mkDefault "25.05"` to keep `nix flake check` warning-free.
- **Test keys are throwaway**: `tests/test-key{,.pub}` (see `tests/README.md`) exist only for CI evals and the VM test. Never embed personal keys in test code.
- **Kill-switch discipline**: every content assertion was once deliberately broken to prove it fails. Keep that true for new assertions — a test that cannot fail is decoration.
- **Gates run unmasked, claims follow exit codes**: never pipe a gate (`nix flake check | tail` reports the pipe's exit code, not nix's — this shipped a broken commit once). Run the bare command; write "green" only when the exit code is in hand. Learned twice (2026-08-22, 2026-08-29).
- **When a gate behaves impossibly, suspect the test first** (vacuous fixture, missing `enable`, async evidence) before blaming tooling caches — purge caches only after a minimal repro proves staleness (2026-08-29: a ~40-minute wrong diagnosis started with an eval-cache purge).
- **After behavior/default changes, grep the docs**: sweep README/FEATURES/AGENTS/examples for the old claim before declaring done (a stale documented default is a lie shipped on time).
- **Test evals must set `services.ssh-server.enable = true`** (or another activating flag): without it `mkIf` disables the module and upstream NixOS defaults silently answer the assertions, making them vacuous — they pass even when the module is broken. Found 2026-08-29 when a kill-switch refused to trip.
- **`toString` on Nix bools gives `"1"`/`""`**, not `"true"`/`"false"` — when tracing values inside derivation strings, use `builtins.toJSON`.
- **Task automation lives in flake.nix** — no Makefile, no justfile (organizational convention).

---

## Security posture

Conservative + post-quantum strategy. All rationale lives in `README.md` (not duplicated in code).

- **Key exchange**: `mlkem768x25519-sha256` (NIST FIPS 203 ML-KEM hybrid) primary; NTRU Prime hybrid fallback; Curve25519 last resort.
- **Ciphers**: AEAD-only (ChaCha20-Poly1305, AES-GCM). No CBC.
- **MACs**: Encrypt-then-MAC only. No encrypt-and-MAC, no HMAC-MD5/SHA1.
- **Host keys**: Ed25519 preferred; RSA-SHA2 accepted for compat. No DSA, no RSA-SHA1.
- **Server defaults**: passwords and keyboard-interactive off (`kbdInteractiveAuthentication` defaults to `passwordAuthentication`; `PasswordAuthentication no` alone leaves the NixOS-default `KbdInteractiveAuthentication yes` + `UsePAM` PAM prompt channel open — OTP modules or, where the sshd PAM service permits them, Unix passwords), root login off (`allowRootLogin = true` emits `prohibit-password` while passwords are off, `yes` only with passwords on — guarded by `nixos-root-login-modes`), X11/TCP/tunnel forwarding off, MaxAuthTries=3, MaxSessions=2, verbose logging, legal banner, fastfetch greeting on interactive SSH logins (`fastfetchOnLogin`, default on; no-op until the binary is installed — guarded by `nixos-fastfetch-login` + VM subtests).
- **Post-quantum signatures (ML-DSA)**: not yet available in OpenSSH — no implementation timeline. Watch upstream.

Public keys are tracked in `ssh-keys/*.pub`; private keys are gitignored. The `sshKeys` flake output reads them via `builtins.readFile`.

---

## Known consumers (eval-verified 2026-09-17; pins re-checked 2026-12-01)

| Consumer                      | Pin                                | Usage                                                                                                                                                                                                                                     |
| ----------------------------- | ---------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `nix-international-telephony` | `master` @ `8c083ed` (post-v0.1.5) | Server module on `pbx` (VM) + `pbx-prod`; `attrValues sshKeys` for authorizedKeys; `tests/ssh.nix` + `tests/prod-boot.nix` VM-prove it; CI-coupled to this repo via the `consumer-compat` canary (evals its configs per push/PR + weekly) |
| `pbx-artmann`                 | follows telephony                  | Server module on real `pbx.artmann.tech`; inlines the evo-x2 key (byte-identical to `sshKeys.lars-evo-x2`)                                                                                                                                |
| `SystemNix`                   | `master` @ `8c083ed` (floating)    | Server module on `evo-x2` only; HM client module on darwin + NixOS homes (`platforms/common/programs/ssh-config.nix`); `rpi3-dns` uses plain `services.openssh` + `sshKeys` only                                                          |

All four NixOS configs were eval-verified to produce the full hardened profile (AEAD ciphers, PQ kex, ETM MACs, LoginGraceTime 30, banner, 0444 authorized_keys copy). At verification time telephony pinned `v0.1.3` and SystemNix exactly `v0.1.4`; both now lock the same `master` commit `8c083ed` (2026-09-21, after the v0.1.5 tag) per their `flake.lock` on 2026-12-01. Re-check the pins whenever AGENTS is touched after a release (the table is point-in-time).

## Dependencies

- `nixpkgs` — `nixos-unstable`
- `home-manager` — follows nixpkgs; used for `homeManagerConfiguration` in test evals (deliberately kept for test fidelity)
- `flake-parts` — flake architecture (`mkFlake`)
- `treefmt-nix` — formatter + `checks.*.format` (nixfmt)

---

## Documentation map

| File           | Owns                                                                                                                                         |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `README.md`    | End-user intro, module reference, security rationale                                                                                         |
| `FEATURES.md`  | Honest feature inventory by status                                                                                                           |
| `TODO_LIST.md` | Open, bounded work items                                                                                                                     |
| `ROADMAP.md`   | Long-term themes, non-goals                                                                                                                  |
| `CHANGELOG.md` | What changed per version                                                                                                                     |
| `docs/status/` | Point-in-time session reports — all fully annotated and moved to `docs/status/archived/` (open follow-ups live in TODO_LIST.md / ROADMAP.md) |
