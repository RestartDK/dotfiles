{ config, lib, ... }:
let
  private = config.private;
in
{
  options.private = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    description = "Values the public tree must not carry: addresses, the domain, names, keys and secret references. Every module reads them from here.";
  };

  config.private = import config.partitions.personal.extraInputs.private;

  config.flake.modules.nixos.private =
    { network, lib, ... }:
    {
      # `network` is a module argument only so the Hatchi VM tests can replace
      # it with synthetic addresses through `node.specialArgs`, which wins over
      # this default. Everything else reads the top-level `private` directly.
      _module.args.network = lib.mkDefault private;

      my.domain = lib.mkDefault network.domain;
      my.hosts = lib.mkDefault network.hosts;
      my.network = lib.mkDefault network.network;
      my.host.fullName = lib.mkDefault network.fullName;
      my.host.authorizedKeys = lib.mkDefault network.authorizedKeys.user;
      my.host.rootAuthorizedKeys = lib.mkDefault network.authorizedKeys.root;
    };
}
