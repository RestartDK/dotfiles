{
  flake.modules.nixos.srv-geisha =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.geisha.excalidraw;
      rt = import ../_apps/runtime.nix { inherit lib pkgs; };
      # The last layer in this exact upstream manifest contains the entire webroot.
      # Extract assets only. No nginx, image load or container at runtime.
      archive = pkgs.dockerTools.pullImage {
        imageName = "docker.io/excalidraw/excalidraw";
        imageDigest = "sha256:4542f30bea392b833822d0e7db4fa2220e6706ca962c082add2665159fa91758";
        finalImageTag = "geisha";
        hash = "sha256-zXBx2eCfdNe9RnAr1VHiR8+Bqup/uHqPFhOBeQ/cnnM=";
      };
      site = pkgs.runCommand "excalidraw-static" { nativeBuildInputs = [ pkgs.jq ]; } ''
        set -o pipefail
        layer=$(tar -xOf ${archive} manifest.json | jq -er '.[0].Layers[-1]')
        mkdir -p "$out"
        tar -xOf ${archive} "$layer" | tar -xf - -C "$out" --strip-components=4 usr/share/nginx/html
        test -s "$out/index.html"
        test -d "$out/assets"
      '';
    in
    {
      options.geisha.excalidraw = {
        enable = lib.mkEnableOption "excalidraw on Geisha";

      };
      config = lib.mkIf cfg.enable {
        geisha.sites."excalidraw.danielkumlin.com" = {
          visibility = lib.mkDefault "public";
          extraConfig = rt.spa site;
        };
      };
    };
}
