{
  flake.modules.homeManager.retire-checkout-links =
    { lib, ... }:

    let
      checkoutLinkedDirectories = [
        ".agents/agents"
        ".agents/skills"
        ".claude/skills"
        ".config/amp"
        ".config/ghostty"
        ".config/hypr"
        ".config/nvim"
        ".config/opencode/plugins"
        ".config/sketchybar"
        ".config/waybar"
        ".config/wlogout"
        ".pi/agent/bin"
        ".pi/agent/extensions"
        ".pi/agent/lib"
        ".pi/agent/prompts"
        ".pi/agent/themes"
      ];
    in
    {
      home.activation.retireCheckoutDirectoryLinks = lib.hm.dag.entryBefore [ "linkGeneration" ] ''
        for relative in ${lib.concatMapStringsSep " " lib.escapeShellArg checkoutLinkedDirectories}; do
          target="$HOME/$relative"
          if [[ -L "$target" ]]; then
            linked="$(readlink -f "$target" || true)"
            case "$linked" in
              */.config/dotfiles/*)
                verboseEcho "Retiring checkout directory link $target"
                run rm "$target"
                ;;
            esac
          fi
        done
      '';
    };

}
