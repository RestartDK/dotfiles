{
  flake.modules.homeManager.stylix-targets = {
    stylix.targets = {
      btop.enable = false;
      ghostty.colors.enable = false;
      neovim.enable = false;
      starship.enable = false;

      bat.enable = false;
      fzf.enable = false;
      lazygit.enable = false;
      yazi.enable = false;

      gnome.enable = false;

      waybar.enable = false;
    };

    programs.ghostty.settings.theme = "dark:live-dark,light:live-light";
    programs.btop.settings.color_theme = "live";
  };

}
