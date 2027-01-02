{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      piMcpSource =
        if config.my.ai.profile == "work" then
          ../../config/pi/agent/mcp-work.json
        else
          ../../config/pi/agent/mcp.json;
      repoCommands = pkgs.callPackage ../../packages/repo-exec { };
      piAgentRoot = pkgs.copyPathToStore ../../config/pi/agent;
      configPath = relative: ../../. + "/${relative}";
      piSettings = builtins.fromJSON (
        builtins.readFile (pkgs.copyPathToStore (configPath config.my.pi.settingsFile))
      );
      keyedProviders = lib.filterAttrs (_: path: path != null) {
        openrouter = config.my.ai.openrouterKeyFile;
        "opencode-go" = config.my.ai.opencodeKeyFile;
      };
      modelsFile =
        if keyedProviders == { } then
          ../../config/pi/agent/models.json
        else
          let
            models = builtins.fromJSON (builtins.readFile ../../config/pi/agent/models.json);
            providerKeys = lib.mapAttrsToList (provider: path: {
              name = provider;
              value.apiKey = "!${pkgs.coreutils}/bin/cat ${lib.escapeShellArg path}";
            }) keyedProviders;
          in
          (pkgs.formats.json { }).generate "pi-models.json" (
            lib.recursiveUpdate models { providers = builtins.listToAttrs providerKeys; }
          );
    in
    {
      imports = [
        homeManager.ai-options
        homeManager.repo-commands
        homeManager.retire-checkout-links
      ];

      options.my.pi.settingsFile = lib.mkOption {
        type = lib.types.str;
        default = "config/pi/agent/settings.json";
        description = ''
          Repo-relative Pi settings JSON used to generate ~/.pi/agent/settings.json.
          Home Manager defaults shellPath to the matching packaged repo-bash store path.
          Explicit settings, including a custom shellPath, remain unchanged.
        '';
      };

      config.home.file = {
        ".pi/agent/keybindings.json".source = ../../config/pi/agent/keybindings.json;
        ".pi/agent/settings.json".source = (pkgs.formats.json { }).generate "pi-settings.json" (
          { shellPath = "${repoCommands}/bin/repo-bash"; } // piSettings
        );
        ".pi/agent/models.json".source = modelsFile;
        ".pi/agent/mcp.json".source = piMcpSource;
        ".pi/agent/extensions/pi-vim" = {
          source = "${piAgentRoot}/extensions/pi-vim";
          recursive = true;
        };
        ".pi/agent/bin" = {
          source = "${piAgentRoot}/bin";
          recursive = true;
        };
        ".pi/agent/prompts" = {
          source = "${piAgentRoot}/prompts";
          recursive = true;
        };
        ".pi/agent/themes" = {
          source = "${piAgentRoot}/themes";
          recursive = true;
        };
      };
    };

  flake.modules.homeManager.pi-cli =
    { config, ... }:
    {
      imports = [ homeManager.pi ];
      home.packages = [ config.my.packages.pi ];
    };

  perSystem =
    { pkgs, ... }:
    {
      checks.pi-vim =
        pkgs.runCommand "pi-vim-tests"
          {
            nativeBuildInputs = [ pkgs.bun ];
          }
          ''
            export HOME=$TMPDIR
            bun test ${../../config/pi/agent/extensions/pi-vim}
            touch $out
          '';
    };
}
