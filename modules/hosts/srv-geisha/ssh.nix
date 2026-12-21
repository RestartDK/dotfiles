{ config, lib, ... }:
let
  inherit (config.private) hosts sshPublicKeys;
  # Hatchi has the same key. Only accept it from Nana's tailnet address.
  homelabKey = lib.strings.trim (builtins.readFile sshPublicKeys.homelab);
  nanaRootKey = ''from="${hosts.nana.tailnet}/32",restrict,pty ${homelabKey}'';
in
{
  flake.modules.nixos.srv-geisha.users.users.root.openssh.authorizedKeys.keys = [ nanaRootKey ];

  # Fedora needs the same authorized_keys entry before the NixOS migration.
  perSystem =
    { pkgs, ... }:
    {
      packages.geisha-nana-root-key = pkgs.writeText "geisha-nana-root-key" "${nanaRootKey}\n";
    };
}
