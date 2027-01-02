{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
  utilities =
    pkgs: archiver: with pkgs; [
      yq
      file
      ffmpeg
      archiver
      unzip
      poppler-utils
      resvg
      imagemagick
    ];
in
{
  perSystem =
    { config, pkgs, ... }:
    {
      devPackages = utilities pkgs pkgs._7zz ++ [
        config.packages.repo-exec
        pkgs.eza
        pkgs.fd
        pkgs.ripgrep
        pkgs.fzf
        pkgs.bat
        pkgs.jq
        pkgs.lazygit
        pkgs.yazi
        pkgs.zoxide
        pkgs.direnv
        pkgs.zsh
        pkgs.starship
      ];
    };

  flake.modules.homeManager.shell =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      archiver = if pkgs.config.allowUnfree then pkgs._7zz-rar else pkgs._7zz;
    in
    {
      imports = [
        homeManager.repo-commands
      ];

      programs = {
        eza = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
        fd.enable = true;
        ripgrep.enable = true;
        fzf = {
          enable = true;
          enableZshIntegration = true;
          defaultOptions = [
            "\${FZF_DEFAULT_OPTS:+$FZF_DEFAULT_OPTS }--style=minimal"
            "--color=base16"
          ];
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
          package = lib.mkDefault (pkgs.yazi.override { _7zz = archiver; });
        };
        zoxide = {
          enable = true;
          enableZshIntegration = lib.mkDefault false;
        };
      };

      home.packages = utilities pkgs archiver;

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
        history = {
          path = "$HOME/.zhistory";
          size = 999;
          save = 1000;
          share = true;
          expireDuplicatesFirst = true;
          ignoreDups = true;
        };
        setOptions = [ "HIST_VERIFY" ];
        shellAliases.ls = "eza --icons=always";
        sessionVariables = {
          EDITOR = "v";
          VISUAL = "v";
        };
        siteFunctions.pi = ''command repo-exec env -u PI_CODING_AGENT_DIR pi "$@"'';

        localVariables = {
          _profileBins = [
            "${config.xdg.stateHome}/nix/profiles/home-manager/home-path/bin"
            "/etc/profiles/per-user/${config.home.username}/bin"
          ];
          _prependBins = [
            ".rbenv/bin"
            ".bun/bin"
            "railpack/bin"
          ];
          _appendBins = [
            ".lmstudio/bin"
            ".pi/agent/bin"
            ".pub-cache/bin"
            ".kluster/cli/bin"
            ".greptile/bin"
          ];
        };
        initContent = lib.mkMerge [
          (lib.mkOrder 550 ''
            fpath+=("${config.home.profileDirectory}/share/zsh/site-functions")
            [[ -d "$HOME/.zfunc" ]] && fpath+=("$HOME/.zfunc")
            [[ -d "$HOME/.local/share/zsh/site-functions" ]] && fpath=("$HOME/.local/share/zsh/site-functions" $fpath)
          '')
          (lib.mkOrder 960 ''
            for socket in "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock" "$HOME/.1password/agent.sock"; do
              if [[ -S "$socket" ]]; then
                export SSH_AUTH_SOCK="$socket"
                break
              fi
            done
            unset socket

            _prepend_bin() {
              if [[ -d "$1" && ":$PATH:" != *":$1:"* ]]; then
                path=("$1" $path)
              fi
            }

            path=("''${(@)path:|_profileBins}")
            for dir in /run/current-system/sw/bin "$HOME/.nix-profile/bin" $_profileBins /opt/homebrew/bin; do
              _prepend_bin "$dir"
            done

            if (( $+commands[brew] )); then
              HOMEBREW_PREFIX="$(brew --prefix)"
              _prepend_bin "$HOMEBREW_PREFIX/bin"
              for dir in "$HOMEBREW_PREFIX/opt/postgresql@16" "$HOMEBREW_PREFIX/opt/llvm"; do
                [[ -d "$dir" ]] || continue
                _prepend_bin "$dir/bin"
                export LDFLAGS="-L$dir/lib''${LDFLAGS:+ $LDFLAGS}"
                export CPPFLAGS="-I$dir/include''${CPPFLAGS:+ $CPPFLAGS}"
              done
              if [[ -d "$HOMEBREW_PREFIX/opt/postgresql@16" ]]; then
                export PKG_CONFIG_PATH="$HOMEBREW_PREFIX/opt/postgresql@16/lib/pkgconfig''${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
              fi
              if go_prefix="$(brew --prefix go 2>/dev/null)"; then
                export GOROOT="$go_prefix/libexec"
              fi
              unset go_prefix
              _prepend_bin "$HOMEBREW_PREFIX/opt/openjdk/bin"
            fi

            for dir in $_prependBins; do
              _prepend_bin "$HOME/$dir"
            done
            [[ -n "$GOROOT" ]] && _prepend_bin "$GOROOT/bin"
            for dir in $_appendBins; do
              [[ -d "$HOME/$dir" ]] && path+=("$HOME/$dir")
            done
            if [[ -d "$HOME/Library/Android/sdk" ]]; then
              export JAVA_HOME="/Library/Java/JavaVirtualMachines/zulu-17.jdk/Contents/Home"
              export ANDROID_HOME="$HOME/Library/Android/sdk"
              for dir in emulator platform-tools; do
                [[ -d "$ANDROID_HOME/$dir" ]] && path+=("$ANDROID_HOME/$dir")
              done
            fi
            (( $+commands[rbenv] )) && eval "$(rbenv init -)"
            for dir in "$HOME/Library/pnpm" "$HOME/.local/share/pnpm"; do
              if [[ -d "$dir" ]]; then
                export PNPM_HOME="$dir"
                _prepend_bin "$dir"
                break
              fi
            done
            unset dir _profileBins _prependBins _appendBins
            unfunction _prepend_bin

            source "${../../config/shell/repo-env.zsh}"
            autoload -Uz add-zsh-hook
            add-zsh-hook precmd _repo_env_prompt
            add-zsh-hook chpwd _repo_env_prompt
          '')
          (lib.mkOrder 1050 ''
            (( $+commands[thefuck] )) && eval "$(thefuck --alias)"
            [[ -f "$HOME/.dart-cli-completion/zsh-config.zsh" ]] && source "$HOME/.dart-cli-completion/zsh-config.zsh"
            [[ -s "$HOME/.bun/_bun" ]] && source "$HOME/.bun/_bun"
            (( $+commands[kluster] )) && source <(kluster completion zsh)
          '')
          (lib.mkOrder 1150 ''
            [[ -r "$HOME/.config/zsh/local.zsh" ]] && source "$HOME/.config/zsh/local.zsh"
          '')
        ];
      };
      programs.starship = {
        enable = true;
        enableZshIntegration = true;
        settings = import ./_starship-settings.nix;
      };
      xdg = {
        enable = true;
        localBinInPath = true;
      };

    };
}
