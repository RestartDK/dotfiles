{ config, inputs, ... }:
let
  inherit (config.flake.modules) darwin homeManager generic;
in
{
  flake.modules.darwin.dkumlin-twin-macbook-pro =
    { pkgs, ... }:

    {
      imports = [
        inputs.opnix.darwinModules.default
        generic.personal-secrets
        darwin.determinate-nix
        darwin.spotlight-hotkeys
        generic.theme-options
        generic.theme-system
      ];

      my.theme.active = "tokyo-dark";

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

      # This host treats the Homebrew lists below as authoritative. During
      # activation, nix-darwin prunes Homebrew packages not declared here.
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
          "withgraphite/tap"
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
          "withgraphite/tap/graphite"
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
          # anomalyco/tap is third-party, so Homebrew refuses to load its cask under
          # HOMEBREW_REQUIRE_TAP_TRUST. Per-cask trust only applies to a
          # fully-qualified name; a bare "hex" resolves through the tap and gets
          # skipped, so the qualified form is the trustedCasks equivalent.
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
        ];

        # Installed manually/vendor-managed on this Mac for now. Do not add these
        # to `casks` until intentionally migrating them to Homebrew ownership,
        # otherwise `brew bundle` may try to reinstall over existing .app bundles.
        # Manual apps: affinity-designer, affinity-photo, affinity-publisher,
        # android-studio, chatgpt, discord, google-chrome,
        # nextcloud, nordvpn, ollama-app.
        # Also intentionally unmanaged for now: codexbar, emdash, warp, zulu@17.
      };

      system = {
        primaryUser = "danielkumlin";
        defaults.dock = {
          autohide = true;
          orientation = "left";
          persistent-apps = [
            "/Applications/Slack.app"
            "/Applications/Linear.app"
            "/Applications/Helium.app"
            "/Applications/Rex.app"
            "/Applications/Ghostty.app"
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
        homeManager.dev-packages
        homeManager.live-config
        homeManager.stylix-targets
        homeManager.theme-macos-observer
        homeManager.rex-agent-forwarding
        homeManager.ssh
        homeManager.work-ssh
      ];

      my.workSSH = {
        enable = true;
        identities = {
          github = "twin-github";
          titan = "twin-titan";
        };
      };

      # The Rex app runs the server on macOS; this adds the CLI, terminfo, the ssh
      # guard, and the tracked init.lua. The shared Home Manager settings import the
      # Rex module.
      programs.rex = {
        enable = true;
        config = ../../../config/rex/init.lua;
      };

      # Only lend this Mac's OpenSSH agent to Rex sessions on the work dev host.
      my.rexAgentForwarding = {
        enable = true;
        host = "titan-2";
        agentSocket = "${config.home.homeDirectory}/.ssh/openssh-agent.sock";
        interval = 30;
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
        ];
      };

      my.ai.profile = "personal";

      my.liveConfig = {
        enable = true;
        groups = {
          shell = true;
          git = true;
          editors = true;
          terminalTools = true;
          ghostty = true;
          agents = true;
          macos = true;
        };
      };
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
