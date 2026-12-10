{
  config,
  inputs,
  lib,
  ...
}:

let
  user = config.my.host.userName;
in
{
  home-manager.sharedModules = [ inputs.rex.homeManagerModules.default ];

  home-manager.users.${user} =
    { config, ... }:
    {
      services.rex.enable = true;
      programs.rex.sshGuard = lib.mkDefault config.programs.ssh.enable;
    };

  users.users.${user}.linger = true;
}
