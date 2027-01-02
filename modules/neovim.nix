{ config, inputs, ... }:
let
  inherit (config.flake.modules) homeManager;
  settings =
    pkgs:
    let
      editorPkgs = inputs.neovim-nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      ts = editorPkgs.vimPlugins.nvim-treesitter;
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
        "lua"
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
      runtime = pkgs.linkFarm "nvim-runtime" (
        [
          {
            name = "lua";
            path = ../config/nvim/lua;
          }
        ]
        ++ map (lang: {
          name = "parser/${lang}.so";
          path = "${ts.builtGrammars.${lang}}/parser";
        }) languages
        ++ map (item: {
          name = "queries/${item.key}";
          path = "${ts.src}/runtime/queries/${item.key}";
        }) queries
      );
    in
    {
      package = editorPkgs.neovim-unwrapped;
      initLua = ''
        vim.opt.runtimepath:prepend("${runtime}")
        ${builtins.readFile ../config/nvim/init.lua}
      '';
      extraPackages = with pkgs; [
        git
        ripgrep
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
  editor =
    pkgs: nvim: neorex:
    pkgs.writeShellScriptBin "v" ''
      if [[ -t 0 && -n ''${REX_BLOCK:-} && -z ''${NVIM:-} ]] && command -v rex >/dev/null; then
        export PATH="${pkgs.lib.makeBinPath [ nvim ]}:$PATH"
        exec ${pkgs.lib.getExe neorex} "$@"
      fi
      exec ${pkgs.lib.getExe nvim} "$@"
    '';
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      cfg = settings pkgs;
      neorex = inputs.neorex.packages.${system}.default;
      nvim = inputs.neovim-nixpkgs.legacyPackages.${system}.wrapNeovimUnstable cfg.package {
        luaRcContent = cfg.initLua;
        wrapperArgs = cfg.extraWrapperArgs ++ [
          "--suffix"
          "PATH"
          ":"
          (pkgs.lib.makeBinPath cfg.extraPackages)
        ];
      };
    in
    {
      packages = {
        inherit neorex;
        neovim = pkgs.symlinkJoin {
          inherit (nvim) pname version meta;
          paths = [
            nvim
            (editor pkgs nvim neorex)
          ];
        };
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
      cfg = settings pkgs;
      inherit (config.my.packages) neorex;
    in
    {
      imports = [
        homeManager.packages
        homeManager.retire-checkout-links
      ];
      programs.neovim = cfg // {
        enable = true;
        withNodeJs = false;
        withPython3 = false;
        withRuby = false;
        package =
          if pkgs.stdenv.hostPlatform.isLinux && lib.versionOlder pkgs.neovim-unwrapped.version "0.13" then
            pkgs.symlinkJoin {
              inherit (cfg.package) pname version meta;
              paths = [ cfg.package ];
              passthru.lua = cfg.package.lua;
              postBuild = ''
                cd "$out/share/applications"
                mv org.neovim.nvim.desktop nvim.desktop
              '';
            }
          else
            cfg.package;
      };
      home.packages = [
        (editor pkgs config.programs.neovim.finalPackage neorex)
        neorex
      ];
      xdg.configFile."rex/neorex.lua".source = "${neorex}/share/neorex/runtime/rex/neorex.lua";
    };
}
