{ userName }:
{
  config,
  network,
  ...
}:
let
  home = config.users.users.${userName}.home;
in
{
  imports = [
    ../modules/secrets
  ];

  my.secrets = {
    inherit userName;
    tokenFile = "/etc/opnix-token";
    nixAccessTokens.reference = network.personalSecretReferences.githubFlakeToken or null;
    keys.openrouterApiKey = {
      reference = network.personalSecretReferences.openrouterApiKey;
      path = "${home}/.opnix-openrouter-api-key";
    };
    keys.opencodeApiKey = {
      reference = network.personalSecretReferences.opencodeApiKey;
      path = "${home}/.opnix-opencode-api-key";
    };
  };

  # Referencing an undeclared key fails evaluation as a missing attribute.
  home-manager.users.${userName}.my.ai = {
    openrouterKeyFile = config.my.secrets.paths.openrouterApiKey;
    opencodeKeyFile = config.my.secrets.paths.opencodeApiKey;
  };
}
