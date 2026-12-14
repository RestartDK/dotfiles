{
  config,
  inputs,
  self,
  ...
}:
let
  privateValues = config.private;
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks = {
        work-ssh-agent =
          pkgs.runCommand "work-ssh-agent-test"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.openssh
                pkgs.python3
              ];
            }
            ''
              python3 ${../tests/work-ssh-agent.py} ${./rex-agent-forwarding/forward.py} \
                bash ${./ssh/start-work-agent.sh}
              touch "$out"
            '';
        skills =
          pkgs.runCommand "skills-tests"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.jq
              ];
            }
            ''
              SKILLS_ROOT=${../config/agents/skills} SKILLS_LOCK=${../config/agents/.skill-lock.json} bash ${../tests/skills.sh}
              touch $out
            '';
        live-checkout =
          pkgs.runCommand "live-checkout-check"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.findutils
                pkgs.gnugrep
              ];
            }
            ''
              bash ${../tests/live-checkout.sh} ${../.}
              touch $out
            '';
        agent-profiles = import ../tests/agent-profiles.nix {
          inherit pkgs self inputs;
        };
        dev-tools = import ../tests/dev-tools.nix {
          inherit pkgs self inputs;
        };
        personal-secrets = import ../tests/personal-secrets.nix {
          inherit
            pkgs
            self
            inputs
            privateValues
            ;
        };
        home-sources-outside-flake-tree = import ../tests/home-sources-outside-flake-tree.nix {
          inherit pkgs self;
        };
      };
    };
}
