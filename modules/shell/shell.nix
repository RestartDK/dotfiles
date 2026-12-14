{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.shell =
    { lib, pkgs, ... }:
    {
      imports = [
        homeManager.repo-commands
      ];

      # The command-line tools the shell is built around. config/shell/zshrc
      # initialises fzf, eza and zoxide itself, so their modules add no shell
      # integration; a consumer can turn it back on.
      programs = {
        eza = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        fd.enable = true;
        ripgrep.enable = true;
        fzf = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        bat.enable = true;
        jq.enable = true;
        lazygit = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        yazi = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
          package = lib.mkDefault (pkgs.yazi.override { _7zz = pkgs._7zz-rar; });
        };
        zoxide = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
      };

      home.packages = with pkgs; [
        yq
        # yazi's previewers and archive support.
        file
        ffmpeg
        _7zz-rar
        unzip
        poppler-utils
        resvg
        imagemagick
      ];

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
        enableZshIntegration = false;
        settings = import ./_starship-settings.nix;
      };
      xdg = {
        enable = true;
        localBinInPath = true;
      };

    };
}
