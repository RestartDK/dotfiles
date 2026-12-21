{ pkgs, self }:
let
  cfg = self.nixosConfigurations.srv-nana.config;
  home = cfg.home-manager.users.${cfg.my.host.userName};
in
assert cfg.my.desktop == "nixarchy";
assert cfg.programs.nixarchy.enable;
assert cfg.programs.nixarchy.displayManagerBackend == "greetd";
assert cfg.services.greetd.enable;
assert !cfg.services.displayManager.sddm.enable;
assert cfg.services.displayManager.autoLogin.enable;
assert cfg.services.displayManager.autoLogin.user == cfg.my.host.userName;
assert cfg.programs.steam.enable;
assert home.programs.hex.enable;
assert cfg.programs.nixarchy.voice.enable;
assert !cfg.services.kanata.enable;
assert !(cfg.systemd.services ? rustdesk);
assert cfg.hardware.nvidia.open;
assert !cfg.boot.loader.grub.useOSProber;
assert cfg.services.openssh.enable;
assert builtins.any (
  file: builtins.baseNameOf file == "homelab-ssh.pub"
) cfg.users.users.${cfg.my.host.userName}.openssh.authorizedKeys.keyFiles;
assert
  cfg.networking.nameservers == [
    cfg.my.hosts.hatchi.lan
    cfg.my.hosts.hatchi.tailnet
    "1.1.1.1"
    "1.0.0.1"
  ];
assert cfg.networking.networkmanager.dns == "none";
assert builtins.elem "cache.${cfg.my.domain}" cfg.networking.hosts.${cfg.my.hosts.hatchi.lan};
pkgs.runCommand "srv-nana-policy" { } ''
  touch $out
''
