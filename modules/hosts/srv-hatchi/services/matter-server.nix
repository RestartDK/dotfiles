{
  flake.modules.nixos.srv-hatchi = _: {
    services.matter-server.enable = true;
  };
}
