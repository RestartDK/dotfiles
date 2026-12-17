{
  flake.modules.homeManager.theme-macos-observer =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      # dark-notify appends the current appearance, so this runs `render dark` or
      # `render light`.
      render = "${config.home.homeDirectory}/.config/theme/render";

      darkNotify = "/opt/homebrew/bin/dark-notify";
    in
    {
      launchd.agents.theme-appearance = {
        enable = true;
        # Only the observer sets the wallpaper on rebuild. Restart it when its
        # inputs change so dark-notify samples the current macOS appearance.
        restartTriggers = [
          config.xdg.configFile.theme.source
          config.xdg.dataFile."theme/modes".source
          config.xdg.dataFile."theme/palettes/${config.my.theme.runtime.dark}".source
          config.xdg.dataFile."theme/palettes/${config.my.theme.runtime.light}".source
        ];
        config = {
          ProgramArguments = [
            darkNotify
            "-c"
            render
          ];
          KeepAlive = true;
          RunAtLoad = true;

          # launchd starts an agent with a minimal PATH, so the renderer's
          # `command -v` guards would skip desktoppr and Ghostty without this.
          EnvironmentVariables.PATH = lib.concatStringsSep ":" [
            (lib.makeBinPath [ pkgs.desktoppr ])
            "/Applications/Ghostty.app/Contents/MacOS"
            "/usr/bin"
            "/bin"
            "/usr/sbin"
            "/sbin"
          ];
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/theme-appearance.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/theme-appearance-error.log";
        };
      };
    };

}
