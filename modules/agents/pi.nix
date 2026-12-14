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
      piPackageNames = import ../../packages/pi-package-names.nix;
      piMcpSource =
        if config.my.ai.profile == "work" then
          ../../config/pi/agent/mcp-work.json
        else
          ../../config/pi/agent/mcp.json;
      repoCommands = pkgs.callPackage ../../packages/repo-exec { };
      # One store copy of the whole agent tree. Home Manager links each
      # subdirectory separately.
      piAgentRoot = pkgs.copyPathToStore ../../config/pi/agent;
      # Keep the result a path. Home Manager copies paths into their own store
      # paths, but interpolating the flake root into a string instead makes the
      # whole tree an input to the produced derivation, which uncaches every host
      # on every commit.
      configPath = relative: ../../. + "/${relative}";
      piSettings = builtins.fromJSON (
        builtins.readFile (pkgs.copyPathToStore (configPath config.my.pi.settingsFile))
      );
      piPackage = name: {
        source = "${config.my.packages.${name}}/lib/node_modules/${name}";
        recursive = false;
        force = true;
      };
      piPackageFiles = builtins.listToAttrs (
        map (name: {
          name = ".pi/agent/packages/${name}";
          value = piPackage name;
        }) piPackageNames
      );
      keyedProviders = lib.filterAttrs (_: path: path != null) {
        openrouter = config.my.ai.openrouterKeyFile;
        "opencode-go" = config.my.ai.opencodeKeyFile;
      };
      modelsFile =
        if keyedProviders == { } then
          {
            source = ../../config/pi/agent/models.json;
            force = true;
          }
        else
          let
            models = builtins.fromJSON (builtins.readFile ../../config/pi/agent/models.json);
            providerKeys = lib.mapAttrsToList (provider: path: {
              name = provider;
              value.apiKey = "!${pkgs.coreutils}/bin/cat ${lib.escapeShellArg path}";
            }) keyedProviders;
          in
          {
            source = (pkgs.formats.json { }).generate "pi-models.json" (
              lib.recursiveUpdate models { providers = builtins.listToAttrs providerKeys; }
            );
            force = true;
          };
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

      config = lib.mkMerge [
        {
          home.file.".pi/agent/keybindings.json" = {
            source = ../../config/pi/agent/keybindings.json;
            force = true;
          };
          home.file.".pi/agent/settings.json" = {
            source = (pkgs.formats.json { }).generate "pi-settings.json" (
              { shellPath = "${repoCommands}/bin/repo-bash"; } // piSettings
            );
            force = true;
          };
          home.file.".pi/agent/models.json" = modelsFile;
          home.file.".pi/agent/mcp.json" = {
            source = piMcpSource;
            force = true;
          };
          home.file.".pi/agent/extensions" = {
            source = "${piAgentRoot}/extensions";
            recursive = true;
            force = true;
          };
          home.file.".pi/agent/bin" = {
            source = "${piAgentRoot}/bin";
            recursive = true;
            force = true;
          };
          home.file.".pi/agent/prompts" = {
            source = "${piAgentRoot}/prompts";
            recursive = true;
            force = true;
          };
          home.file.".pi/agent/themes" = {
            source = "${piAgentRoot}/themes";
            recursive = true;
            force = true;
          };

        }
        { home.file = piPackageFiles; }
      ];
    };
}
