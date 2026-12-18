{
  flake.modules.homeManager.rex = {
    programs.rex.config = ../config/rex/init.lua;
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
