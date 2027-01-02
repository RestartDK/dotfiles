{
  description = "Daniel's Nix-native cross-device configuration";

  inputs = {
    # The top-level configuration every file under ./modules belongs to, and
    # the library that imports them all.
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    import-tree.url = "github:vic/import-tree";

    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    karabiner.url = "github:RestartDK/karabiner.nix";
    karabiner.inputs.nixpkgs.follows = "nixpkgs";

    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager-unstable.url = "github:nix-community/home-manager";
    home-manager-unstable.inputs.nixpkgs.follows = "nixpkgs-unstable";

    stylix.url = "github:nix-community/stylix/release-26.11";
    stylix.inputs.nixpkgs.follows = "nixpkgs";

    nixos-hardware.url = "github:NixOS/nixos-hardware";
    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";

    disko.url = "github:nix-community/disko/ff8702b4de27f72b4c78573dfb89ec74e36abdf1";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    nixos-anywhere.url = "github:nix-community/nixos-anywhere/9df41112343713520ba071674cf8e45e91c25845";
    nixos-anywhere.inputs.nixpkgs.follows = "nixpkgs";
    nixos-anywhere.inputs.disko.follows = "disko";
    opnix.url = "github:brizzbuzz/opnix/0ea3a9e6a94fdd0c444aa7729b98e568a0588222";
    opnix.inputs.nixpkgs.follows = "nixpkgs";
    deploy-rs.url = "github:serokell/deploy-rs/414ac5f35d79aabe5a0bf52451d8cf61eadf6c88";
    deploy-rs.inputs.nixpkgs.follows = "nixpkgs";

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";

    llm-agents.url = "github:numtide/llm-agents.nix";
    pi.url = "github:earendil-works/pi/stable";

    hermes-agent.url = "github:NousResearch/hermes-agent/v0.22.5";

    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    lefthook-nix = {
      url = "github:sudosubin/lefthook.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Private repo: the git fetcher uses git credentials instead of the
    # anonymous API.
    # Mangy is an application with its own lockfile. It builds and runs on the
    # nixpkgs it pins, so a bump here cannot change its bun.
    mangy.url = "git+https://github.com/RestartDK/mangy?ref=main";

    # Release each Geisha application independently, with its own locked toolchain.
    bugpoint.url = "github:RestartDK/bugpoint";
    capstone.url = "github:RestartDK/capstone";
    complai.url = "github:RestartDK/compl.ai";
    dandori.url = "github:RestartDK/dandori";
    flox.url = "github:RestartDK/flox";
    holodeck.url = "github:RestartDK/holodeck";
    offline-leetcode.url = "github:RestartDK/offline-leetcode";
    oncall.url = "github:RestartDK/oncall";
    signscribe.url = "github:RestartDK/signscribe";
    sparkyfitness.url = "github:CodeWithCJ/SparkyFitness/v1.11.0";
    website.url = "github:RestartDK/dk-website";

    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    # Rex terminal multiplexer: prebuilt CLI plus its home-manager module.
    # Preview channel to match the manually installed Rex Beta app on macOS.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Keep Rex Rune's nixpkgs pin for its Rust and Zig toolchain.
    rex-rune.url = "github:shuv1337/rex-rune/v0.23.1";

    # Keep the editor current without upgrading the host or its Home Manager.
    neovim-nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    neorex = {
      url = "github:alexrlocke/neorex/v0.3.4";
      inputs.nixpkgs.follows = "neovim-nixpkgs";
    };

    nixarchy.url = "github:olafkfreund/nixarchy/release";
    nixarchy.inputs.nixpkgs.follows = "nixpkgs-unstable";
    nixarchy.inputs.home-manager.follows = "home-manager-unstable";

    omarchy-backgrounds = {
      url = "github:omacom/omarchy-themes-backgrounds";
      flake = false;
    };

    hex = {
      url = "github:anomalyco/hex";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager-unstable";
    };

    private = {
      url = "github:RestartDK/dotfiles-private";
      flake = false;
    };

  };

  # The dendritic pattern (https://github.com/mightyiam/dendritic): this file
  # is the only entry point, and every Nix file under ./modules is a module of
  # one flake-parts configuration. Paths containing "/_" are not imported.
  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
