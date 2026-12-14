{
  flake.modules.homeManager.agent-browser =
    { config, ... }:
    {
      home.packages = [ config.my.packages.agent-browser ];
    };
}
