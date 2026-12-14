{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.shell =
    { config, lib, ... }:
    let
      goEnv = {
        GOPATH = "${config.xdg.dataHome}/go";
        GOBIN = config.xdg.binHome;
        GOCACHE = "${config.xdg.cacheHome}/go-build";
      };
    in
    {
      imports = [
        homeManager.repo-commands
      ];

      programs.go = {
        enable = true;
        package = null;
        env = goEnv;
      };
      home.sessionVariables = goEnv;
      programs.direnv = {
        enable = true;
        enableZshIntegration = lib.mkDefault false;
        config = {
          global = {
            hide_env_diff = true;
            warn_timeout = "0s";
            log_filter = "^direnv: (loading|using flake|export )";
          };
        };
      };
      programs.zsh = {
        enable = true;
        enableCompletion = true;
        autosuggestion.enable = true;
        syntaxHighlighting.enable = true;
        # Register user completion directories before Home Manager runs compinit,
        # then load the substantive live-editable configuration.
        initContent = lib.mkMerge [
          (lib.mkOrder 550 ''
            [[ -d "$HOME/.zfunc" ]] && fpath+=("$HOME/.zfunc")
            [[ -d "$HOME/.local/share/zsh/site-functions" ]] && fpath=("$HOME/.local/share/zsh/site-functions" $fpath)
          '')
          (lib.mkOrder 1000 ''
            source "${../../config/shell/repo-env.zsh}"
            source "${../../config/shell/zshrc}"
          '')
          (lib.mkOrder 1100 ''
            [[ -r "$HOME/.config/zsh/local.zsh" ]] && source "$HOME/.config/zsh/local.zsh"
          '')
        ];
      };
      programs.starship = {
        enable = true;
        # The live zshrc runs `starship init zsh` itself.
        enableZshIntegration = false;
        settings = import ./_starship-settings.nix;
      };
      xdg = {
        localBinInPath = true;
      };

    };
}
