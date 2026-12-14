{
  flake.modules.nixos.srv-hatchi-matter-server = _: {
    services.matter-server.enable = true;
  };

}
