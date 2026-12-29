{ config, ... }:
let
  network = config.private;
  inherit (config.flake.modules) generic;
in
{
  flake.modules.nixos.srv-hatchi-production =
    { config, lib, ... }:
    {
      imports = [ generic.opnix-cli ];

      # The installer creates this directory root-only. Allow traversal, not listing.
      systemd.tmpfiles.rules = lib.optional config.services.onepassword-secrets.enable "d /var/lib/opnix 0710 root onepassword-secrets -";

      my.hatchi.onepassword = {
        tokenFile = "/var/lib/opnix/token";
        references = network.hatchiOnepasswordReferences;
      };

      my.hatchi.hermes.apiKeyReference = network.hatchiHermesApiKeyReference;

      assertions = [
        {
          assertion =
            config.my.network != null
            && config.my.network.clientNetworks != [ ]
            && config.my.network.upstreamDNS != [ ];
          message = "Hatchi requires client networks and upstream DNS resolvers before deployment";
        }
        {
          assertion = config.my.domain != "example.invalid";
          message = "Hatchi requires a real domain from the private input, not the public placeholder";
        }
      ];
    };

}
