{ inputs, ... }:
{
  flake.modules.homeManager.rex =
    { pkgs, ... }:
    {
      programs.rex.config = ../config/rex/init.lua;

      # TODO: Replace Rex Rune and drop its flake input when Rex ships an official Linux client.
      home.packages = [ inputs.rex-rune.packages.${pkgs.stdenv.hostPlatform.system}.default ];
    };

  flake.modules.nixos.rex =
    {
      config,
      lib,
      ...
    }:

    let
      user = config.my.host.userName;
    in
    {
      home-manager.users.${user} =
        { config, ... }:
        {
          services.rex.enable = true;
          programs.rex.sshGuard = lib.mkDefault config.programs.ssh.enable;
        };

      users.users.${user}.linger = true;
    };

}
