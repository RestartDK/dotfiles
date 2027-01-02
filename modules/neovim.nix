{ config, inputs, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  perSystem =
    { system, ... }:
    {
      packages = {
        inherit (inputs.neovim-nixpkgs.legacyPackages.${system}) neovim;
        neorex = inputs.neorex.packages.${system}.default;
      };
    };

  flake.modules.homeManager.neovim =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.my.packages) neorex;
      inherit (config.my.packages.neovim) unwrapped;
      neovim = config.programs.neovim.finalPackage;
      editor = pkgs.writeShellScriptBin "v" ''
        if [[ -t 0 && -n ''${REX_BLOCK:-} && -z ''${NVIM:-} ]] && command -v rex >/dev/null; then
          export PATH="${lib.makeBinPath [ neovim ]}:$PATH"
          exec ${lib.getExe neorex} "$@"
        fi
        exec ${lib.getExe neovim} "$@"
      '';

      ts =
        inputs.neovim-nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.vimPlugins.nvim-treesitter;
      languages = [
        "bash"
        "cpp"
        "css"
        "dockerfile"
        "gitignore"
        "go"
        "html"
        "javascript"
        "json"
        "nix"
        "python"
        "rust"
        "sql"
        "toml"
        "tsx"
        "typescript"
        "vue"
        "yaml"
      ];
      queries = builtins.genericClosure {
        startSet = map (key: { inherit key; }) languages;
        operator = item: map (key: { inherit key; }) ts.queries.${item.key}.requires;
      };
    in
    {
      imports = [ homeManager.retire-checkout-links ];

      home.packages = [
        neorex
        editor
      ];

      programs.neovim = {
        enable = true;
        package =
          if pkgs.stdenv.hostPlatform.isLinux && lib.versionOlder pkgs.neovim-unwrapped.version "0.13" then
            pkgs.symlinkJoin {
              inherit (unwrapped) pname version meta;
              paths = [ unwrapped ];
              passthru.lua = unwrapped.lua;
              postBuild = ''
                cd "$out/share/applications"
                mv org.neovim.nvim.desktop nvim.desktop
              '';
            }
          else
            unwrapped;

        withNodeJs = false;
        withPython3 = false;
        withRuby = false;
        initLua = builtins.readFile ../config/nvim/init.lua;

        extraPackages = with pkgs; [
          clang-tools
          emmet-ls
          gopls
          lua-language-server
          nixd
          pyright
          rust-analyzer
          tailwindcss-language-server
          typescript-language-server
          vscode-langservers-extracted
          vue-language-server
          yaml-language-server

          black
          djlint
          nixfmt
          oxfmt
          oxlint
          python3Packages.flake8
          python3Packages.isort
          rustfmt
          shellcheck
          shfmt
          stylua
          taplo
        ];

        extraWrapperArgs = [
          "--set"
          "NVIM_TSSERVER"
          "${pkgs.typescript_5}/lib/node_modules/typescript/lib/tsserver.js"
          "--set"
          "NVIM_VUE_TS_PLUGIN"
          "${pkgs.vue-language-server}/lib/language-tools/packages/language-server"
        ];
      };

      xdg.configFile = lib.mkMerge (
        [
          {
            "nvim/lua" = {
              source = ../config/nvim/lua;
              recursive = true;
            };
            "rex/neorex.lua".source = "${neorex}/share/neorex/runtime/rex/neorex.lua";
          }
        ]
        ++ map (lang: {
          "nvim/parser/${lang}.so".source = "${ts.builtGrammars.${lang}}/parser";
        }) languages
        ++ map (item: {
          "nvim/queries/${item.key}" = {
            source = "${ts.src}/runtime/queries/${item.key}";
            recursive = true;
          };
        }) queries
      );
    };
}
