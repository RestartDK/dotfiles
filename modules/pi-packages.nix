let
  piPackageNames = import ../packages/pi-package-names.nix;
in
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      packages =
        lib.genAttrs piPackageNames (name: pkgs.callPackage (../packages + "/${name}/package.nix") { })
        // {
          pi-package-updater = pkgs.writeShellApplication {
            name = "update-pi-packages";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.gnutar
              pkgs.jq
              pkgs.nix-update
              pkgs.nodejs
            ];
            text = ''
              packages=(${
                lib.escapeShellArgs (
                  builtins.filter (name: !(config.packages.${name}.isLocalPiPackage or false)) piPackageNames
                )
              })
              backup_dir="$(mktemp -d)"

              restore() {
                trap - ERR INT TERM
                for package in "''${packages[@]}"; do
                  cp "$backup_dir/$package/package.nix" "packages/$package/package.nix"
                  cp "$backup_dir/$package/package-lock.json" "packages/$package/package-lock.json"
                done
                rm -rf "$backup_dir"
              }

              restore_on_error() {
                local status=$?
                restore
                exit "$status"
              }

              restore_on_signal() {
                restore
                exit 1
              }

              for package in "''${packages[@]}"; do
                mkdir -p "$backup_dir/$package"
                cp "packages/$package/package.nix" "$backup_dir/$package/package.nix"
                cp "packages/$package/package-lock.json" "$backup_dir/$package/package-lock.json"
              done

              trap restore_on_error ERR
              trap restore_on_signal INT TERM

              for package in "''${packages[@]}"; do
                package_file="packages/$package/package.nix"
                nix-update "$package" \
                  --flake \
                  --src-only \
                  --override-filename "$package_file"

                version="$(nix eval --raw ".#$package.version")"
                package_work="$backup_dir/work/$package"
                mkdir -p "$package_work"
                archive="$(npm pack "$package@$version" --silent --pack-destination "$package_work")"
                tar -xzf "$package_work/$archive" -C "$package_work"
                jq 'del(.devDependencies)' "$package_work/package/package.json" > "$package_work/package/package.json.tmp"
                mv "$package_work/package/package.json.tmp" "$package_work/package/package.json"
                (
                  cd "$package_work/package"
                  npm install \
                    --package-lock-only \
                    --ignore-scripts \
                    --legacy-peer-deps \
                    --no-audit \
                    --no-fund
                )
                cp "$package_work/package/package-lock.json" "packages/$package/package-lock.json"

                nix-update "$package" \
                  --flake \
                  --version=skip \
                  --no-src \
                  --build \
                  --override-filename "$package_file"
              done

              trap - ERR INT TERM
              rm -rf "$backup_dir"
            '';
          };
        };

      apps.update-pi-packages = {
        type = "app";
        program = "${config.packages.pi-package-updater}/bin/update-pi-packages";
      };

      checks.pi-vim =
        pkgs.runCommand "pi-vim-tests"
          {
            nativeBuildInputs = [ pkgs.bun ];
          }
          ''
            export HOME=$TMPDIR
            bun test ${../config/pi/agent/extensions/pi-vim} ${../config/pi/agent/extensions/pi-ultrafast}
            touch $out
          '';
    };
}
