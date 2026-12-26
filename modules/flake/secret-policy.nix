{ self, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      policy = pkgs.writeShellApplication {
        name = "geisha-secrets";
        runtimeInputs = [
          pkgs.age
          pkgs.gitMinimal
          pkgs.gitleaks
          pkgs.ruby
        ];
        text = ''
          exec ruby -EUTF-8 ${../../bin/geisha-secrets} "$@"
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
