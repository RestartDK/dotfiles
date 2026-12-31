{ config, inputs, ... }:
let
  inherit (config.flake.modules) darwin homeManager generic;
in
{
  flake.modules.darwin.dkumlin-twin-macbook-pro =
    {
      lib,
      options,
      pkgs,
      ...
    }:

    {
      imports = [
        inputs.opnix.darwinModules.default
        generic.personal-secrets
        generic.fleet-options
        darwin.determinate-nix
        darwin.spotlight-hotkeys
        darwin.sudo-touch-id
        generic.theme-options
        generic.theme-system
      ];

      my.theme = {
        active = "tokyo-dark";
        palettes = lib.recursiveUpdate options.my.theme.palettes.default {
          tokyo-day.wallpaper = ../../theme/backgrounds/harbor-day.png;
          tokyo-dark.wallpaper = ../../theme/backgrounds/harbor-night.png;
        };
      };

      my.secrets.userName = "danielkumlin";
      home-manager.users.danielkumlin = homeManager.dkumlin-twin-macbook-pro;

      my.darwin.spotlightHotkeys.enable = true;

      nixpkgs.config.allowUnfree = true;

      networking = {
        hostName = "dkumlin-twin-macbook-pro";
        localHostName = "dkumlin-twin-macbook-pro";
        computerName = "Daniel’s Twin MacBook Pro";
      };

      users.users.danielkumlin.home = "/Users/danielkumlin";

      programs.zsh.enable = true;

      environment.systemPackages = with pkgs; [
        curl
        git
        vim
      ];

      homebrew = {
        enable = true;
        onActivation = {
          autoUpdate = false;
          upgrade = false;
          cleanup = "uninstall";
        };

        taps = [
          "anomalyco/tap"
          "aws/tap"
          "cormacrelf/tap"
          "getsentry/tools"
          "leoafarias/fvm"
          "oven-sh/bun"
          "steipete/tap"
        ];

        brews = [
          "act"
          "aws/tap/eksctl"
          "awscli"
          "bash"
          "bc"
          "btop"
          "caddy"
          "cloudflared"
          "cmake"
          "cocoapods"
          "coreutils"
          "cormacrelf/tap/dark-notify"
          "deno"
          "dfu-util"
          "eza"
          "fastfetch"
          "ffmpeg"
          "flyctl"
          "fzf"
          "gawk"
          "gh"
          "glab"
          "gnu-sed"
          "go"
          "helm"
          "hf"
          "imagemagick"
          "jq"
          "lazygit"
          "leoafarias/fvm/fvm"
          "llvm"
          "luarocks"
          "mise"
          "neovim"
          "ninja"
          "nmap"
          "nowplaying-cli"
          "openjdk"
          "oven-sh/bun/bun"
          "pandoc"
          "perl"
          "pnpm"
          "poppler"
          "postgresql@16"
          "rbenv"
          "starship"
          "thefuck"
          "tree"
          "tree-sitter-cli"
          "uv"
          "watchman"
          "yarn"
        ];

        casks = [
          "1password"
          "1password-cli"
          "betterdisplay"
          "bruno"
          "codex-app"
          "cursor"
          "flutter"
          "font-jetbrains-mono-nerd-font"
          "font-monaspice-nerd-font"
          "font-noto-sans-symbols-2"
          "font-sauce-code-pro-nerd-font"
          "font-source-sans-3"
          "ghostty"
          "helium-browser"
          {
            name = "anomalyco/tap/hex";
            trusted = true;
          }
          {
            name = "anomalyco/tap/spaceman";
            trusted = true;
          }
          "godot"
          "karabiner-elements"
          "linear"
          "obsidian"
          "orbstack"
          "raycast"
          "rustdesk"
          "skim"
          "slack"
          "spotify"
          "t3-code"
          "tailscale-app"
          "whatsapp"
        ];

      };

      system = {
        primaryUser = "danielkumlin";
        # Keep macOS's per-display work area. SketchyBar covers the menu strip
        # until the tray is clicked, so Spaceman needs no extra top gap.
        defaults.NSGlobalDomain._HIHideMenuBar = false;
        # Keep the Home Manager copy on the release pinned in the dotfiles.
        defaults.CustomUserPreferences."com.earendil.pi-roam" = {
          SUEnableAutomaticChecks = false;
          SUAutomaticallyUpdate = false;
        };
        defaults.dock = {
          autohide = true;
          orientation = "left";
          persistent-apps = [
            "/Applications/Slack.app"
            "/Applications/Linear.app"
            "/Applications/Helium.app"
            "/Applications/Rex.app"
          ];
          show-recents = false;
          tilesize = 51;
        };

        stateVersion = 6;
      };
    };

  flake.modules.homeManager.dkumlin-twin-macbook-pro =
    { config, pkgs, ... }:

    {
      imports = [
        homeManager.cobb-forwarding
        homeManager.dev-toolchains
        homeManager.fleet
        homeManager.agent-desktop
        homeManager.traitor
        homeManager.shell
        homeManager.git-identity
        homeManager.neovim
        homeManager.tuicr
        homeManager.herdr
        homeManager.btop
        homeManager.thefuck
        homeManager.ghostty
        homeManager.karabiner
        homeManager.sketchybar
        homeManager.agents
        homeManager.theme
        homeManager.stylix-targets
        homeManager.theme-macos-observer
        homeManager.ssh
        homeManager.work-ssh
      ];

      my.workSSH = {
        rexHost = "titan-2";
        identities = {
          github = "twin-github";
          titan = "twin-titan";
        };
      };

      programs.rex = {
        enable = true;
        config = ../../../config/rex/init.lua;
      };

      home = {
        username = "danielkumlin";
        homeDirectory = "/Users/danielkumlin";
        stateVersion = "26.05";

        file."Library/Application Support/Spaceman/config.toml" = {
          source = ../../../config/spaceman/config.toml;
          force = true;
        };

        packages = with pkgs; [
          esp-generate
          config.my.packages.dokploy
          config.my.packages.pi-roam
        ];
      };

      my.ai.profile = "personal";
      my.packages.pi = inputs.pi.packages.${pkgs.stdenv.hostPlatform.system}.default;

    };

  flake.darwinConfigurations.dkumlin-twin-macbook-pro = inputs.nix-darwin.lib.darwinSystem {
    system = "aarch64-darwin";
    modules = [
      darwin.dkumlin-twin-macbook-pro
      inputs.stylix.darwinModules.stylix
      inputs.home-manager.darwinModules.home-manager
      generic.home-manager
    ];
  };
}
