{
  config,
  flake-parts-lib,
  inputs,
  lib,
  self,
  ...
}:
let
  # Only these package definitions need machine inputs. Keep each lookup lazy:
  # dev and Home Manager also enumerate packages on the same system.
  personal = config.partitions.personal.extraInputs;
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption {
    options.localPackages = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.package;
      default = { };
      description = "Packages maintained in this checkout, excluding upstream re-exports.";
    };
  };

  config.perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    {
      localPackages = {
        omarchy-bar = pkgs.callPackage ../packages/omarchy-bar {
          inherit (personal.nixarchy.inputs) omarchy;
        };
        repo-exec = pkgs.callPackage ../packages/repo-exec { };
        agent-desktop = pkgs.callPackage ../packages/agent-desktop { };
        dokploy = pkgs.callPackage ../packages/dokploy/package.nix { };
        opencode = pkgs.callPackage ../packages/opencode {
          opencode2 = inputs.llm-agents.packages.${system}.opencode2;
        };
        pi-roam = pkgs.callPackage ../packages/pi-roam/package.nix { };
        helium = pkgs.callPackage ../packages/helium/package.nix { };
        python-wasi = pkgs.callPackage ../packages/python-wasi/package.nix { };
      };

      packages =
        lib.filterAttrs (_: lib.meta.availableOn pkgs.stdenv.hostPlatform) config.localPackages
        // {
          deploy-rs = personal.deploy-rs.packages.${system}.default;
          home-manager = inputs.home-manager.packages.${system}.default;
          nixos-anywhere = personal.nixos-anywhere.packages.${system}.default;
          opnix = personal.opnix.packages.${system}.default;
          omp = inputs.llm-agents.packages.${system}.omp;
          pi = inputs.llm-agents.packages.${system}.pi;
        }
        // lib.optionalAttrs (system == "x86_64-linux") {
          hermes-agent = personal.hermes-agent.packages.${system}.minimal;
        };

      apps = {
        deploy-rs = {
          type = "app";
          program = lib.getExe config.packages.deploy-rs;
        };
        home-manager = {
          type = "app";
          program = lib.getExe config.packages.home-manager;
        };
      };

      checks.repo-exec = config.packages.repo-exec;

      devShells.repo-exec = pkgs.mkShell {
        packages = [
          pkgs.cargo
          pkgs.rustc
          pkgs.rustfmt
          pkgs.clippy
        ];
      };
    };

  # The packages this flake contributes to Home Manager, as one typed option.
  #
  # The set travels with every Home Manager configuration that imports it,
  # including consumers of homeManagerModules.dev that run with
  # useGlobalPkgs and cannot take an overlay. Modules read
  # `config.my.packages.<name>`; a consumer replaces one package by setting that
  # attribute.
  config.flake.modules.homeManager.packages =
    { lib, pkgs, ... }:
    let
      system = pkgs.stdenv.hostPlatform.system;
      llmAgents = inputs.llm-agents.packages.${system};
    in
    {
      options.my.packages = lib.mkOption {
        type = lib.types.lazyAttrsOf lib.types.package;
        description = "Packages built by this flake or taken from its inputs.";
      };

      config.my.packages = lib.mapAttrs (_: lib.mkDefault) (
        self.packages.${system}
        // {
          inherit (llmAgents)
            agent-browser
            claude-code
            codex
            herdr
            tuicr
            ;
          # llm-agents pins an unstable nixpkgs; its Ghostty is newer than the stable release's.
          ghostty = inputs.llm-agents.inputs.nixpkgs.legacyPackages.${system}.ghostty;
        }
      );
    };
}
