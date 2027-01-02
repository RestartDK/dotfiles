{
  description = "Daniel's Nix-native cross-device configuration";

  inputs = {
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    import-tree.url = "github:vic/import-tree";

    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix";

    neovim-nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    neorex = {
      url = "github:alexrlocke/neorex/v0.3.4";
      inputs.nixpkgs.follows = "neovim-nixpkgs";
    };

  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
