# The packages this flake contributes to Home Manager, as one typed option.
#
# flake.nix applies this file to its own `self` and `inputs`, so the set travels
# with every Home Manager configuration that imports it, including consumers of
# homeManagerModules.default that run with useGlobalPkgs and cannot take an
# overlay. Modules read `config.my.packages.<name>`; a consumer replaces one
# package by setting that attribute.
{ self, inputs }:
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
}
