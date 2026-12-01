# Security Policy

## Reporting a vulnerability

**Preferred (sensitive):** GitHub private vulnerability reporting — open
this repository, then **Security → Report a vulnerability**. It reaches
the maintainer privately, supports back-and-forth discussion, and can
publish a security advisory with the fix. No email or GPG setup needed.
Direct link: https://github.com/LarsArtmann/nix-ssh-config/security/advisories/new

**Response time:** an initial assessment within 7 days of a report, a fix or
mitigation for the latest release within 30 days of confirmation. If a
deadline passes without a reply, follow up in the same advisory thread.

**Only for non-sensitive, already-public problems:** open a regular
GitHub issue.

Please include: affected version/tag (or commit), the module and option
configuration involved, and what a minimal reproduction looks like. This
repo ships configuration, not a runtime daemon — reports about how the
_generated_ sshd config behaves on your host should say so explicitly.

## Threat model and security posture

The canonical threat model, crypto rationale and hardening defaults live in
[README.md](README.md) (section "Security" / "Why these algorithms"). This
file is a pointer, not a duplicate — single-home rule.

## Security practices

- **Crypto changes have one home.** Every algorithm list lives in
  `modules/shared/crypto.nix`; both modules import it, and the eval checks
  `nixos-crypto` and `hm-global-defaults` assert the rendered output.
- **Runtime proof, not only eval.** The x86_64 VM integration test
  (`checks.x86_64-linux.nixos-vm-sshd`) boots sshd with the server module and
  logs in with the client module; release procedure requires it green.
- **Fail-closed defaults.** Password, keyboard-interactive and root login
  are off unless explicitly enabled; assertions reject unsafe combinations.
- **No secrets in the repo.** Only public keys are tracked (`ssh-keys/*.pub`);
  test keys under `tests/` are throwaway fixtures documented in
  `tests/README.md`.
- **Pinned CI.** GitHub Actions are pinned to commit SHAs and refreshed by
  Dependabot; `flake.lock` pins every Nix input.

## Supported versions

Only the latest tagged release receives fixes: see
https://github.com/LarsArtmann/nix-ssh-config/releases
Older tags are kept for reproducibility; the CHANGELOG warns when a release
shipped with a known runtime defect.
