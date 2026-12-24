{ self, ... }:
{
  flake.modules.nixos.nixarchy-apply =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Upstream installs its command at low priority. Keep its menu protocol,
      # lock, snapshots, preview, detached unit, logs and home ownership checks.
      upstream = lib.findFirst (
        p: p.name == "nixarchy-apply"
      ) (throw "Nixarchy no longer provides nixarchy-apply") config.environment.systemPackages;
      traitor = self.packages.${pkgs.stdenv.hostPlatform.system}.traitor;
      templates = pkgs.linkFarm "nixarchy-selection-templates" (
        map
          (part: {
            name = "${part}-template.nix";
            path = config.environment.etc."nixarchy/${part}-template.nix".source;
          })
          [
            "apps"
            "services"
            "advanced"
            "home"
          ]
      );
      apply = pkgs.runCommand "traitor-nixarchy-apply" { nativeBuildInputs = [ pkgs.patch ]; } ''
        mkdir -p "$out/bin"
        patch --fuzz=0 -o apply ${upstream}/bin/nixarchy-apply ${./nixarchy-apply.patch}
        substitute apply "$out/bin/nixarchy-apply" \
          --replace-fail '@publish@' '${pkgs.python3}/bin/python3 ${./publish-selection.py} ${templates}' \
          --replace-fail '@traitor@' '${traitor}/bin/traitor'
        chmod +x "$out/bin/nixarchy-apply"
        bash -n "$out/bin/nixarchy-apply"
      '';
    in
    {
      environment.systemPackages = [ apply ];
    };

  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      desktop = self.nixosConfigurations.srv-nana.config;
      command =
        name:
        lib.findFirst (p: p.name == name) (throw "Missing ${name}") desktop.environment.systemPackages;
    in
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        desktop-apply =
          pkgs.runCommand "desktop-apply-tests"
            {
              nativeBuildInputs = [
                pkgs.git
                pkgs.bash
                pkgs.gnugrep
                pkgs.diffutils
                pkgs.coreutils
              ];
            }
            ''
              bash ${../../tests/desktop-shortcuts.sh} ${../..}
              mkdir templates
              ${lib.concatMapStringsSep "\n"
                (part: ''
                  cp ${desktop.environment.etc."nixarchy/${part}-template.nix".source} templates/${part}-template.nix
                '')
                [
                  "apps"
                  "services"
                  "advanced"
                  "home"
                ]
              }
              bash ${../../tests/desktop-apply.sh} ${command "traitor-nixarchy-apply"}/bin/nixarchy-apply \
                ${./nixarchy-seed.sh} "$PWD/templates"
              touch $out
            '';
      };
    };
}
