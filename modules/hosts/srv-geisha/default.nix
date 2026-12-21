{ config, lib, ... }:
let
  inherit (config.private.hosts) geisha nana;
  geishaKey = ../../../config/ssh/public-keys/geisha.pub;
  # Hatchi and Nana share this identity. Only Nana may use it here.
  homelabKey = ../../../config/ssh/public-keys/homelab-ssh.pub;
  publicKey = path: lib.strings.trim (builtins.readFile path);
in
{
  perSystem =
    { pkgs, ... }:
    let
      knownHosts = pkgs.writeText "geisha-known-hosts" "${geisha.tailnet} ${geisha.sshHostKey}\n";
      provision = pkgs.writeShellApplication {
        name = "geisha-ssh";
        runtimeInputs = [ pkgs.openssh ];
        text = ''
          exec ssh -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${knownHosts} \
            -o IdentitiesOnly=yes -i ${geishaKey} \
            root@${geisha.tailnet} bash -se <<'REMOTE'
          set -eu
          test "$(hostname -s)" = srv-geisha
          if ! id dkumlin >/dev/null 2>&1; then
            useradd --create-home --shell /bin/bash dkumlin
          fi
          # Never write through a user-controlled path with root privileges.
          runuser -u dkumlin -- bash -se <<'USER'
          set -eu
          umask 077
          cd /home/dkumlin
          install -d -m 700 .ssh
          tmp=$(mktemp .ssh/authorized_keys.XXXXXXXX)
          trap 'rm -f "$tmp"' EXIT
          cat > "$tmp" <<'KEYS'
          from="${nana.tailnet}",no-agent-forwarding ${publicKey homelabKey}
          from="100.64.0.0/10",no-agent-forwarding ${publicKey geishaKey}
          KEYS
          ssh-keygen -lf "$tmp"
          mv -fT "$tmp" .ssh/authorized_keys
          USER
          restorecon -R /home/dkumlin/.ssh
          REMOTE
        '';
      };
    in
    {
      apps.geisha-ssh = {
        type = "app";
        program = lib.getExe provision;
      };
    };
}
