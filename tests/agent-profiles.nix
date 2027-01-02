{
  pkgs,
  self,
  inputs,
}:
let
  macHome = name: self.darwinConfigurations.${name}.config.home-manager.users.danielkumlin;
  cobb =
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = self.nixosConfigurations.srv-nana.pkgs;
      modules = [
        self.homeManagerModules.default
        {
          my.ai.profile = "work";
          home = {
            username = "daniel";
            homeDirectory = "/home/daniel";
            stateVersion = "26.05";
          };
        }
      ];
    }).config;
  workDev =
    (inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
      modules = [
        self.homeManagerModules.dev
        {
          my.ai.profile = "work";
          home = {
            username = "developer";
            homeDirectory = "/srv/developer";
            stateVersion = "26.05";
          };
        }
      ];
    }).config;
  repoCommands = pkgs.callPackage ../packages/repo-exec { };
  settingsChecks =
    pkgs.lib.concatMapStringsSep "\n"
      (
        { profile, file }:
        let
          home =
            (inputs.home-manager.lib.homeManagerConfiguration {
              inherit pkgs;
              modules = [
                self.modules.homeManager.packages
                self.modules.homeManager.pi
                {
                  my.ai.profile = profile;
                  my.pi.settingsFile = file;
                  home = {
                    username = "profile-test";
                    homeDirectory = "/home/profile-test";
                    stateVersion = "26.05";
                  };
                }
              ];
            }).config;
          settings = home.home.file.".pi/agent/settings.json".source;
          settingsClosure = pkgs.closureInfo { rootPaths = [ settings ]; };
          base = ../. + "/${file}";
          baseSettings = builtins.fromJSON (builtins.readFile base);
          usesPackagedShell = !(baseSettings ? shellPath);
          expectedShell = baseSettings.shellPath or "${repoCommands}/bin/repo-bash";
        in
        assert home.home.file.".local/bin/repo-bash".source == "${repoCommands}/bin/repo-bash";
        assert home.home.file.".local/bin/repo-exec".source == "${repoCommands}/bin/repo-exec";
        assert builtins.any (package: package.drvPath == repoCommands.drvPath) home.home.packages;
        ''
          echo "Checking generated ${profile} settings from ${file}"
          jq --exit-status --arg shell "${expectedShell}" \
            '.shellPath == $shell' ${settings}
          jq --exit-status --slurpfile base ${base} \
            'del(.shellPath) == ($base[0] | del(.shellPath))' ${settings}
          ${pkgs.lib.optionalString usesPackagedShell ''
            test -x "$(jq --raw-output '.shellPath' ${settings})"
            grep -Fx -- "${repoCommands}" ${settingsClosure}/store-paths
          ''}
          if grep -Fx -- "${builtins.unsafeDiscardStringContext self.outPath}" ${settingsClosure}/store-paths; then
            echo "Pi settings closure includes the whole flake source" >&2
            exit 1
          fi
        ''
      )
      [
        {
          profile = "personal";
          file = "config/pi/agent/settings.json";
        }
        {
          profile = "work";
          file = "config/pi/agent/settings-work.json";
        }
        {
          profile = "personal";
          file = "tests/agent-profiles/settings-override.json";
        }
      ];
  personalMcp = builtins.fromJSON (builtins.readFile ../config/pi/agent/mcp.json);
  workMcp = builtins.fromJSON (builtins.readFile ../config/pi/agent/mcp-work.json);
  owners = [
    {
      home = self.homeConfigurations.dkumlin.config;
      profile = "personal";
      pi = self.packages.x86_64-linux.pi;
      skillsSource = ../config/agents/skills;
    }
    {
      home = workDev;
      profile = "work";
      pi = self.packages.x86_64-linux.pi;
      skillsSource = ../config/agents/skills;
    }
    {
      home = macHome "dkumlin-macbook-pro";
      profile = "personal";
      pi = self.packages.aarch64-darwin.pi;
      skillsSource = ../config/agents/skills;
    }
    {
      home = macHome "dkumlin-twin-macbook-pro";
      profile = "personal";
      pi = inputs.pi.packages.aarch64-darwin.default;
      skillsSource = ../config/agents/skills;
    }
    {
      home = cobb;
      profile = "work";
      pi = self.packages.x86_64-linux.pi;
      skillsSource = ../config/agents/skills;
    }
  ];
in
assert workDev.xdg.configHome == "/srv/developer/.config";
assert !(workDev.my ? piNetnsWrapper);
assert !workDev.services.lorri.enable;
assert builtins.all (
  {
    home,
    profile,
    skillsSource,
    pi,
  }:
  home.my.ai.profile == profile
  && home.programs.direnv.enable
  && !home.programs.direnv.enableZshIntegration
  && !(home.programs.direnv.config ? whitelist)
  && pkgs.lib.hasPrefix "/nix/store/" home.home.file.".agents/skills".source
  && home.home.file.".agents/skills".source == skillsSource
  && home.home.file.".agents/skills".recursive == true
  && home.home.file.".claude/skills".recursive == true
  && builtins.pathExists (home.home.file.".claude/skills".source + "/how/SKILL.md")
  && builtins.all (
    name: builtins.pathExists (home.home.file.".claude/skills".source + "/${name}/SKILL.md")
  ) (builtins.attrNames (builtins.readDir home.home.file.".claude/skills".source))
  && !(home.home.file ? ".pi/agent/skills")
  && !(home.home.file ? ".codex/skills")
  && !(home.xdg.configFile ? "opencode/skills")
  && !(home.xdg.configFile ? "agents/skills")
  && !(home.xdg.configFile ? "agents/agents")
  && !(home.home.file ? ".agents/agents")
  && !(home.home.file ? ".pi/agent/lib")
  && !(home.xdg.configFile ? "dstack/models.json")
  && builtins.any (
    package:
    package.drvPath == pi.drvPath
    || pkgs.lib.hasInfix (builtins.unsafeDiscardStringContext "${pi}/bin/pi") (package.text or "")
  ) home.home.packages
  &&
    home.home.file.".pi/agent/mcp.json".source
    == (if profile == "work" then ../config/pi/agent/mcp-work.json else ../config/pi/agent/mcp.json)
  && !(home.home.file ? ".pi/agent/auth.json")
) owners;
assert !(personalMcp.mcpServers ? figma);
assert !(workMcp.mcpServers ? figma);
pkgs.runCommand "agent-profile-tests"
  {
    nativeBuildInputs = [
      pkgs.jq
      self.packages.${pkgs.stdenv.hostPlatform.system}.pi
    ];
  }
  ''
    export HOME=$TMPDIR
    ${settingsChecks}
    touch $out
  ''
