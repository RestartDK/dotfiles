{
  pkgs,
  self,
  inputs,
}:
let
  inherit (pkgs) lib;
  packages =
    self.packages.${self.darwinConfigurations.dkumlin-macbook-pro.pkgs.stdenv.hostPlatform.system};
  macHome = self.darwinConfigurations.dkumlin-macbook-pro.config.home-manager.users.danielkumlin;
  devPackages = self.packages.x86_64-linux;
  devHome = self.homeConfigurations.dkumlin.config;
  devPkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  wrappedAgent =
    name:
    devPkgs.writeShellScriptBin name ''
      exec ${devPackages.${name}}/bin/${name} "$@"
    '';
  managedHome =
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = devPkgs;
      modules = [
        self.homeManagerModules.dev
        {
          my.packages.pi = wrappedAgent "pi";
          my.packages.omp = wrappedAgent "omp";
          my.ai.profile = "work";
          my.pi.settingsFile = "config/pi/agent/settings-work.json";
          home = {
            username = "developer";
            homeDirectory = "/srv/developer";
            stateVersion = "26.05";
          };
        }
      ];
    }).config;
  names = home: map (p: p.pname or p.name or "") home.home.packages;
  macNames = names macHome;
  managedNames = names managedHome;
  devNames = names devHome;
  has = prefix: builtins.any (name: lib.hasPrefix prefix name);
  installs =
    package: home:
    builtins.any (candidate: (candidate.drvPath or "") == package.drvPath) home.home.packages;
in
assert installs packages.traitor macHome;
assert installs packages.fleet macHome;
assert installs packages.agent-desktop macHome;
assert installs packages.pi macHome;
assert installs packages.omp macHome;
assert installs packages.opencode macHome;
assert has "codex" macNames;
assert has "agent-browser" macNames;
assert has "claude-code" macNames;
assert has "opencode" macNames;
assert has "neovim" macNames;
assert macHome.programs.git.enable;
assert has "ripgrep" managedNames;
assert !(has "codex" managedNames);
assert !(has "agent-browser" managedNames);
assert !(has "claude-code" managedNames);
assert !(has "opencode" managedNames);
assert !managedHome.services.lorri.enable;
assert managedHome.home.enableNixpkgsReleaseCheck;
assert devHome.targets.genericLinux.enable;
assert devHome.home.enableNixpkgsReleaseCheck;
assert !devHome.services.lorri.enable;
assert !(devHome.xdg.configFile ? "rex/init.lua");
assert devHome.programs.git.enable;
assert has "ripgrep" devNames;
assert devHome.programs.neovim.enable;
assert has "neovim" devNames;
assert !devHome.home.file.".pi/agent/settings.json".force;
assert !devHome.xdg.configFile."git/ignore".force;
assert installs devPackages.pi devHome;
assert installs devPackages.omp devHome;
assert installs (wrappedAgent "pi") managedHome;
assert installs (wrappedAgent "omp") managedHome;
assert !(installs devPackages.pi managedHome);
assert !(installs devPackages.omp managedHome);
assert managedHome.home.file.".pi/agent/mcp.json".source == ../config/pi/agent/mcp-work.json;
assert managedHome.home.file ? ".omp/agent/extensions/rex-title.ts";
assert managedHome.programs.neovim.enable;
assert !(installs devPackages.traitor devHome);
assert !(installs devPackages.fleet devHome);
assert !(installs devPackages.agent-desktop devHome);
assert !(has "ghostty" devNames);
pkgs.runCommand "home-packages-tests" { } ''
  touch $out
''
