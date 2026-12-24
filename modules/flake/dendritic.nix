{
  config,
  inputs,
  lib,
  ...
}:
let
  # Relative to modules/. Never exempt a directory or skip scanning its contents.
  exceptions = [
    "hosts/dkumlin-framework/_hardware-configuration.nix"
    "hosts/srv-nana/_hardware-configuration.nix"
    "hosts/srv-hatchi/_hardware-configuration.nix"
    "hosts/srv-hatchi/_physical-platform.nix"
    "hosts/srv-hatchi/_disk-layout.nix"
    "shell/_starship-settings.nix"
    "theme/_palettes/catppuccin-latte.nix"
    "theme/_palettes/catppuccin-mocha.nix"
    "theme/_palettes/tokyo-day.nix"
    "theme/_palettes/tokyo-dark.nix"
    "auto-upgrade/_script.nix"
    "deploy/_vps/flake.nix"
  ];
  relative = file: lib.removePrefix "${toString ../.}/" (toString file);
  discovered = map relative (inputs.import-tree.leaves ../.);
  expected = lib.filter (file: lib.hasSuffix ".nix" file && !(lib.elem file exceptions)) (
    map relative (lib.filesystem.listFilesRecursive ../.)
  );
  classes = [
    "nixos"
    "darwin"
    "homeManager"
    "generic"
  ];
  checkModules = lib.mapAttrsToList (
    class: modules:
    assert lib.assertMsg (lib.elem class classes) "Unknown flake.modules class: ${class}";
    lib.mapAttrsToList (
      name: module:
      lib.assertMsg (
        lib.isFunction module && module ? key
      ) "Unkeyed module: flake.modules.${class}.${name}"
    ) modules
  ) config.flake.modules;

  kinds = names: { any = map (kind: { inherit kind; }) names; };
  # Follow only the returned expression, never let bindings or function defaults.
  wrappers = kinds [
    "let_expression"
    "parenthesized_expression"
  ];
  body = {
    stopBy.not = wrappers;
    any = [
      { kind = "attrset_expression"; }
      { kind = "rec_attrset_expression"; }
    ];
    not.has = {
      kind = "binding_set";
      has = {
        kind = "binding";
        has = {
          kind = "attrpath";
          regex = ''^"?(services|programs|systemd|home|environment|boot)"?(\s*\.|$)'';
        };
      };
    };
  };
  rules = {
    shape = {
      message = "expected a top-level module, not a standalone helper";
      rule = {
        kind = "source_code";
        not.any = [
          { has = body; }
          {
            has = {
              kind = "function_expression";
              stopBy.not = wrappers;
              has = body;
            };
          }
        ];
      };
    };
    bridge = {
      message = "pass configuration through module options, not specialArgs";
      rule =
        kinds [
          "binding"
          "inherit"
          "inherit_from"
        ]
        // {
          has =
            kinds [
              "attrpath"
              "inherited_attrs"
            ]
            // {
              has.regex = ''^"?(extraSpecialArgs|specialArgs)"?$'';
            };
        };
    };
    asset = {
      message = "share cross-host assets through a module option";
      rule = {
        kind = "path_expression";
        regex = ''(^|/)\.\./'';
      };
    };
    path = {
      message = "use a module option instead of a local module path";
      rule = {
        kind = "path_expression";
        any = [
          { regex = ''\.nix$''; }
          {
            inside = {
              kind = "apply_expression";
              stopBy.not.kind = "parenthesized_expression";
              has = {
                field = "function";
                regex = ''^(builtins\.)?import$'';
              };
            };
          }
          {
            inside = {
              kind = "binding";
              stopBy.kind = "binding";
              has = {
                kind = "attrpath";
                regex = ''(^|\.)\s*"?(imports|modules)"?$'';
              };
            };
          }
        ];
      };
    };
  };
in
{
  perSystem =
    { pkgs, ... }:
    let
      configFile = pkgs.writeText "dendritic.yml" (
        lib.concatStringsSep "\n---\n" (
          lib.mapAttrsToList (
            id: rule:
            builtins.toJSON (
              rule
              // {
                inherit id;
                language = "Nix";
                severity = "info";
              }
            )
          ) rules
        )
      );
      lint = pkgs.writeShellApplication {
        name = "dendritic";
        runtimeInputs = [
          pkgs.ast-grep
          pkgs.coreutils
          pkgs.jq
          pkgs.nixfmt
        ];
        text = ''
          root=''${1:-modules}
          if (( $# )); then shift; fi
          if (( $# )); then
            mapfile -d "" -t files < <(realpath -zms --relative-to="$root" -- "$@")
          fi
          cd "$root"
          if (( ! $# )); then
            shopt -s globstar nullglob dotglob
            files=(**/*.nix)
          fi
          (( ''${#files[@]} )) || exit 0
          exception() {
            case "$1" in
              ${lib.concatMapStringsSep "|" lib.escapeShellArg exceptions}) return 0 ;;
              *) return 1 ;;
            esac
          }
          # A previously built treefmt wrapper also sees new, untracked files.
          for file in "''${files[@]}"; do
            if [[ /$file == */_* ]] && ! exception "$file"; then
              echo "$file:1: import-tree skips this path; make it a feature module" >&2
              exit 1
            fi
          done
          # Tree-sitter recovers from missing tokens. Accept unformatted but valid input.
          if ! nixfmt -cq "''${files[@]}"; then
            for file in "''${files[@]}"; do
              nixfmt --filename="$file" - < "$file" > /dev/null
            done
          fi
          ast-grep scan --inline-rules "$(cat ${configFile})" --json=stream -- "''${files[@]}" |
            jq --raw-output0 '.file, (.range.start.line+1|tostring), .ruleId, .text, .message' |
            (
              failed=0
              while IFS= read -r -d "" file && IFS= read -r -d "" line && IFS= read -r -d "" rule &&
                    IFS= read -r -d "" text && IFS= read -r -d "" message; do
                case "$rule" in
                  shape) if exception "$file"; then continue; fi ;;
                  bridge)
                    case "$file:$text" in
                      'home-manager.nix:extraSpecialArgs.network = private;'|\
                      'hosts/srv-hatchi/foundation.nix:extraSpecialArgs = { inherit network; };') continue ;;
                    esac ;;
                  asset)
                    [[ $file == hosts/*/* && $text != /* ]] || continue
                    target=$(realpath -ms --relative-to=/modules "/modules/''${file%/*}/$text")
                    [[ $target == hosts/* ]] || continue
                    host=''${file#hosts/}
                    target=''${target#hosts/}
                    if [[ ''${target%%/*} == "''${host%%/*}" ]]; then continue; fi ;;
                  path)
                    target=$(realpath -ms --relative-to=/modules "/modules/$(dirname "$file")/$text")
                    if [[ $target == .. || $target == ../* || $text == /* ]] || exception "$target"; then continue; fi ;;
                esac
                echo "$file:$line: $message" >&2
                failed=1
              done
              exit "$failed"
            )
        '';
      };
    in
    {
      packages.dendritic = lint;
      checks.dendritic =
        assert lib.assertMsg (expected == discovered)
          "import-tree discovery differs from modules/: ${builtins.toJSON (lib.lists.subtractLists discovered expected)}";
        assert builtins.deepSeq checkModules true;
        import ../../tests/dendritic.nix { inherit pkgs lint; };
    };
}
