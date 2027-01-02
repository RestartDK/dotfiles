{
  self,
  pkgs,
  hosts,
  publicKey,
  autoDeploy,
  deployKey,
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
  deploy = self.vpsDeploy;
  vps = deploy.nodes.srv-geisha;
  mac = publicKey "geisha";
  shared = publicKey "homelab";
  nana = ''from="${hosts.nana.tailnet}/32",restrict,pty ${shared}'';
  accounts = [
    "root"
    user
  ];
  keysMatch = builtins.all (
    name:
    let
      inherit (cfg.users.users.${name}.openssh) authorizedKeys;
    in
    authorizedKeys.keys == [
      mac
      nana
    ]
    && authorizedKeys.keyFiles == [ ]
  ) accounts;
  distinctKeys =
    builtins.elemAt (lib.splitString " " mac) 1 != builtins.elemAt (lib.splitString " " shared) 1;
  pinMatches = cfg.environment.etc."geisha/ssh-host.pub".text == hosts.geisha.sshHostKey;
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
assert !(self.fleetSystems ? srv-geisha);
assert builtins.elem "geisha" self.fleetInventory.isolatedHosts;
assert builtins.elem "srv-geisha" self.fleetInventory.isolatedHosts;
assert builtins.all (name: !(self.deploy.nodes ? ${name})) (builtins.attrNames deploy.nodes);
assert vps.hostname == "srv-geisha" && vps.sshUser == user;
assert deploy.magicRollback && deploy.autoRollback;
assert builtins.elem "-oStrictHostKeyChecking=yes" vps.sshOpts;
assert builtins.elem "-oGlobalKnownHostsFile=/dev/null" vps.sshOpts;
assert builtins.elem "-oHostKeyAlias=srv-geisha" vps.sshOpts;
assert !cfg.system.autoUpgrade.enable && !(cfg.users.users ? deploy);
assert self.deploymentTargets.vps.srv-geisha.autoDeploy == autoDeploy;
assert !autoDeploy || deployKey != null;
assert (cfg.users.users ? vps-deploy) == (deployKey != null);
assert
  deployKey == null
  || (
    cfg.my.deploy.userName == "vps-deploy"
    && cfg.users.users.vps-deploy.openssh.authorizedKeys.keys == [ ]
    && cfg.users.users.vps-deploy.openssh.authorizedKeys.keyFiles == [ cfg.my.deploy.publicKeyFile ]
  );
assert cfg.networking.hostName == vps.hostname && cfg.networking.interfaces.eth0.useDHCP;
assert !(cfg ? disko);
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
assert ssh.settings.PermitRootLogin == "prohibit-password";
assert ssh.settings.AllowUsers == accounts ++ lib.optional (deployKey != null) "vps-deploy";
assert ssh.settings.AuthenticationMethods == "publickey";
assert ssh.authorizedKeysFiles == [ "/etc/ssh/authorized_keys.d/%u" ];
assert map (key: key.path) ssh.hostKeys == [ "/etc/ssh/ssh_host_ed25519_key" ];
assert pinMatches && distinctKeys && keysMatch;
assert account.linger && home.services.rex.enable && home.services.rex.extraListen == [ ];
assert
  cfg.sops.age.keyFile == null && cfg.sops.age.sshKeyPaths == [ "/etc/ssh/ssh_host_ed25519_key" ];
assert cfg.sops.gnupg.sshKeyPaths == [ ];
assert cfg.sops.useSystemdActivation && cfg.sops.validateSopsFiles;
assert cfg.services.onepassword-secrets.enable && cfg.services.onepassword-secrets.users == [ ];
assert cfg.services.onepassword-secrets.outputDir == "/run/geisha-onepassword";
assert lib.elem "opnix-secrets.service" cfg.systemd.services.geisha-backup.requires;
assert !(lib.elem "sops-install-secrets.service" cfg.systemd.services.geisha-backup.after);
assert cfg.services.prometheus.listenAddress == "127.0.0.1";
assert cfg.services.prometheus.exporters.node.listenAddress == "127.0.0.1";
assert cfg.services.prometheus.exporters.blackbox.listenAddress == "127.0.0.1";
pkgs.runCommand "geisha-policy"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.git
      pkgs.caddy
      pkgs.prometheus-blackbox-exporter
      cfg.services.prometheus.package.cli
      pkgs.curl
      pkgs.jq
    ];
    FEDORA_GRANT = self.packages.x86_64-linux.geisha-nana-root-key;
    EXPECTED_GRANT = pkgs.writeText "expected-geisha-grant" "${nana}\n";
    VPS_MODULE = ../../modules/hosts/srv-geisha/vps.nix;
    DEPLOY_PIN = self.packages.x86_64-linux.srv-geisha-known-hosts;
    EXPECTED_PIN = pkgs.writeText "expected-geisha-pin" "srv-geisha ${hosts.geisha.sshHostKey}\n";
    TRAITOR = ../../bin/traitor;
    CADDYFILE = cfg.services.caddy.configFile;
    PROBE_CONFIG = cfg.services.prometheus.exporters.blackbox.configFile;
    RULE_TEST = pkgs.replaceVars ./recovery-rules.yml.in {
      rules = builtins.toJSON cfg.services.prometheus.ruleFiles;
      metric = "server_backup_uploaded_seconds";
      alert = "ServerBackupOverdue";
    };
  }
  ''
    cmp -s "$FEDORA_GRANT" "$EXPECTED_GRANT"
    cmp -s "$DEPLOY_PIN" "$EXPECTED_PIN"
    export HOME=$TMPDIR/home
    mkdir -p "$HOME"
    bash ${./policy.sh}
  ''
