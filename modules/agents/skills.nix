{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  # The shared skill tree at ~/.agents/skills, which Pi, Codex and opencode read.
  flake.modules.homeManager.agent-skills = {
    imports = [ homeManager.retire-checkout-links ];

    home.file.".agents/.skill-lock.json" = {
      source = ../../config/agents/.skill-lock.json;
      force = true;
    };
    home.file.".agents/skills" = {
      source = ../../config/agents/skills;
      recursive = true;
      force = true;
    };

  };

  flake.modules.homeManager.claude-skills =
    { lib, ... }:
    let
      # Claude Code only discovers ~/.claude/skills/<name>/SKILL.md, one level deep,
      # so each skill gets its own link.
      sharedSkills = ../../config/agents/skills;
      skillsIn =
        root:
        map
          (name: {
            inherit name;
            path = root + "/${name}";
          })
          (
            lib.filter (name: builtins.pathExists (root + "/${name}/SKILL.md")) (
              builtins.attrNames (builtins.readDir root)
            )
          );
      claudeSkills = skillsIn sharedSkills;
      claudeSkillNames = map (skill: skill.name) claudeSkills;
    in
    {
      imports = [ homeManager.retire-checkout-links ];

      assertions = [
        {
          assertion = lib.allUnique claudeSkillNames;
          message = "Shared skills collide once flattened into ~/.claude/skills: ${
            toString (
              lib.unique (lib.filter (name: lib.count (n: n == name) claudeSkillNames > 1) claudeSkillNames)
            )
          }";
        }
      ];
      home.file = builtins.listToAttrs (
        map (skill: {
          name = ".claude/skills/${skill.name}";
          value = {
            source = skill.path;
            recursive = true;
            force = true;
          };
        }) claudeSkills
      );

    };
}
