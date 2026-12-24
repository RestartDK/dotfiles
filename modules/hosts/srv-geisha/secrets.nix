{ inputs, self, ... }:
{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.sops-nix.nixosModules.sops ];

      sops = {
        useSystemdActivation = true;
        age.keyFile = "/var/lib/sops-nix/key.txt";
        age.sshKeyPaths = [ ];
        gnupg.sshKeyPaths = [ ];
      };

      # Check the ciphertext in the same source tree that supplies the manifest.
      system.checks = [ self.checks.x86_64-linux.geisha-secret-policy ];
      systemd.services.sops-install-secrets = lib.mkIf (config.sops.secrets != { }) {
        preStart =
          if builtins.pathExists ../../../.sops.yaml && builtins.pathExists ./backup.yaml then
            ''
              key=${config.sops.age.keyFile}
              test ! -L "$key"
              test "$(stat -c %u:%g:%a:%h "$key")" = 0:0:600:1
              recipient=$(${pkgs.age}/bin/age-keygen -y "$key" 2>/dev/null)
              [[ $recipient =~ ^age1[a-z0-9]{58}$ ]]
              grep -Fxq "  - &geisha $recipient" ${../../../.sops.yaml}
            ''
          else
            ''
              echo 'Missing Geisha recipient policy or encrypted backup.yaml' >&2
              exit 1
            '';
      };

      systemd.tmpfiles.rules = [ "d /var/lib/geisha 0700 root root -" ];
      # The offline installer verifies the staged identity before touching the disk.
      system.extraDependencies = [
        pkgs.age
        pkgs.sops
      ];
    };
}
