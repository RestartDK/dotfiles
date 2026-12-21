{ config, lib, ... }:
let
  inherit (config.private) hosts sshPublicKeys;
  macKey = lib.strings.trim (builtins.readFile sshPublicKeys.geisha);
  # Hatchi has the same key. Only accept it from Nana's tailnet address.
  homelabKey = lib.strings.trim (builtins.readFile sshPublicKeys.homelab);
  nanaKey = ''from="${hosts.nana.tailnet}/32",restrict,pty ${homelabKey}'';
in
{
  flake.modules.nixos.srv-geisha =
    { config, pkgs, ... }:
    let
      accounts = [
        "root"
        config.my.host.userName
      ];
    in
    {
      users.users = lib.genAttrs accounts (_: {
        openssh.authorizedKeys.keys = [
          macKey
          nanaKey
        ];
      });
      services.openssh = {
        enable = true;
        openFirewall = false;
        generateHostKeys = false;
        hostKeys = [
          {
            type = "ed25519";
            path = "/etc/ssh/ssh_host_ed25519_key";
          }
        ];
        authorizedKeysInHomedir = false;
        settings = {
          AllowUsers = accounts;
          PermitRootLogin = "prohibit-password";
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          AuthenticationMethods = "publickey";
        };
      };
      environment.etc."geisha/ssh-host.pub".text = hosts.geisha.sshHostKey;
      systemd.services.sshd.preStart = ''
        actual=$(${pkgs.openssh}/bin/ssh-keygen -y -f /etc/ssh/ssh_host_ed25519_key)
        test "$(cut -d' ' -f1,2 <<< "$actual")" = "$(cut -d' ' -f1,2 /etc/geisha/ssh-host.pub)"
      '';
    };

  # Fedora needs the same authorized_keys entry before the NixOS migration.
  perSystem =
    { pkgs, ... }:
    {
      packages.geisha-nana-root-key = pkgs.writeText "geisha-nana-root-key" "${nanaKey}\n";
    };
}
