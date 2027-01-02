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
      inherit (config.my.packages) neovim neorex;
      # NeoRex starts nvim by name. Keep nvim itself usable by scripts and nested terminals.
      editor = pkgs.writeShellScriptBin "v" ''
        if [[ -t 0 && -n ''${REX_BLOCK:-} && -z ''${NVIM:-} ]] && command -v rex >/dev/null; then
          export PATH="${lib.makeBinPath [ neovim ]}:$PATH"
          exec ${lib.getExe neorex} "$@"
        fi
        exec ${lib.getExe neovim} "$@"
      '';

      # Use nixpkgs' matched parser/query revisions, never the plugin's Lua runtime.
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

      home.packages = with pkgs; [
        neovim
        neorex
        editor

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
        shellcheck
        shfmt
        stylua
        taplo
      ];

      home.sessionVariables = {
        NVIM_TSSERVER = "${pkgs.typescript_5}/lib/node_modules/typescript/lib/tsserver.js";
        NVIM_VUE_TS_PLUGIN = "${pkgs.vue-language-server}/lib/language-tools/packages/language-server";
      };

      xdg.configFile."nvim" = {
        source = pkgs.runCommandLocal "nvim-config" { } ''
          mkdir -p "$out/parser" "$out/queries"
          cp -r ${../config/nvim}/. "$out/"
          ${lib.concatMapStringsSep "\n" (lang: ''
            ln -s ${ts.builtGrammars.${lang}}/parser "$out/parser/${lang}.so"
          '') languages}
          ${lib.concatMapStringsSep "\n" (item: ''
            cp -r ${ts.src}/runtime/queries/${item.key} "$out/queries/"
          '') queries}
        '';
        recursive = true;
        force = true;
      };

      # Load the same prompt action as the installed frontend, not a mutable copy.
      xdg.configFile."rex/neorex.lua".source = "${neorex}/share/neorex/runtime/rex/neorex.lua";
    };
}
