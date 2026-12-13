{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

# Helium on Linux. It is not in nixpkgs (NixOS/nixpkgs#498572 is open), so the
# package wraps the official AppImage in packages/helium. The Macs install the
# helium-browser Homebrew cask instead.
let
  cfg = config.my.helium;
in
{
  options.my.helium = {
    enable = lib.mkEnableOption "the Helium browser";

    defaultBrowser = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open web pages and links in Helium.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.helium ];

    xdg.mime.defaultApplications = lib.mkIf cfg.defaultBrowser (
      lib.genAttrs [
        "text/html"
        "x-scheme-handler/http"
        "x-scheme-handler/https"
      ] (_: "helium.desktop")
    );
  };
}
