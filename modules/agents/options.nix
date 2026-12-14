{
  flake.modules.homeManager.ai-options =
    { lib, ... }:
    {
      options.my.ai = {
        profile = lib.mkOption {
          type = lib.types.enum [
            "work"
            "personal"
          ];
          default = "personal";
          description = "Global billing policy for native Pi sessions and delegated workers.";
        };

        openrouterKeyFile = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "/.+");
          default = null;
          description = "Runtime file that holds the OpenRouter key. Null links the repository model catalogue unchanged.";
        };

        opencodeKeyFile = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "/.+");
          default = null;
          description = "Runtime file that holds the OpenCode Go key. Null leaves the opencode-go provider on its environment variable.";
        };
      };
    };
}
