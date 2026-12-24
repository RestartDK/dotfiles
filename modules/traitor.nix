{ self, ... }:
{
  # Keep the upstream apply command, including detached runs, prompts and logs.
  # Only this command gets the extra checks and the traitor switch backend.
  flake.modules.nixos.nixarchy =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      traitor = self.packages.${pkgs.stdenv.hostPlatform.system}.traitor;
      switch = pkgs.writeShellApplication {
        name = "nh";
        runtimeInputs = [ pkgs.nh ];
        text = ''
          [[ $1 == os && $2 == switch ]] || exec nh "$@"
          FLAKE_DIR="''${!#}"
          FLAKE_HOST=$(uname -n)
          export FLAKE_DIR FLAKE_HOST NIXARCHY_FLAKE="$FLAKE_DIR"
          # Upstream warns but continues when git add fails. Never switch an
          # incomplete selection or silently fall back to a different flake.
          cd "$FLAKE_DIR/hosts/$FLAKE_HOST"
          git ls-files --error-unmatch nixarchy-apps.nix nixarchy/apps.nix >/dev/null
          git diff --quiet -- nixarchy nixarchy-apps.nix
          [[ -z $(git ls-files --others -- nixarchy) ]]
          exec ${traitor}/bin/traitor re
        '';
      };
      guard =
        inputs:
        pkgs.writeShellApplication {
          name = "nixarchy-branch-guard";
          runtimeInputs = [ pkgs.gawk ] ++ inputs;
          text = ''
            nixarchy-branch-guard "$@"
            ${builtins.readFile ./traitor-menu-guard.sh}
          '';
        };
      inherit (config.my.host) hostName userName;
      inherit (config.programs.nixarchy) flake;
      selections = ../hosts/${hostName}/nixarchy;
    in
    {
      nixpkgs.overlays = [
        (_: prev: {
          writeShellApplication =
            args:
            prev.writeShellApplication (
              args
              // lib.optionalAttrs (args.name == "nixarchy-apply") {
                runtimeInputs = [
                  (guard args.runtimeInputs)
                  switch
                ]
                ++ args.runtimeInputs;
              }
            );
        })
      ];

      # Seed writable files before Nixarchy installs its empty catalogue. Never
      # overwrite queued picks. Reuse the same record as the package panel.
      home-manager.users.${userName} = lib.mkIf (builtins.pathExists selections) (
        { config, lib, ... }:
        {
          home.activation.traitorMenu = lib.hm.dag.entryBetween [ "nixarchySeed" ] [ "writeBoundary" ] ''
            run ${
              pkgs.writeShellApplication {
                name = "traitor-menu-seed";
                runtimeInputs = [
                  pkgs.util-linux
                  pkgs.diffutils
                ];
                text = builtins.readFile ./traitor-menu-seed.sh;
              }
            }/bin/traitor-menu-seed ${selections} \
              ${lib.escapeShellArg "${flake}/hosts/${hostName}/nixarchy"} \
              ${lib.escapeShellArg "${config.xdg.configHome}/nixarchy"} \
              ${lib.escapeShellArg "${config.xdg.stateHome}/nixarchy/applied"}
          '';
        }
      );
    };

  flake.modules.homeManager.traitor =
    { config, ... }:
    {
      home.packages = [ config.my.packages.traitor ];
    };

  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      packages = {
        traitor = pkgs.stdenvNoCC.mkDerivation {
          pname = "traitor";
          version = "0.1.0";
          src = ../bin;
          dontConfigure = true;
          dontBuild = true;
          installPhase = ''
            mkdir -p $out/bin
            cp traitor $out/bin/traitor
            chmod +x $out/bin/traitor
          '';
        };
        default = config.packages.traitor;
      };

      apps = {
        traitor = {
          type = "app";
          program = "${config.packages.traitor}/bin/traitor";
        };
        default = config.apps.traitor;
      };

      checks = {
        ${if pkgs.stdenv.hostPlatform.system == "x86_64-linux" then "traitor-menu" else null} =
          let
            desktop = self.nixosConfigurations.srv-nana.config;
            apply = lib.findFirst (
              p: p.name == "nixarchy-apply"
            ) (throw "Missing nixarchy-apply") desktop.environment.systemPackages;
          in
          pkgs.runCommand "traitor-menu-tests"
            {
              nativeBuildInputs = [
                pkgs.git
                pkgs.bash
                pkgs.util-linux
              ];
            }
            ''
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
              export NIXARCHY_TEMPLATES="$PWD/templates"
              bash ${../tests/traitor-menu.sh} ${apply}/bin/nixarchy-apply ${./traitor-menu-seed.sh}
              touch "$out"
            '';
        traitor-flake-tools =
          pkgs.runCommand "traitor-flake-tools"
            {
              nativeBuildInputs = [
                config.packages.deploy-rs
                config.packages.home-manager
              ];
            }
            ''
              deploy --version
              home-manager --version
              touch $out
            '';
        traitor-sync =
          pkgs.runCommand "traitor-sync-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.git
              ]
              ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                pkgs.util-linux
              ];
            }
            ''
              TRAITOR=${../bin/traitor} bash ${../tests/traitor-sync.sh}
              touch $out
            '';
      };
    };
}
