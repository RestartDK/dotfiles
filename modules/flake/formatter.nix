{ inputs, self, ... }:
let
  treefmtModule =
    { lib, pkgs, ... }:

    let
      oxlintIncludes = [
        "packages/pi-artifacts/src/*.ts"
        "config/opencode/plugins/*.js"
        "config/omp/agent/extensions/*.ts"
        "config/pi/agent/extensions/*.ts"
        "config/pi/agent/extensions/**/*.mjs"
        "config/pi/agent/extensions/**/*.ts"
      ];
      oxfmtIncludes = oxlintIncludes ++ [
        "packages/pi-artifacts/package.json"
        "packages/pi-artifacts/tsconfig.json"
        ".oxfmtrc.json"
        ".oxlintrc.json"
        "config/opencode/package.json"
        "config/pi/agent/extensions/*/package.json"
      ];
      statixCheck = pkgs.writeShellScriptBin "statix-check" ''
        for file in "$@"; do
          ${lib.getExe pkgs.statix} check --config statix.toml "$file"
        done
      '';
    in
    {
      projectRootFile = "flake.nix";

      programs = {
        actionlint.enable = pkgs.stdenv.hostPlatform.isLinux;
        deadnix.enable = true;
        nixfmt.enable = true;
        oxfmt = {
          enable = true;
          includes = oxfmtIncludes;
        };
        shellcheck = {
          enable = true;
          includes = [
            "*.sh"
            "bin/fleet"
            "bin/traitor"
            "bin/repo-*"
          ];
        };
        shfmt = {
          enable = true;
          includes = [
            "*.sh"
            "bin/fleet"
            "bin/traitor"
            "bin/repo-*"
          ];
        };
        rustfmt = {
          enable = true;
          edition = "2021";
        };
        stylua.enable = true;
        taplo.enable = true;
      };

      # Preserve Nixarchy's generated markers and byte-for-byte menu comparisons.
      settings.global.excludes = [
        "hosts/*/nixarchy-apps.nix"
        "hosts/*/nixarchy/*.nix"
      ];

      settings.formatter = {
        deadnix.priority = 1;
        statix = {
          command = lib.getExe statixCheck;
          includes = [ "*.nix" ];
          priority = 2;
        };
        nixfmt.priority = 3;

        shfmt.priority = 1;
        shellcheck.priority = 2;

        oxfmt.priority = 1;
        oxlint = {
          command = lib.getExe pkgs.oxlint;
          includes = oxlintIncludes;
          priority = 2;
        };
      };
    };
in
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      system,
      ...
    }:
    let
      treefmtEval = inputs.treefmt-nix.lib.evalModule pkgs {
        imports = [ treefmtModule ];
        settings.formatter.dendritic = {
          command = "${config.packages.dendritic}/bin/dendritic";
          options = [ "modules" ];
          includes = [
            "modules/*.nix"
            "modules/**/*.nix"
          ];
          priority = 4;
        };
      };
      treefmt = treefmtEval.config.build.wrapper;
      lefthookEval = inputs.lefthook-nix.lib.${system}.run {
        src = self;
        config = {
          pre-commit.commands = {
            geisha-secret-policy.run = "${lib.getExe config.packages.geisha-secrets} check --staged";
            treefmt.run = "${lib.getExe treefmt} --fail-on-change --no-cache {staged_files}";
          };
        };
      };
    in
    {
      formatter = treefmt;

      checks.quality = treefmtEval.config.build.check self;

      devShells.default = pkgs.mkShell {
        inherit (lefthookEval) shellHook;
        packages = [
          treefmt
          config.packages.geisha-secrets
          pkgs.age
          pkgs.sops
        ];
        LEFTHOOK_BIN = toString (
          pkgs.writeShellScript "lefthook-dumb-term" ''
            exec env TERM=dumb ${lib.getExe pkgs.lefthook} "$@"
          ''
        );
      };
    };
}
