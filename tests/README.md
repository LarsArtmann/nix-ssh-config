# Test fixtures

`test-key` / `test-key.pub` are a **throwaway** ed25519 keypair generated
solely for this repo's CI: the public half is the `testKey` used in eval
fixtures, the private half is injected into the QEMU client node so the VM
integration test can prove key-based login works end to end.

The key authorizes nothing real - it only ever appears in test VMs and test
evals. Regenerate at any time with:

    ssh-keygen -t ed25519 -f tests/test-key -N "" -C nix-ssh-config-ci-test

Committing a test-only private key is the standard nixpkgs pattern for SSH
VM tests (the key must exist at evaluation time on both nodes).

## Running the VM integration test

`checks.x86_64-linux.nixos-vm-sshd` boots QEMU VMs; expect several
minutes. Run it standalone and read the driver transcript:

    nix build -L .#checks.x86_64-linux.nixos-vm-sshd
    nix log $(nix eval --raw .#checks.x86_64-linux.nixos-vm-sshd.drvPath)

Pitfalls learned the hard way:

- `nix build` on a raw `.drv` path can silently no-op with exit 0 when
  the derivation is already registered; `nix-store -r <drv>` always
  realizes it. The flake-attr form above evaluates fresh and is the
  safe default.
- In test scripts, `machine.succeed(cmd)` hides stderr and surfaces
  failures only as exceptions; `machine.execute(cmd)` returns
  `(status, output)` and is the only way to assert on a command's
  failure text (append `2>&1` or ssh's stderr never reaches `output`).
- `ssh -tt` from a subtest bridges the driver console's stdin into the
  remote pty, and that stdin never EOFs - every un-redirected `-tt`
  form stalls until the driver timeout, regardless of the remote
  command. Detach stdin: `ssh -tt host cmd </dev/null`.
- `-tt` forced commands run through a login-ish shell: `/etc/profile`
  executes BEFORE the forced command (a hook there fires first, and env
  presets inside the command string cannot suppress it). Plain
  non-pty commands stay non-login and silent.
