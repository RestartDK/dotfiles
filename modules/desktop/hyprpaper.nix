{
  flake.modules.homeManager.hyprpaper =
    { ... }:

    {
      services.hyprpaper = {
        enable = true;
        settings.ipc = true;
      };
    };

}
