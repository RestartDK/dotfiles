{
  flake.modules.homeManager.default-apps = {
    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        "inode/directory" = [ "thunar.desktop" ];
      };
    };
  };
}
