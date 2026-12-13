{
  flake.modules.nixos.docker =
    _:

    {
      virtualisation.docker = {
        enable = true;
        enableOnBoot = true;
      };
    };

}
