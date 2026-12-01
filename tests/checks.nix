# The entire check suite (checks.<system>.* plus the treefmt format gate's
# helpers): fixtures, evals, content assertions, docs-drift guards, and the
# QEMU VM integration test. Imported by flake.nix as a flake-parts module;
# all check names are load-bearing (docs-check-count and FEATURES.md count
# them).
{
  self,
  inputs,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      config,
      lib,
      ...
    }:
    let
      inherit (inputs) nixpkgs home-manager;
      crypto = import ../modules/shared/crypto.nix { inherit lib; };
      banner = import ../modules/shared/banner.nix;

      # Throwaway ed25519 keypair (tests/test-key{,.pub}) generated for CI
      # only - never used anywhere real. See tests/README.md.
      testKey = builtins.readFile ../tests/test-key.pub;

      # Nix string escapes have no \xNN form; JSON \u escapes produce the
      # raw control characters this eval deliberately injects.
      bannerWithControlChars = builtins.fromJSON ''"ok line\n\u0007bell\u0001soh"'';

      # Directives the server module emits, snapshotted from a real
      # `sshd -T` run inside the VM test (tests/sshd-t-golden.txt). Runtime
      # drift in any of these fails the VM run; changing the module means
      # regenerating the golden on purpose (delete its contents, run the VM
      # test, copy the GOLDEN block from the transcript).
      sshdGoldenKeys = [
        "allowtcpforwarding"
        "allowusers"
        "authorizedkeysfile"
        "banner"
        "ciphers"
        "clientalivecountmax"
        "clientaliveinterval"
        "hostkeyalgorithms"
        "kbdinteractiveauthentication"
        "kexalgorithms"
        "logingracetime"
        "loglevel"
        "macs"
        "maxauthtries"
        "maxsessions"
        "maxstartups"
        "passwordauthentication"
        "permitemptypasswords"
        "permitrootlogin"
        "permittunnel"
        "persourcepenalties"
        "port"
        "pubkeyacceptedalgorithms"
        "pubkeyauthentication"
        "x11forwarding"
      ];
      sshdGolden = builtins.readFile ../tests/sshd-t-golden.txt;

      mkNixosEval =
        extraModules:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            self.nixosModules.ssh
            {
              boot.isContainer = true;
              system.stateVersion = lib.mkDefault "25.05";
              fileSystems."/".device = "/dev/null";
              fileSystems."/".fsType = "ext4";
            }
          ]
          ++ extraModules;
        };

      nixosEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            allowUsers = [ "testuser" ];
            authorizedKeys = [ testKey ];
          };
        }
      ];

      nixosBadBannerEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            bannerText = bannerWithControlChars;
          };
        }
      ];

      # Custom port + extraSettings override in one eval: proves the
      # passthrough wiring, not just the defaults.
      nixosCustomEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            port = 2222;
            listenAddresses = [
              { addr = "0.0.0.0"; }
              {
                addr = "::1";
                port = 2223;
              }
            ];
            usePam = false;
            authenticationMethods = "publickey,keyboard-interactive";
            extraSettings.LoginGraceTime = 42;
            extraSettings.KbdInteractiveAuthentication = true;
          };
        }
      ];

      # Issue #1: keyboard-interactive must follow passwordAuthentication
      # by default (NixOS would otherwise leave it on, and PAM-serviced
      # prompts break keys-only) while staying independently overridable
      # for PAM-backed two-factor auth. Note: both evals MUST set
      # enable = true: without it mkIf disables the module and the
      # nixpkgs default (yes) silently answers the assertions, making
      # them vacuous (found via kill-switch testing).
      nixosKbdCoupledEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            passwordAuthentication = true;
          };
        }
      ];

      # Guards the dedicated option's existence: if kbd were merely
      # mirrored from passwordAuthentication (no option), this eval
      # fails to evaluate with an unknown-option error.
      nixosKbdIndependentEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            passwordAuthentication = false;
            kbdInteractiveAuthentication = true;
          };
        }
      ];

      # Root-login emission matrix: allowRootLogin with keys-only must
      # emit "prohibit-password" (a downstream password flip can never
      # open root password logins), with passwords "yes". Both set
      # enable = true — without it the assertions would be vacuous.
      nixosRootLoginKeysEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            allowRootLogin = true;
            authorizedKeys = [ testKey ];
          };
        }
      ];

      nixosRootLoginPasswordsEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            allowRootLogin = true;
            passwordAuthentication = true;
          };
        }
      ];

      # mkEnableOption defaults to false, so a bare eval is the disabled
      # state: the module must contribute nothing to openssh or /etc.
      nixosDisabledEval = mkNixosEval [ ];

      # fastfetchOnLogin opt-out: the login hook must disappear entirely,
      # leaving environment.loginShellInit untouched for other modules.
      nixosFastfetchOffEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            fastfetchOnLogin = false;
          };
        }
      ];

      # Composition: a consumer's own environment.loginShellInit must
      # coexist with the module's hook (types.lines concatenates same-
      # priority definitions), not silently override or be overridden by
      # it.
      nixosLoginHookMergeEval = mkNixosEval [
        {
          services.ssh-server.enable = true;
          environment.loginShellInit = "echo consumer-init";
        }
      ];

      # fish consumes environment.loginShellInit through its own transport
      # layer, in two modes: by default the raw POSIX text lands in
      # /etc/fish/foreign-env/loginShellInit (executed via the foreign-env
      # shim), while programs.fish.useBabelfish has nixpkgs translate it at
      # build time into /etc/fish/loginShellInit.fish. Both generated files
      # must carry the hook, or fish users silently lose the greeting.
      fishForeignEnvEval = mkNixosEval [
        {
          services.ssh-server.enable = true;
          programs.fish.enable = true;
        }
      ];
      fishBabelfishEval = mkNixosEval [
        {
          services.ssh-server.enable = true;
          programs.fish.enable = true;
          programs.fish.useBabelfish = true;
        }
      ];

      # Port property evals: types.port is 0–65535, so out-of-range values
      # must make the config throw at eval time — both on the top-level
      # port option and on the listenAddresses sub-module's port field.
      nixosPortOverflowEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            port = 65536;
          };
        }
      ];
      nixosPortNegativeEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            port = -1;
          };
        }
      ];
      nixosListenPortOverflowEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            listenAddresses = [
              {
                addr = "127.0.0.1";
                port = 65536;
              }
            ];
          };
        }
      ];
      nixosListenPortNegativeEval = mkNixosEval [
        {
          services.ssh-server = {
            enable = true;
            listenAddresses = [
              {
                addr = "127.0.0.1";
                port = -1;
              }
            ];
          };
        }
      ];

      # Same property on the client side: a host block's port is also
      # types.port, so out-of-range values must throw during the HM eval.
      hmPortOverflowEval = mkHmEval [
        {
          ssh-config = {
            enable = true;
            hosts.bad.hostname = "bad.example.com";
            hosts.bad.port = 65536;
          };
        }
      ];
      hmPortNegativeEval = mkHmEval [
        {
          ssh-config = {
            enable = true;
            hosts.bad.hostname = "bad.example.com";
            hosts.bad.port = -1;
          };
        }
      ];

      mkHmEval =
        extraModules:
        home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            self.homeManagerModules.ssh
            {
              home = {
                stateVersion = lib.mkDefault "25.05";
                username = lib.mkDefault "test";
                homeDirectory = lib.mkDefault "/home/test";
              };
            }
          ]
          ++ extraModules;
        };

      # Table-driven host fixtures (decided 2026-08-29, adopted
      # 2026-09-18): every host-level option gets an isolation row whose
      # host sets ONLY that option (plus the hostname every host needs),
      # and every row is asserted by FULL-block equality. One
      # kitchen-sink host can hide a broken merge behind a sibling
      # option, and single-field lookups cannot catch a directive that
      # leaks into the wrong host block — whole-block comparison catches
      # both. `family` routes a row's assertion to its check: "blocks"
      # (user-resolution invariants), "options" (scalar directives),
      # "advanced" (jump/x11/forwards).
      mkHostFixture =
        family: name: config: directives:
        let
          user = config.user or null;
        in
        {
          inherit family name config;
          expected = {
            HostName = config.hostname;
            User = if user != null then user else "test";
            # HM's settings renderer stores the block's header line
            # ("Host <alias>") inside .data alongside the directives.
            header = "Host ${name}";
          }
          // directives;
        };

      hostFixtures = [
        (mkHostFixture "blocks" "explicit-user" {
          hostname = "user.example.com";
          user = "admin";
        } { })
        # No user set: must inherit ssh-config.user ("test" via
        # home.username).
        (mkHostFixture "blocks" "inherit-user" { hostname = "inherit.example.com"; } { })
        (mkHostFixture "options" "port" {
          hostname = "port.example.com";
          port = 2222;
        } { Port = 2222; })
        (mkHostFixture "options" "identity-file" {
          hostname = "identity.example.com";
          identityFile = "~/.ssh/full_key";
        } { IdentityFile = "~/.ssh/full_key"; })
        (mkHostFixture "options" "certificate-file" {
          hostname = "certificate.example.com";
          certificateFile = "~/certs/host-cert.pub";
        } { CertificateFile = "~/certs/host-cert.pub"; })
        (mkHostFixture "options" "control-master" {
          hostname = "controlmaster.example.com";
          controlMaster = "autoask";
        } { ControlMaster = "autoask"; })
        (mkHostFixture "options" "update-host-keys" {
          hostname = "updatehostkeys.example.com";
          updateHostKeys = "ask";
        } { UpdateHostKeys = "ask"; })
        (mkHostFixture "options" "server-alive-interval" {
          hostname = "alive-interval.example.com";
          serverAliveInterval = 45;
        } { ServerAliveInterval = 45; })
        (mkHostFixture "options" "server-alive-count-max" {
          hostname = "alive-count.example.com";
          serverAliveCountMax = 7;
        } { ServerAliveCountMax = 7; })
        # extraOptions merge with their upstream directive names.
        (mkHostFixture "options" "extra-options"
          {
            hostname = "extra.example.com";
            extraOptions = {
              Compression = "yes";
              StrictHostKeyChecking = "accept-new";
            };
          }
          {
            Compression = "yes";
            StrictHostKeyChecking = "accept-new";
          }
        )
        (mkHostFixture "advanced" "proxy-jump" {
          hostname = "jump.example.com";
          proxyJump = "bastion.example.com";
        } { ProxyJump = "bastion.example.com"; })
        (mkHostFixture "advanced" "forward-x11" {
          hostname = "x11.example.com";
          forwardX11 = true;
        } { ForwardX11 = "yes"; })
        # Forwarding values keep their structured shape (HM renders
        # them); expected values carry the sub-module defaults applied.
        (mkHostFixture "advanced" "local-forwards"
          {
            hostname = "local.example.com";
            localForwards = [
              {
                bind.port = 8080;
                host.address = "10.0.0.13";
                host.port = 80;
              }
            ];
          }
          {
            LocalForward = [
              {
                bind = {
                  address = "localhost";
                  port = 8080;
                };
                host = {
                  address = "10.0.0.13";
                  port = 80;
                };
              }
            ];
          }
        )
        (mkHostFixture "advanced" "remote-forwards"
          {
            hostname = "remote.example.com";
            remoteForwards = [
              {
                bind.port = 9090;
                host.address = "db.internal";
                host.port = 5432;
              }
            ];
          }
          {
            RemoteForward = [
              {
                bind = {
                  address = "localhost";
                  port = 9090;
                };
                host = {
                  address = "db.internal";
                  port = 5432;
                };
              }
            ];
          }
        )
        (mkHostFixture "advanced" "dynamic-forwards"
          {
            hostname = "dynamic.example.com";
            dynamicForwards = [ { port = 1080; } ];
          }
          {
            DynamicForward = [
              {
                address = "localhost";
                port = 1080;
              }
            ];
          }
        )
      ];

      fixtureHosts = lib.listToAttrs (map (f: lib.nameValuePair f.name f.config) hostFixtures);

      # Full-block equality entries generated from the table above.
      hostFixtureChecks =
        family:
        map (f: {
          name = "host '${f.name}' renders exactly its own options (no leaked directives)";
          actual = hmBlock f.name;
          inherit (f) expected;
        }) (lib.filter (f: f.family == family) hostFixtures);

      hmEval = mkHmEval [
        {
          ssh-config = {
            enable = true;
            # `test` is the combination host the runtime checks resolve
            # (`ssh -G test`, rendered-config greps); per-option coverage
            # lives in the isolation table above.
            hosts = {
              test = {
                hostname = "example.com";
                user = "admin";
                certificateFile = "~/certs/example-cert.pub";
                controlMaster = "auto";
                updateHostKeys = "yes";
              };
            }
            // fixtureHosts;
          };
          home = {
            username = "test";
            homeDirectory = "/home/test";
            stateVersion = "25.05";
          };
        }
      ];

      sshdSettings = nixosEval.config.services.openssh.settings;

      # programs.ssh.settings wraps every block in Home Manager's internal
      # { before, after, data, header } structure (same as matchBlocks);
      # the actual SSH directives live under .data. HM-internal: if HM
      # changes its representation, this helper is what needs updating.
      hmBlock = block: hmEval.config.programs.ssh.settings.${block}.data;

      # Attribute-equality assertions: compares Nix values directly instead
      # of grepping serialized JSON, so checks never break on formatting
      # drift. The comparison itself happens at eval time; any mismatch in
      # the list produces a derivation whose build fails listing every
      # mismatched field with its expected/actual diff.
      assertEq =
        label: checks:
        pkgs.runCommand "assert-${label}" { } (
          let
            failures = lib.filter (c: c.actual != c.expected) checks;
          in
          if failures == [ ] then
            "echo ok > $out"
          else
            ''
              echo "FAIL: ${label}"
              ${lib.concatStringsSep "\n" (
                map (
                  c: ''echo "  ${c.name}: expected ${builtins.toJSON c.expected}, got ${builtins.toJSON c.actual}"''
                ) failures
              )}
              exit 1
            ''
        );

      # Eval-failure property: forcing `force` must throw. builtins.tryEval
      # catches the option type's throw, so `success` must be false — a
      # true means the module silently accepted invalid input. The force
      # path must be the option's actual consumer (e.g. services.openssh
      # .ports) so the property covers the wiring, not just the type.
      mustThrow = name: force: {
        inherit name;
        actual = (builtins.tryEval (builtins.deepSeq force "")).success;
        expected = false;
      };

      # Docs-drift guard: README's option tables must match the modules'
      # real option inventories exactly (both directions — a documented
      # option that does not exist, and an option nobody documented, are
      # both drift). Rows are matched at line starts like "| `name` |"
      # so prose and code blocks never false-positive.
      readme = builtins.readFile (self + "/README.md");

      readmeTableOptions =
        pattern: lines:
        lib.concatMap (
          line:
          let
            m = builtins.match pattern line;
          in
          lib.optional (m != null) (lib.head m)
        ) lines;

      readmeServerOptions = lib.sort lib.lessThan (
        readmeTableOptions ''[| ]*`services\.ssh-server\.([A-Za-z0-9]+)`.*'' (lib.splitString "\n" readme)
      );

      readmeClientOptions = lib.sort lib.lessThan (
        readmeTableOptions ''[| ]*`ssh-config\.([A-Za-z0-9]+)`.*'' (lib.splitString "\n" readme)
      );

      # Host rows use bare names; restrict parsing to the host-submodule
      # table by slicing between its heading and the paragraph after it.
      readmeHostOptions = lib.sort lib.lessThan (
        readmeTableOptions "[| ]*`([A-Za-z0-9]+)`.*" (
          lib.splitString "\n" (
            lib.head (
              lib.splitString "A **forward** is" (lib.last (lib.splitString "#### Host Submodule Options" readme))
            )
          )
        )
      );

      nixosOptionNames = lib.sort lib.lessThan (lib.attrNames nixosEval.options.services.ssh-server);

      hmOptionNames = lib.sort lib.lessThan (lib.attrNames hmEval.options.ssh-config);

      # Options referenced by dotted path (`services.ssh-server.X`,
      # `ssh-config.X`) anywhere in living docs and the examples must
      # resolve to a real option: a stale name inside prose or a Nix
      # comment survives evaluation, so it needs this text-level guard.
      # CHANGELOG and docs/status/ are historical by policy and excluded.
      docOptionFiles = map (f: self + f) [
        "/README.md"
        "/CONTRIBUTING.md"
        "/AGENTS.md"
        "/tests/README.md"
        "/examples/server.nix"
        "/examples/client.nix"
      ];
      dottedOptionRefs =
        pattern:
        lib.sort lib.lessThan (
          lib.unique (
            lib.flatten (
              map (
                file:
                lib.concatMap (
                  line:
                  let
                    m = builtins.match pattern line;
                  in
                  lib.optional (m != null) (lib.head m)
                ) (lib.splitString "\n" (builtins.readFile file))
              ) docOptionFiles
            )
          )
        );
      docServerRefs = dottedOptionRefs ''.+services\.ssh-server\.([A-Za-z0-9]+).*'';
      # [^-] rejects the flake name `nix-ssh-config.*` (not an option
      # namespace); `[^-/]` also rejects file paths like the consumer
      # module `programs/ssh-config.nix` — a leading char is always
      # present in real prose refs.
      docClientRefs = dottedOptionRefs ''.+[^-/]ssh-config\.([A-Za-z0-9]+).*'';

      hmHostOptionNames = lib.sort lib.lessThan (
        lib.filter (n: n != "_module") (
          lib.attrNames (hmEval.options.ssh-config.hosts.type.getSubOptions [ ])
        )
      );

      # FEATURES.md claims per-system content-check counts; the counts must
      # track the actual number of content checks (formatters excluded, VM
      # separate). Parsing fails eval if the line is reworded beyond the
      # pattern — exactly the drift class this guard exists for.
      featuresClaimedCounts =
        let
          matches = map (
            line: builtins.match ''.*[^0-9]([0-9]+) eval/content checks per system \(Linux: ([0-9]+).*'' line
          ) (lib.splitString "\n" (builtins.readFile (self + "/FEATURES.md")));
          found = lib.filter (m: m != null) matches;
        in
        {
          darwin = lib.toInt (lib.head (lib.head found));
          linux = lib.toInt (lib.last (lib.head found));
        };

      # Reality side of the count guard: everything in checks except the
      # formatter gate and, on x86_64-linux, the VM test — named constants
      # in one place instead of the old magic `-2 -1` subtraction. The
      # old dual `treefmt`+`format` attrs were root-caused to treefmt-nix
      # publishing its check under a hardcoded `treefmt` name; flake.nix
      # sets treefmt.flakeCheck = false so `format` (below) is the single
      # formatter attr. attrNames only forces the attrset's keys, so this
      # does not recurse into the count check that uses it.
      formatterCheckName = "format";
      vmCheckName = "nixos-vm-sshd";
      contentCheckCount =
        let
          excluded = [ formatterCheckName ] ++ lib.optional (system == "x86_64-linux") vmCheckName;
        in
        lib.length (lib.filter (name: !lib.elem name excluded) (lib.attrNames config.checks));
    in
    {

      checks = {
        # Client runtime proof: ssh -G resolves the rendered ~/.ssh/config
        # the way a real client would, proving the HM module's output is a
        # valid ssh_config that produces the intended effective settings —
        # not merely a correct-looking attrset.
        hm-ssh-g-preview =
          pkgs.runCommand "hm-ssh-g-preview"
            {
              buildInputs = [ pkgs.openssh ];
            }
            ''
              cfg=${hmEval.config.home.file.".ssh/config".source}
              effective=$(ssh -F "$cfg" -G test 2>/dev/null)
              echo "$effective" | grep -qx "hostname example.com"
              echo "$effective" | grep -qx "user admin"
              echo "$effective" | grep -qx "certificatefile ~/certs/example-cert.pub"
              echo "$effective" | grep -qx "port 22"
              echo "$effective" | grep -qx "ciphers ${crypto.aeadCiphersString}"
              echo "$effective" | grep -qx "kexalgorithms ${crypto.pqKexString}"
              echo "$effective" | grep -qx "macs ${crypto.etmMacsString}"
              echo ok > $out
            '';

        # Rendered config text assertions: pin the actual file contents HM
        # generates (section headers, directive casing, crypto strings) —
        # things the attrset-level checks cannot see.
        hm-rendered-config = pkgs.runCommand "hm-rendered-config" { } ''
          cfg=$(cat ${hmEval.config.home.file.".ssh/config".source})
          echo "$cfg" | grep -q '^Host \*$'
          echo "$cfg" | grep -q '^Host github\.com$'
          echo "$cfg" | grep -q '^Host test$'
          echo "$cfg" | grep -q 'KexAlgorithms ${crypto.pqKexString}'
          echo "$cfg" | grep -q 'Ciphers ${crypto.aeadCiphersString}'
          echo "$cfg" | grep -q 'MACs ${crypto.etmMacsString}'
          echo "$cfg" | grep -q 'HostKeyAlgorithms ${crypto.modernHostKeysString}'
          echo "$cfg" | grep -q 'IdentityFile '
          echo "$cfg" | grep -q 'CertificateFile ~/certs/example-cert.pub'
          echo ok > $out
        '';

        hm-global-defaults = assertEq "hm-global-defaults" [
          {
            name = "User";
            actual = (hmBlock "*").User;
            expected = "test";
          }
          {
            name = "ForwardAgent";
            actual = (hmBlock "*").ForwardAgent;
            expected = "no";
          }
          {
            name = "AddKeysToAgent";
            actual = (hmBlock "*").AddKeysToAgent;
            expected = "no";
          }
          {
            name = "Compression";
            actual = (hmBlock "*").Compression;
            expected = "no";
          }
          {
            name = "ServerAliveInterval";
            actual = (hmBlock "*").ServerAliveInterval;
            expected = 60;
          }
          {
            name = "ServerAliveCountMax";
            actual = (hmBlock "*").ServerAliveCountMax;
            expected = 3;
          }
          {
            name = "ControlMaster";
            actual = (hmBlock "*").ControlMaster;
            expected = "no";
          }
          {
            name = "ControlPersist";
            actual = (hmBlock "*").ControlPersist;
            expected = "no";
          }
          {
            name = "HashKnownHosts";
            actual = (hmBlock "*").HashKnownHosts;
            expected = "no";
          }
          {
            name = "IdentityFile";
            actual = (hmBlock "*").IdentityFile;
            expected = "~/.ssh/id_ed25519";
          }
          {
            name = "KexAlgorithms";
            actual = (hmBlock "*").KexAlgorithms;
            expected = crypto.pqKexString;
          }
          {
            name = "Ciphers";
            actual = (hmBlock "*").Ciphers;
            expected = crypto.aeadCiphersString;
          }
          {
            name = "MACs";
            actual = (hmBlock "*").MACs;
            expected = crypto.etmMacsString;
          }
          {
            name = "HostKeyAlgorithms";
            actual = (hmBlock "*").HostKeyAlgorithms;
            expected = crypto.modernHostKeysString;
          }
          {
            name = "PubkeyAcceptedAlgorithms";
            actual = (hmBlock "*").PubkeyAcceptedAlgorithms;
            expected = crypto.modernHostKeysString;
          }
        ];

        hm-github-preset = assertEq "hm-github-preset" [
          {
            name = "User";
            actual = (hmBlock "github.com").User;
            expected = "git";
          }
          {
            name = "Compression";
            actual = (hmBlock "github.com").Compression;
            expected = "yes";
          }
          {
            name = "ControlMaster";
            actual = (hmBlock "github.com").ControlMaster;
            expected = "auto";
          }
          {
            name = "ControlPersist";
            actual = (hmBlock "github.com").ControlPersist;
            expected = "600";
          }
          {
            name = "TCPKeepAlive";
            actual = (hmBlock "github.com").TCPKeepAlive;
            expected = "yes";
          }
        ];

        # Host-block families are generated from the hostFixtures table
        # (full-block equality per isolation row); the `test` combination
        # host stays hand-asserted here as the one composition proof on
        # top of the per-option isolation rows.
        hm-host-blocks = assertEq "hm-host-blocks" (
          [
            {
              name = "combination host renders exactly its options";
              actual = hmBlock "test";
              expected = {
                HostName = "example.com";
                User = "admin";
                CertificateFile = "~/certs/example-cert.pub";
                ControlMaster = "auto";
                UpdateHostKeys = "yes";
                header = "Host test";
              };
            }
          ]
          ++ hostFixtureChecks "blocks"
        );

        hm-host-options = assertEq "hm-host-options" (hostFixtureChecks "options");

        hm-host-advanced = assertEq "hm-host-advanced" (hostFixtureChecks "advanced");

        nixos-password-auth-disabled = assertEq "password-auth-disabled" [
          {
            name = "PasswordAuthentication";
            actual = sshdSettings.PasswordAuthentication;
            expected = false;
          }
          {
            name = "KbdInteractiveAuthentication (must default off with passwords, or PAM prompts break keys-only)";
            actual = sshdSettings.KbdInteractiveAuthentication;
            expected = false;
          }
        ];

        nixos-kbd-interactive = assertEq "kbd-interactive" [
          {
            name = "follows passwordAuthentication by default (passwords on => kbd on)";
            actual = nixosKbdCoupledEval.config.services.openssh.settings.KbdInteractiveAuthentication;
            expected = true;
          }
          {
            name = "can be enabled independently for PAM-backed 2FA (passwords off)";
            actual = nixosKbdIndependentEval.config.services.openssh.settings.KbdInteractiveAuthentication;
            expected = true;
          }
          {
            # Upstream nixpkgs ties security.pam.services.sshd.unixAuth to
            # PasswordAuthentication; with passwords off that degrades the
            # sshd PAM auth stack to pam_deny and every kbd-interactive
            # prompt is refused before PAM questions the user (found by
            # the VM prompt-path positive control). An explicit kbd
            # opt-in must keep the unix auth module in the stack.
            name = "explicit kbd opt-in keeps PAM unixAuth on (passwords off)";
            actual = nixosKbdIndependentEval.config.security.pam.services.sshd.unixAuth;
            expected = true;
          }
        ];

        nixos-root-login-disabled = assertEq "root-login-disabled" [
          {
            name = "PermitRootLogin";
            actual = sshdSettings.PermitRootLogin;
            expected = "no";
          }
        ];

        nixos-root-login-modes = assertEq "root-login-modes" [
          {
            name = "allowRootLogin + keys-only emits prohibit-password (self-defending if passwords ever flip on)";
            actual = nixosRootLoginKeysEval.config.services.openssh.settings.PermitRootLogin;
            expected = "prohibit-password";
          }
          {
            name = "allowRootLogin + passwords emits yes";
            actual = nixosRootLoginPasswordsEval.config.services.openssh.settings.PermitRootLogin;
            expected = "yes";
          }
        ];

        nixos-banner = assertEq "nixos-banner" [
          {
            name = "Banner path";
            actual = sshdSettings.Banner;
            expected = "/etc/ssh/banner";
          }
          {
            name = "/etc/ssh/banner text (must equal modules/shared/banner.nix)";
            actual = nixosEval.config.environment.etc."ssh/banner".text;
            expected = banner.defaultBannerText;
          }
        ];

        # Guards the documented NixOS settings quirk: Ciphers/Macs/
        # KexAlgorithms must be Nix lists (NixOS joins them), while the
        # freeform HostKeyAlgorithms/PubkeyAcceptedAlgorithms must be
        # pre-joined strings. If crypto.nix drifts or the forms get
        # swapped, this fails.
        nixos-crypto = assertEq "nixos-crypto" [
          {
            name = "Ciphers (list form)";
            actual = sshdSettings.Ciphers;
            expected = crypto.aeadCiphers;
          }
          {
            name = "Macs (list form)";
            actual = sshdSettings.Macs;
            expected = crypto.etmMacs;
          }
          {
            name = "KexAlgorithms (list form)";
            actual = sshdSettings.KexAlgorithms;
            expected = crypto.pqKex;
          }
          {
            name = "HostKeyAlgorithms (string form)";
            actual = sshdSettings.HostKeyAlgorithms;
            expected = crypto.modernHostKeysString;
          }
          {
            name = "PubkeyAcceptedAlgorithms (string form)";
            actual = sshdSettings.PubkeyAcceptedAlgorithms;
            expected = crypto.modernHostKeysString;
          }
          {
            name = "AuthorizedKeysFile (space-separated)";
            actual = sshdSettings.AuthorizedKeysFile;
            expected = "%h/.ssh/authorized_keys /etc/ssh/authorized_keys.d/%u /etc/ssh/authorized_keys";
          }
        ];

        nixos-authorized-keys = assertEq "nixos-authorized-keys" [
          {
            name = "/etc/ssh/authorized_keys text";
            actual = nixosEval.config.environment.etc."ssh/authorized_keys".text;
            expected = testKey;
          }
          {
            name = "etc mode forces a copy (a symlink would be rejected by sshd StrictModes)";
            actual = nixosEval.config.environment.etc."ssh/authorized_keys".mode;
            expected = "0444";
          }
        ];

        nixos-custom-settings = assertEq "nixos-custom-settings" [
          {
            name = "custom port reaches services.openssh.ports";
            actual = nixosCustomEval.config.services.openssh.ports;
            expected = [ 2222 ];
          }
          {
            name = "extraSettings overrides a default (LoginGraceTime)";
            actual = nixosCustomEval.config.services.openssh.settings.LoginGraceTime;
            expected = 42;
          }
          {
            name = "listenAddresses pass through (port defaults to `port`)";
            actual = nixosCustomEval.config.services.openssh.listenAddresses;
            expected = [
              {
                addr = "0.0.0.0";
                port = 2222;
              }
              {
                addr = "::1";
                port = 2223;
              }
            ];
          }
          {
            name = "LoginGraceTime has an explicit hardened default";
            actual = nixosEval.config.services.openssh.settings.LoginGraceTime;
            expected = 30;
          }
          {
            name = "usePam = false reaches settings.UsePAM";
            actual = nixosCustomEval.config.services.openssh.settings.UsePAM;
            expected = false;
          }
          {
            name = "usePam null leaves NixOS default (true) untouched";
            actual = nixosEval.config.services.openssh.settings.UsePAM;
            expected = true;
          }
          {
            name = "authenticationMethods reaches settings";
            actual = nixosCustomEval.config.services.openssh.settings.AuthenticationMethods;
            expected = "publickey,keyboard-interactive";
          }
          {
            name = "MaxStartups explicitly tightened";
            actual = nixosEval.config.services.openssh.settings.MaxStartups;
            expected = "10:30:60";
          }
          {
            name = "PerSourcePenalties explicitly on";
            actual = nixosEval.config.services.openssh.settings.PerSourcePenalties;
            expected = true;
          }
          {
            name = "extraSettings overrides a default (KbdInteractiveAuthentication)";
            actual = nixosCustomEval.config.services.openssh.settings.KbdInteractiveAuthentication;
            expected = true;
          }
        ];

        nixos-disabled-noop = assertEq "nixos-disabled-noop" [
          {
            name = "openssh stays disabled";
            actual = nixosDisabledEval.config.services.openssh.enable;
            expected = false;
          }
          {
            name = "no /etc/ssh/banner generated";
            actual = nixosDisabledEval.config.environment.etc ? "ssh/banner";
            expected = false;
          }
          {
            name = "no /etc/ssh/authorized_keys generated";
            actual = nixosDisabledEval.config.environment.etc ? "ssh/authorized_keys";
            expected = false;
          }
          {
            name = "no fastfetch login hook generated";
            actual = nixosDisabledEval.config.environment.loginShellInit;
            expected = "";
          }
        ];

        # The fastfetch login greeting: option default, hook wiring, the
        # guards that keep non-interactive/non-SSH shells silent, and the
        # clean opt-out. Runtime proof lives in the VM test (real sshd,
        # real login shell); these evals pin the wiring itself.
        nixos-fastfetch-login = assertEq "nixos-fastfetch-login" [
          {
            name = "fastfetchOnLogin defaults to true";
            actual = nixosEval.config.services.ssh-server.fastfetchOnLogin;
            expected = true;
          }
          {
            name = "hook is wired into environment.loginShellInit";
            actual = lib.hasInfix "fastfetch" nixosEval.config.environment.loginShellInit;
            expected = true;
          }
          {
            name = "hook guards on session marker, SSH connection, TTY, and installed binary";
            actual = map (s: lib.hasInfix s nixosEval.config.environment.loginShellInit) [
              "SSH_FASTFETCH_SHOWN"
              "SSH_CONNECTION"
              "SSH_TTY"
              "command -v fastfetch"
            ];
            expected = [
              true
              true
              true
              true
            ];
          }
          {
            name = "fastfetchOnLogin = false removes the hook entirely";
            actual = nixosFastfetchOffEval.config.environment.loginShellInit;
            expected = "";
          }
          {
            name = "hook merges with a consumer's own loginShellInit (both run)";
            actual =
              let
                merged = nixosLoginHookMergeEval.config.environment.loginShellInit;
              in
              lib.hasInfix "consumer-init" merged && lib.hasInfix "fastfetch" merged;
            expected = true;
          }
        ];

        # The fish transport for environment.loginShellInit: both module
        # modes must carry the hook. Building the babelfish file also
        # proves the hook's POSIX sh actually translates (babelfish keeps
        # `command -v fastfetch` verbatim - verified against nixpkgs'
        # babelfish); a nixpkgs change that drops either transport goes
        # red here instead of silently un-greeting fish users.
        nixos-fastfetch-fish = pkgs.runCommand "nixos-fastfetch-fish" { } ''
          grep -q 'command -v fastfetch' ${
            fishForeignEnvEval.config.environment.etc."fish/foreign-env/loginShellInit".source
          }
          grep -q 'command -v fastfetch' ${
            fishBabelfishEval.config.environment.etc."fish/loginShellInit.fish".source
          }
          echo ok > $out
        '';

        # Port property tests: out-of-range ports must be rejected at
        # eval time, on every option that carries a port (top-level port,
        # listenAddresses sub-module, client host blocks). Forcing the
        # openssh side proves the wiring, not just the type declaration.
        nixos-port-bounds = assertEq "nixos-port-bounds" [
          (mustThrow "port = 65536 is rejected" nixosPortOverflowEval.config.services.openssh.ports)
          (mustThrow "port = -1 is rejected" nixosPortNegativeEval.config.services.openssh.ports)
          (mustThrow "listenAddresses sub-port 65536 is rejected" nixosListenPortOverflowEval.config.services.openssh.listenAddresses)
          (mustThrow "listenAddresses sub-port -1 is rejected" nixosListenPortNegativeEval.config.services.openssh.listenAddresses)
        ];

        hm-port-bounds = assertEq "hm-port-bounds" [
          (mustThrow "host port = 65536 is rejected" hmPortOverflowEval.config.programs.ssh.matchBlocks)
          (mustThrow "host port = -1 is rejected" hmPortNegativeEval.config.programs.ssh.matchBlocks)
        ];

        # The examples are part of the public surface: import them as real
        # modules and force the resulting config so drift breaks CI, not a
        # user's build.
        examples-evaluate = pkgs.runCommand "examples-evaluate" { } ''
          ${builtins.deepSeq (mkNixosEval [ self.examples.server ]).config.services.openssh.settings ""}
          ${builtins.deepSeq (mkHmEval [ self.examples.client ]).config.programs.ssh.settings ""}
          echo ok > $out
        '';

        docs-option-inventory = assertEq "docs-option-inventory" [
          {
            name = "README server option table matches services.ssh-server";
            actual = readmeServerOptions;
            expected = nixosOptionNames;
          }
          {
            name = "README client option table matches ssh-config";
            actual = readmeClientOptions;
            expected = hmOptionNames;
          }
          {
            name = "README host option table matches the hosts submodule";
            actual = readmeHostOptions;
            expected = hmHostOptionNames;
          }
          {
            name = "every dotted services.ssh-server.* mention in docs/examples resolves";
            actual = lib.filter (n: !lib.elem n nixosOptionNames) docServerRefs;
            expected = [ ];
          }
          {
            name = "every dotted ssh-config.* mention in docs/examples resolves";
            actual = lib.filter (n: !lib.elem n hmOptionNames) docClientRefs;
            expected = [ ];
          }
        ];

        docs-check-count = assertEq "docs-check-count" [
          {
            name = "FEATURES.md content-check counts match the actual checks";
            actual = {
              claimed-darwin = featuresClaimedCounts.darwin;
              claimed-linux = featuresClaimedCounts.linux;
              actual-content-checks = contentCheckCount;
              this-system = system;
            };
            expected = {
              claimed-darwin = featuresClaimedCounts.darwin;
              claimed-linux = featuresClaimedCounts.linux;
              actual-content-checks =
                if pkgs.stdenv.hostPlatform.isDarwin then
                  featuresClaimedCounts.darwin
                else
                  featuresClaimedCounts.linux;
              this-system = system;
            };
          }
        ];
      }
      # Forcing config.assertions pulls in unrelated NixOS assertion
      # machinery that does not evaluate on darwin host platforms
      # (shadow et al.), so assertion checks run on Linux only.
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        nixos-module-assertions = assertEq "nixos-module-assertions" [
          {
            name = "default config satisfies all module assertions";
            actual = builtins.all (a: a.assertion) nixosEval.config.assertions;
            expected = true;
          }
          {
            name = "control-char banner is rejected";
            actual = builtins.any (
              a: !a.assertion && lib.hasInfix "bannerText" a.message
            ) nixosBadBannerEval.config.assertions;
            expected = true;
          }
        ];
      }
      # Formatting gate: treefmt check on the whole repo, published under
      # the one documented name (treefmt-nix's own `treefmt` attr is off;
      # see flake.nix and the count-guard comment above).
      // {
        format = config.treefmt.build.check self;
      }
      # QEMU integration test: boots a real VM, starts sshd, and proves
      # the hardened config holds at runtime (sshd -T) plus actual
      # key-based login and non-publickey auth denial. Restored from the
      # pre-flake-parts test (removed at e910e78), now with a working
      # key-auth subtest.
      // lib.optionalAttrs (system == "x86_64-linux") {
        nixos-vm-sshd = pkgs.testers.nixosTest {
          name = "sshd-hardened-config";

          # The driver's default global timeout is ONE HOUR: a guest that
          # stops getting CPU (observed twice on 2026-12-01, both times
          # while the first client ssh was outstanding) hangs the whole
          # run for an hour before CI reports anything. The test needs
          # ~25 s on an idle host; 15 minutes is ample headroom and turns
          # a wedged VM into a red run instead of an hour of silence.
          globalTimeout = 900;

          nodes = {
            server =
              { pkgs, ... }:
              {
                imports = [ self.nixosModules.ssh ];
                services.ssh-server = {
                  enable = true;
                  allowUsers = [ "testuser" ];
                  authorizedKeys = [ testKey ];
                };
                users.users.testuser = {
                  isNormalUser = true;
                  description = "VM test login user";
                };
                # fastfetch is deliberately installed ONLY on this node: the
                # login-greeting subtests prove the hook fires when the
                # binary exists and stays silent when the guards say no.
                environment.systemPackages = [
                  pkgs.openssh
                  pkgs.fastfetch
                ];
                # zsh gets runtime proof as the second login-shell consumer
                # of the hook (via /etc/zprofile): the greeting must not be
                # bash-specific.
                programs.zsh.enable = true;
                system.stateVersion = "25.05";
              };

            # Variant node for the prompt-path proof: kbd-interactive is
            # deliberately enabled (the PAM-backed 2FA recipe) while the
            # user's account is LOCKED ("!" hash — no password can ever
            # match). A real prompt exchange must happen here and must
            # still refuse the wrong password.
            kbd-server =
              { pkgs, ... }:
              {
                imports = [ self.nixosModules.ssh ];
                services.ssh-server = {
                  enable = true;
                  allowUsers = [ "kbduser" ];
                  authorizedKeys = [ testKey ];
                  passwordAuthentication = false;
                  kbdInteractiveAuthentication = true;
                  usePam = true;
                };
                users.users.kbduser = {
                  isNormalUser = true;
                  description = "locked kbd-interactive test user";
                  hashedPassword = "!";
                };
                environment.systemPackages = [
                  pkgs.openssh
                  pkgs.sshpass
                ];
                system.stateVersion = "25.05";
              };

            # HM-in-NixOS client node: the Home Manager module itself
            # runs inside the VM (design: docs/designs/hm-in-nixos-vm.md)
            # so its activation script, rendered config and control
            # socket plumbing get runtime proof. The root-driven plain
            # ssh commands in the subtests above stay as the no-HM
            # control path.
            client =
              { pkgs, ... }:
              {
                imports = [ inputs.home-manager.nixosModules.home-manager ];
                home-manager = {
                  useGlobalPkgs = true;
                  useUserPackages = true;
                  users.client = {
                    imports = [ self.homeManagerModules.ssh ];
                    home = {
                      username = "client";
                      homeDirectory = "/home/client";
                      stateVersion = "25.05";
                    };
                    ssh-config = {
                      enable = true;
                      # `test` mirrors the host alias the HM subtests ssh
                      # to: Host-block matching, per-host user/identity
                      # wiring and the global crypto defaults all get
                      # exercised by logging in THROUGH this config.
                      hosts.test = {
                        hostname = "server";
                        user = "testuser";
                        identityFile = "/home/client/.ssh/test_key";
                        controlMaster = "auto";
                        extraOptions = {
                          StrictHostKeyChecking = "accept-new";
                          # Routes the multiplexing socket through the
                          # dir the module's activation script creates
                          # (~/.ssh/sockets, mode 700).
                          ControlPath = "~/.ssh/sockets/%r@%h-%p";
                        };
                      };
                    };
                  };
                };
                users.users.client = {
                  isNormalUser = true;
                  description = "HM-driven VM client user";
                };
                environment.systemPackages = [
                  pkgs.openssh
                  pkgs.sshpass
                ];
                system.stateVersion = "25.05";
              };
          };

          testScript = ''
            import datetime as dt

            start_all()
            server.wait_for_unit("sshd.service")
            server.wait_for_open_port(22)
            # Boot race (AGENTS: start_all does not guarantee every node
            # finished booting): the first client->server ssh must wait
            # until the client actually has a route, or it dies with
            # "Network is unreachable" (observed 2026-09-21 under heavy
            # host load).
            client.wait_until_succeeds("ip route show default | grep -q .")

            # One place to change the ssh flags every subtest shares.
            ssh_flags = (
                " -o StrictHostKeyChecking=accept-new"
                + " -o UserKnownHostsFile=/root/known_hosts"
            )
            ssh_batch = ssh_flags + " -o BatchMode=yes"

            with subtest("password auth disabled"):
                server.succeed("sshd -T | grep -i 'passwordauthentication no'")

            with subtest("keyboard-interactive disabled"):
                server.succeed("sshd -T | grep -i 'kbdinteractiveauthentication no'")

            # End-to-end: the server must not even advertise
            # keyboard-interactive/password. If either were offered,
            # the failure message would list it in the parentheses
            # (issue #1 regression guard).
            with subtest("only publickey auth is offered"):
                status, output = client.execute(
                    "ssh"
                    + ssh_batch
                    + " -o PreferredAuthentications=keyboard-interactive,password"
                    + " testuser@server -- true 2>&1"
                )
                assert status != 0, "non-publickey auth unexpectedly succeeded"
                assert "Permission denied (publickey)" in output, (
                    f"server offered more than publickey: {output}"
                )

            # The last unproven headline claim, end-to-end: a real
            # keyboard-interactive prompt exchange is refused on the
            # hardened default config — not merely missing from the
            # advertised method list. sshpass drives an actual exchange
            # attempt; the sshd journal must show the prompt path was
            # never reached.
            with subtest("keyboard-interactive exchange is refused"):
                status, output = client.execute(
                    "sshpass -p 'definitely-wrong'"
                    + " ssh -o PubkeyAuthentication=no"
                    + " -o PreferredAuthentications=keyboard-interactive"
                    + " -o NumberOfPasswordPrompts=1"
                    + ssh_flags
                    + " testuser@server -- true 2>&1"
                )
                assert status != 0, f"keyboard-interactive unexpectedly succeeded: {output}"
                # pam_unix's fail-delay can stretch the refusal long enough
                # that sshd closes the connection before the client prints
                # "Permission denied" — either refusal string proves the
                # password was not accepted, which is the property here.
                assert "Permission denied" in output or "Connection closed" in output, (
                    f"unexpected refusal mode: {output}"
                )
                status, jlog = server.execute(
                    "journalctl -u sshd | grep -ci 'keyboard-interactive'"
                )
                assert jlog.strip() == "0", (
                    f"hardened server ran a kbd-interactive exchange: {jlog}"
                )

            with subtest("root login disabled"):
                server.succeed("sshd -T | grep -i 'permitrootlogin no'")

            with subtest("banner configured"):
                server.succeed("sshd -T | grep -i 'banner /etc/ssh/banner'")
                server.succeed("grep -q 'AUTHORIZED ACCESS ONLY' /etc/ssh/banner")


            with subtest("modern ciphers only"):
                output = server.succeed("sshd -T")
                assert "chacha20-poly1305" in output, f"missing chacha20 cipher in: {output}"

            with subtest("post-quantum kex configured"):
                output = server.succeed("sshd -T")
                assert "mlkem768x25519-sha256" in output, f"missing ML-KEM KEX in: {output}"

            with subtest("etm macs only"):
                output = server.succeed("sshd -T")
                assert "hmac-sha2-512-etm" in output, f"missing ETM MAC in: {output}"

            with subtest("authorized keys present and not a symlink"):
                server.succeed("grep -q 'ssh-ed25519' /etc/ssh/authorized_keys")
                server.succeed("test -f /etc/ssh/authorized_keys && ! test -L /etc/ssh/authorized_keys")

            with subtest("key auth succeeds"):
                client.succeed("install -m 600 ${self}/tests/test-key /root/test-key")
                # Bounded on purpose: `succeed` runs the command with NO
                # timeout, so a stalled ssh blocks the driver until the
                # test's global timeout. A bounded, reported failure is
                # worth more than an hour of silence.
                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_batch
                    + " testuser@server -- true 2>&1",
                    timeout=dt.timedelta(seconds=120),
                )
                assert status == 0, f"first key login failed (status {status}): {output}"

            # Runtime support proof: every algorithm we configure must be
            # compiled into the installed OpenSSH (guards against the
            # nixpkgs pin dropping, renaming, or disabling an algorithm).
            with subtest("ssh -Q supports every configured algorithm"):
                for family, algs in [
                    ("kex", ${builtins.toJSON crypto.pqKex}),
                    ("cipher", ${builtins.toJSON crypto.aeadCiphers}),
                    ("mac", ${builtins.toJSON crypto.etmMacs}),
                ]:
                    status, output = client.execute(f"ssh -Q {family}")
                    assert status == 0, f"ssh -Q {family} failed: {output}"
                    missing = [a for a in algs if a not in output]
                    assert missing == [], f"client lacks {family} support: {missing}"

            # The PQ headline as runtime fact: assert the algorithm the
            # client actually negotiated (not just what sshd -T offers).
            with subtest("negotiated kex is post-quantum"):
                status, output = client.execute(
                    "ssh -vv -i /root/test-key"
                    + ssh_batch
                    + " testuser@server -- true 2>&1"
                )
                assert status == 0, f"key login failed: {output}"
                assert "kex: algorithm: mlkem768x25519-sha256" in output, (
                    f"client did not negotiate ML-KEM: {output}"
                )

            # An unauthorized key must fail, and the failure mode must be
            # the publickey-only method list (issue #1 regression guard).
            with subtest("wrong key is rejected"):
                client.succeed("ssh-keygen -t ed25519 -N ''' -f /root/wrong-key -q")
                status, output = client.execute(
                    "ssh -i /root/wrong-key"
                    + ssh_batch
                    + " testuser@server -- true 2>&1"
                )
                assert status != 0, "unauthorized key was accepted"
                assert "Permission denied (publickey)" in output, (
                    f"unexpected rejection mode: {output}"
                )

            # The banner is not just configured, it is actually delivered
            # to connecting clients (pre-auth, printed on stderr).
            with subtest("client observes the pre-auth banner"):
                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_batch
                    + " testuser@server -- true 2>&1"
                )
                assert status == 0, f"key login failed: {output}"
                assert "AUTHORIZED ACCESS ONLY" in output, (
                    f"banner not delivered to client: {output}"
                )

            # The fastfetch greeting is a login-SHELL hook, not an sshd
            # feature: drive a real interactive pty session through real
            # sshd, which then sets SSH_CONNECTION and SSH_TTY itself —
            # nothing injected. The </dev/null is load-bearing: ssh -tt
            # bridges its local stdin into the remote pty, and the test
            # driver's console stdin never EOFs, so the client lingers
            # until the driver timeout (root-caused via a variant matrix:
            # every -tt form stalls, every form passes with stdin
            # detached — bash/profile/the hook are irrelevant).
            with subtest("fastfetch greets interactive SSH logins when installed"):
                import re

                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_flags
                    + " -tt testuser@server 'bash -lc true' </dev/null 2>&1"
                )
                assert status == 0, f"forced-TTY login failed (status {status}): {output}"
                # With a real pty, fastfetch sees a TTY and colorizes its
                # labels (ESC[36mOS ESC[0m:), so the literal substring
                # "OS:" never appears — strip ANSI escapes first.
                clean = re.compile(r"\x1b\[[0-9;]*m").sub("", output)
                assert "OS:" in clean, f"fastfetch did not greet the login: {output}"

                # zsh is a login shell via -l (reads /etc/zprofile, which
                # sources /etc/profile): same real-pty path, different
                # shell - the greeting must not be bash-specific.
                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_flags
                    + " -tt testuser@server 'zsh -lc true' </dev/null 2>&1"
                )
                assert status == 0, f"zsh forced-TTY login failed (status {status}): {output}"
                clean_zsh = re.compile(r"\x1b\[[0-9;]*m").sub("", output)
                assert "OS:" in clean_zsh, f"fastfetch did not greet the zsh login: {output}"

            # The once-per-session marker: a pre-set SSH_FASTFETCH_SHOWN
            # must suppress the greeting (the exported marker is how su
            # and tmux panes stay silent without re-running sshd's env).
            # Negative assertions strip ANSI first: a FIRED fastfetch
            # colorizes its labels on the pty ("ESC[36mOS ESC[0m:"), so
            # the literal "OS:" never appears in raw output — checking
            # raw text would pass even when the hook fired (kill-switch
            # finding 2026-12-01: the un-stripped marker subtest survived
            # a guard removed entirely).
            # The once-per-session marker. PROVEN SUBTLETY (probe run
            # 2026-12-01): sshd executes -tt forced commands through the
            # user's shell AS A LOGIN SHELL - /etc/profile (and the hook)
            # runs BEFORE the forced command, so a marker preset inside
            # the command string cannot suppress the wrapper's greeting
            # (PRE/POST env probe printed 1s while fastfetch's logo had
            # already been emitted). The honest probe is a NESTED login
            # shell: the wrapper fires once and exports
            # SSH_FASTFETCH_SHOWN; the nested login shells inherit it and
            # must stay silent - exactly the su - / tmux-pane path.
            # Count on STRIPPED text: a fired greeting is colorized (raw
            # "OS:" never appears), so an unstripped count would be
            # vacuous (the original negative assertions were - caught by
            # this subtest's own kill-switch).
            with subtest("session marker suppresses nested login-shell greetings"):
                import re

                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_flags
                    + " -tt testuser@server 'bash -lc \"bash -lc true\"' </dev/null 2>&1"
                )
                assert status == 0, f"nested login failed (status {status}): {output}"
                clean_marker = re.compile(r"\x1b\[[0-9;]*m").sub("", output)
                count = clean_marker.count("OS:")
                assert count == 1, (
                    f"expected exactly one greeting per session, got {count}: {output}"
                )

            # The guards must keep non-interactive ssh commands and local
            # (non-SSH) login shells silent — scp/rsync/systemd output
            # contracts depend on this.
            with subtest("fastfetch stays quiet for commands and local shells"):
                import re

                status, output = client.execute(
                    "ssh -i /root/test-key"
                    + ssh_batch
                    + " testuser@server -- true 2>&1"
                )
                assert status == 0, f"plain command login failed: {output}"
                clean_quiet = re.compile(r"\x1b\[[0-9;]*m").sub("", output)
                assert "OS:" not in clean_quiet, (
                    f"fastfetch leaked into a non-interactive command: {output}"
                )
                local = server.succeed('bash -lc "true"')
                clean_local = re.compile(r"\x1b\[[0-9;]*m").sub("", local)
                assert "OS:" not in clean_local, (
                    f"fastfetch fired on a local non-SSH login shell: {local}"
                )

            # HM-in-NixOS runtime proof: the Home Manager client module —
            # not just a plain ssh binary — drives a real login. Its
            # activation script, rendered config, Host-block matching,
            # IdentityFile wiring, multiplexing socket location and
            # crypto defaults all face the real sshd.
            with subtest("HM client module activated"):
                client.wait_for_unit("home-manager-client.service")
                client.succeed("grep -q '^Host test$' /home/client/.ssh/config")
                mode = client.succeed("stat -c %a /home/client/.ssh/sockets").strip()
                assert mode == "700", f"activation script left sockets dir at {mode}"

            with subtest("HM-rendered config drives a real login"):
                client.succeed(
                    "install -m 600 ${self}/tests/test-key /home/client/.ssh/test_key"
                    + " && chown client /home/client/.ssh/test_key"
                )
                status, output = client.execute(
                    "sudo -u client -H ssh -o BatchMode=yes -vv test -- true 2>&1"
                )
                assert status == 0, f"HM-configured login failed: {output}"
                # The module's own crypto defaults must carry the connection.
                assert "kex: algorithm: mlkem768x25519-sha256" in output, (
                    f"HM client did not negotiate ML-KEM: {output}"
                )
                assert "AUTHORIZED ACCESS ONLY" in output, (
                    f"banner not delivered to the HM client: {output}"
                )

            with subtest("HM multiplexing socket lives in the activation-created dir"):
                client.succeed("sudo -u client -H ssh -f -N test")
                client.succeed("find /home/client/.ssh/sockets -type s | grep -q .")
                client.succeed("sudo -u client -H ssh -O exit test")

            # Positive control for the prompt path: on the variant node
            # where kbd-interactive + PAM are deliberately enabled, the
            # exchange must REALLY happen (the journal shows it) and a
            # locked account must still refuse the probed password. The
            # kill-switch for the refusal subtest above: give kbduser the
            # probed password and this subtest goes red, proving the test
            # detects a config where passwords work.
            #
            # The explicit wait is load-bearing: kbd-server is otherwise
            # only contacted here, and a fast client (e.g. once its HM
            # activation and subtests finish quickly) can reach this
            # subtest while kbd-server is still booting — observed as
            # "Connection refused" (2026-09-18).
            with subtest("enabled prompt path refuses a locked user"):
                kbd_server.wait_for_unit("sshd.service")
                kbd_server.wait_for_open_port(22)
                status, output = client.execute(
                    "sshpass -p 'definitely-wrong'"
                    + " ssh -o PubkeyAuthentication=no"
                    + " -o PreferredAuthentications=keyboard-interactive"
                    + " -o NumberOfPasswordPrompts=1"
                    + ssh_flags
                    + " kbduser@kbd-server -- true 2>&1"
                )
                assert status != 0, f"locked user's password was accepted: {output}"
                assert "Permission denied" in output or "Connection closed" in output, (
                    f"unexpected refusal mode: {output}"
                )
                status, jlog = kbd_server.execute(
                    "journalctl -u sshd | grep -i 'keyboard-interactive'"
                )
                assert "keyboard-interactive" in jlog, (
                    f"no real kbd-interactive exchange in the auth log: {jlog}"
                )

            # Golden snapshot: the effective sshd config, filtered to the
            # directives our module controls, must stay identical to the
            # committed snapshot. Catches accidental default drift that
            # per-directive greps cannot see (new lines need the key added
            # to sshdGoldenKeys).
            with subtest("sshd -T matches the committed golden snapshot"):
                status, output = server.execute("sshd -T 2>&1")
                assert status == 0, f"sshd -T failed: {output}"
                golden_keys = ${builtins.toJSON sshdGoldenKeys}
                current = {}
                for line in output.splitlines():
                    parts = line.split(None, 1)
                    if len(parts) == 2 and parts[0].lower() in golden_keys:
                        current[parts[0].lower()] = parts[1]
                golden = ${builtins.toJSON sshdGolden}
                if golden == "":
                    print("GOLDEN-BEGIN")
                    for k in sorted(current):
                        print(f"{k} {current[k]}")
                    print("GOLDEN-END")
                else:
                    expected = {}
                    for gline in golden.splitlines():
                        gkey, gval = gline.split(" ", 1)
                        expected[gkey] = gval
                    drift = {
                        k: [current.get(k), expected.get(k)]
                        for k in set(current) | set(expected)
                        if current.get(k) != expected.get(k)
                    }
                    assert current == expected, f"sshd -T drifted from golden: {drift}"
          '';
        };
      };
    };
}
