{
  self,
  pkgs,
  hosts,
  publicKey,
}:
let
  inherit (pkgs) lib;
  host = self.nixosConfigurations.srv-geisha;
  cfg = host.config;
  ssh = cfg.services.openssh;
  user = cfg.my.host.userName;
  account = cfg.users.users.${user};
  home = cfg.home-manager.users.${user};
  fw = cfg.networking.firewall;
  deploy = self.geishaDeploy;
  vps = deploy.nodes.srv-geisha;
  keysMatch =
    account.openssh.authorizedKeys.keys == [
      (publicKey "geisha")
      ''from="${hosts.nana.tailnet}" ${publicKey "homelab"}''
    ];
  isolated = builtins.all (
    entry:
    !builtins.elem entry.name [
      "geisha"
      "srv-geisha"
    ]
  ) self.fleetInventory.hosts;
in
assert isolated;
assert
  builtins.attrNames self.deploy.nodes == [
    "srv-hatchi"
    "srv-nana"
  ];
assert builtins.attrNames deploy.nodes == [ "srv-geisha" ];
assert vps.hostname == "srv-geisha" && vps.sshUser == user;
assert deploy.magicRollback && deploy.autoRollback;
assert builtins.elem "-oStrictHostKeyChecking=yes" deploy.sshOpts;
assert builtins.elem "-oGlobalKnownHostsFile=/dev/null" deploy.sshOpts;
assert !cfg.system.autoUpgrade.enable && !(cfg.users.users ? deploy);
assert cfg.networking.hostName == vps.hostname && cfg.networking.interfaces.eth0.useDHCP;
assert host.pkgs.stdenv.hostPlatform.system == "x86_64-linux";
assert !cfg.virtualisation.docker.enable && !(cfg ? disko);
assert cfg.boot.loader.grub.enable && !cfg.boot.loader.grub.efiSupport;
assert !cfg.geisha.storage.dataWritable;
assert fw.enable && !ssh.openFirewall && fw.allowedTCPPortRanges == [ ];
assert
  lib.sort builtins.lessThan fw.allowedTCPPorts == [
    80
    443
  ];
assert
  lib.sort builtins.lessThan fw.allowedUDPPorts == [
    443
    cfg.services.tailscale.port
  ];
assert fw.interfaces.tailscale0.allowedTCPPorts == [ 22 ];
assert builtins.all (name: name == "lo") fw.trustedInterfaces;
assert cfg.services.tailscale.enable && cfg.services.tailscale.authKeyFile == null;
assert ssh.enable && !ssh.generateHostKeys && !ssh.authorizedKeysInHomedir;
assert !ssh.settings.PasswordAuthentication && !ssh.settings.KbdInteractiveAuthentication;
assert ssh.settings.PermitRootLogin == "no" && ssh.settings.AllowUsers == [ user ];
assert keysMatch && account.openssh.authorizedKeys.keyFiles == [ ];
assert account.linger && home.services.rex.enable && home.services.rex.extraListen == [ ];
assert cfg.services.onepassword-secrets.enable && cfg.services.onepassword-secrets.users == [ ];
assert cfg.services.prometheus.listenAddress == "127.0.0.1";
assert cfg.services.prometheus.exporters.node.listenAddress == "127.0.0.1";
assert cfg.services.caddy.enable;
pkgs.runCommand "geisha-policy"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.git
      pkgs.caddy
      pkgs.curl
      pkgs.jq
    ];
    TRAITOR = ../../bin/traitor;
    CADDYFILE = cfg.services.caddy.configFile;
  }
  ''
    export HOME=$TMPDIR/home
    mkdir -p "$HOME"
    bash ${./policy.sh}
  ''
