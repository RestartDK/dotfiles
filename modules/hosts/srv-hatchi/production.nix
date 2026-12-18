{ config, ... }:
let
  network = config.private;
in
{
  flake.modules.nixos.srv-hatchi-production =
    { config, ... }:
    {
      my.hatchi.onepassword = {
        tokenFile = "/var/lib/opnix/token";
        references = removeAttrs network.hatchiOnepasswordReferences [ "runnerAccessToken" ];
      };

      my.hatchi.infrastructure = network.hatchiInfrastructureReferences // {
        inherit (network.hatchiOnepasswordReferences) runnerAccessToken;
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
