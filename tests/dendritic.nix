{ pkgs, lint }:
pkgs.runCommand "dendritic" { nativeBuildInputs = [ lint ]; } ''
  mkdir -p modules/{hosts/_shared,theme/_palettes,hosts/srv-hatchi/nested}
  reject() {
    local file=modules/$1
    printf '%s\n' "$2" > "$file"
    if dendritic modules "$file" >log 2>&1 || ! grep -Fq "$3" log; then
      echo "Expected $3 for $file: $2" >&2
      cat log >&2
      exit 1
    fi
    rm "$file"
  }
  for file in _helper.nix hosts/_shared/runtime.nix theme/_palettes/new.nix; do
    reject "$file" '{}' 'import-tree skips'
  done
  for body in 'x = import ./bad.nix;' 'imports = [ ./bad ];' 'x = builtins.import (./bad);' \
    'imports = [ ../modules/bad.nix ];' 'x = "''${import ./bad.nix}";' 'x = ./bad.nix;' \
    'x."modules" = [ ./bad ];'; do
    reject feature.nix "{ $body }" 'module option'
  done
  for body in 'inherit specialArgs;' 'inherit (args) extraSpecialArgs;' \
    'home."extraSpecialArgs".x = x;' 'specialArgs = {};' 'extraSpecialArgs.network = other;'; do
    reject home-manager.nix "{ $body }" 'specialArgs'
  done
  reject other.nix '{ extraSpecialArgs.network = private; }' 'specialArgs'
  reject theme/_palettes/tokyo-day.nix '{ x = ./bad.nix; }' 'module option'
  reject hosts/srv-hatchi/recovery.nix \
    '{ x = builtins.readFile ../srv-geisha/backup/check.sh; }' 'cross-host assets'
  reject hosts/srv-hatchi/nested/test.nix \
    '{ x = ../../../hosts/srv-hatchi-2/assets; }' 'cross-host assets'
  reject hosts/srv-hatchi/nested/test.nix \
    '{ x = "''${../../srv-geisha/check.jq}"; }' 'cross-host assets'
  cat > modules/hosts/srv-hatchi/nested/test.nix <<'NIX'
  { config, ... }: {
    shared = ../../../server/backup/backup.sh;
    own = ../geisha-recovery/verify.sh;
    same = ../../srv-hatchi/other;
    external = ../../../../tests/srv-geisha/receiver.nix;
    library = config.server.geishaInventoryCheck;
    example = "builtins.readFile ../../srv-geisha/check.sh";
  }
  NIX
  for source in 'pkgs: [ pkgs.jq ]' '{ lib }: name: {}' 'let x = 1; in x' \
    '{ pkgs, ... }: { services.openssh.enable = true; }' 'let x = {}; in [ x ]'; do
    reject feature.nix "$source" 'top-level module'
  done
  reject feature.nix '{ x = ; }' 'feature.nix:1:'
  reject feature.nix '{ x = 1; ' 'feature.nix:2:'

  echo '_: { flake.modules.nixos.example = {}; }' > modules/one.nix
  echo 'let x = 1; in (_: rec { inherit x; })' > modules/two.nix
  cat > modules/feature.nix <<'NIX'
  { config, ... }: let other = config.flake.modules.nixos.other; in {
    # import ./ignored.nix
    flake.modules.nixos.example = {
      imports = [ other ];
      script = "extraSpecialArgs = import ./ignored.nix";
    };
    perSystem = { pkgs, ... }: { checks.example = import ../tests/example.nix { inherit pkgs; }; };
  }
  NIX
  dendritic modules
  dendritic ${../modules}
  touch "$out"
''
