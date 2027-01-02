{ config, self, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      hostKey = pkgs.writeText "geisha-ssh-host.pub" "${config.private.hosts.geisha.sshHostKey}\n";
      recipient = pkgs.runCommand "geisha-age-recipient" { } ''
        ${pkgs.ssh-to-age}/bin/ssh-to-age -i ${hostKey} -o "$out"
      '';
      policy = pkgs.writeShellApplication {
        name = "geisha-secrets";
        runtimeInputs = [
          pkgs.age
          pkgs.gitMinimal
          pkgs.gitleaks
          pkgs.ruby
          pkgs.sops
        ];
        text = ''
          exec ruby -EUTF-8 ${../../bin/geisha-secrets} ${recipient} "$@"
        '';
      };
    in
    {
      packages.geisha-secrets = policy;
      checks.geisha-secret-policy =
        pkgs.runCommand "geisha-secret-policy"
          {
            nativeBuildInputs = [
              policy
              pkgs.age
              pkgs.gitMinimal
              pkgs.sops
            ];
          }
          ''
            (cd ${self} && geisha-secrets check)
            bash ${../../tests/secret-policy.sh}
            touch "$out"
          '';
    };
}
