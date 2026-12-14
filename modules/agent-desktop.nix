{
  flake.modules.homeManager.agent-desktop =
    { config, ... }:
    {
      home.packages = [ config.my.packages.agent-desktop ];
    };
}
