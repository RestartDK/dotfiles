{
  flake.modules.homeManager.sketchybar =
    { config, pkgs, ... }:
    let
      bar = config.programs.sketchybar.finalPackage;
      watch = pkgs.writeShellScript "watch-spaceman" ''
        dir="$HOME/Library/Application Support/Spaceman"
        ${pkgs.fswatch}/bin/fswatch -m kqueue_monitor -o -l 0.1 "$dir/workspace-state.json" "$dir/config.toml" |
          while read -r _; do
            ${bar}/bin/sketchybar --trigger spaceman_change
          done
      '';
    in
    {
      home.packages = [ config.my.packages.omarchy-bar ];
      programs.sketchybar = {
        enable = true;
        config = {
          source = ../config/sketchybar;
          recursive = true;
        };
        extraPackages = [
          config.my.packages.omarchy-bar
          pkgs.blueutil
          pkgs.jq
          pkgs.switchaudio-osx
          pkgs.zstd
        ];
      };

      launchd.agents.sketchybar.restartTriggers = [ config.programs.sketchybar.config.source ];

      # Spaceman can change workspaces without changing the frontmost app or macOS Space.
      launchd.agents.sketchybar-workspaces = {
        enable = true;
        config = {
          ProgramArguments = [ "${watch}" ];
          KeepAlive = true;
          RunAtLoad = true;
        };
      };
    };
}
