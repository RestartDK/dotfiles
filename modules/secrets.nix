{ config, inputs, ... }:
let
  inherit (config.flake.modules) generic;
  network = config.private;
  serviceAccountCli =
    pkgs: tokenFile:
    pkgs.writeShellApplication {
      name = "op-sa";
      text = ''
        token_file=${pkgs.lib.escapeShellArg tokenFile}
        if [[ ! -f "$token_file" || ! -r "$token_file" ]]; then
          echo "op-sa: cannot read the OpNix service account token at $token_file" >&2
          exit 1
        fi
        token=$(<"$token_file")
        if [[ -z "$token" || "$token" == *[[:space:]]* ]]; then
          echo "op-sa: empty or malformed OpNix service account token" >&2
          exit 1
        fi

        # Connect would take precedence over the machine's service account.
        unset OP_CONNECT_HOST OP_CONNECT_TOKEN OP_ACCOUNT
        export OP_SERVICE_ACCOUNT_TOKEN="$token"
        exec ${pkgs.lib.getExe pkgs._1password-cli} "$@"
      '';
    };
in
{
  flake.modules.generic.opnix-cli =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.onepassword-secrets;
    in
    {
      config = lib.mkIf cfg.enable {
        services.onepassword-secrets.users = [ (config.my.secrets.userName or config.my.host.userName) ];
        environment.systemPackages = [ (serviceAccountCli pkgs cfg.tokenFile) ];
      };
    };

  flake.modules.generic.secrets =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.secrets;
      isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
      user = config.users.users.${cfg.userName};
      keyModule = { ... }: {
        options = {
          reference = lib.mkOption {
            type = lib.types.strMatching "op://.+/.+/.+";
            description = "1Password reference for the key.";
          };
          path = lib.mkOption {
            type = lib.types.strMatching "/.+";
            description = "Runtime file that holds the key.";
          };
          mode = lib.mkOption {
            type = lib.types.str;
            default = "0400";
            description = "Mode of the runtime file.";
          };
          owner = lib.mkOption {
            type = lib.types.str;
            default = cfg.userName;
            description = "Owner of the runtime file.";
          };
          group = lib.mkOption {
            type = lib.types.str;
            default = if isDarwin then "staff" else user.group;
            description = "Group of the runtime file.";
          };
        };
      };
    in
    {
      options.my.secrets = {
        userName = lib.mkOption {
          type = lib.types.str;
          description = "User whose runtime key files are configured.";
        };
        tokenFile = lib.mkOption {
          type = lib.types.strMatching "/.+";
          description = "1Password service-account token file that opnix reads. Provision it before the first fetch.";
        };
        keys = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule keyModule);
          default = { };
          description = "Keys delivered from 1Password to runtime files. The attribute name is the opnix secret name.";
        };
        paths = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          readOnly = true;
          description = "Runtime file for every declared key, for consumers to read.";
        };
      };

      config = lib.mkIf (cfg.keys != { }) {
        services.onepassword-secrets = {
          enable = true;
          tokenFile = cfg.tokenFile;
          secrets = lib.mapAttrs (_: key: {
            reference = key.reference;
            path = key.path;
            owner = key.owner;
            group = key.group;
            mode = key.mode;
          }) cfg.keys;
        };

        my.secrets.paths = lib.genAttrs (lib.attrNames cfg.keys) (
          name: config.services.onepassword-secrets.secretPaths.${name}
        );

        environment.systemPackages = lib.optionals isDarwin [
          inputs.opnix.packages.${pkgs.stdenv.hostPlatform.system}.default
        ];

        assertions = [
          {
            assertion = !(lib.hasPrefix "${builtins.storeDir}/" cfg.tokenFile);
            message = "my.secrets.tokenFile must live outside the Nix store";
          }
        ]
        ++ lib.mapAttrsToList (name: key: {
          assertion = !(lib.hasPrefix "${builtins.storeDir}/" key.path);
          message = "my.secrets.keys.${name}.path must live outside the Nix store";
        }) cfg.keys;
      };
    };

  flake.modules.nixos.secrets-token-check =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      tokenCheck = pkgs.writeShellScript "my-secrets-token-check" ''
        if ! test -s ${lib.escapeShellArg config.my.secrets.tokenFile}; then
          echo "my.secrets: provision ${config.my.secrets.tokenFile} before starting opnix-secrets" >&2
          exit 1
        fi
      '';
    in
    {
      config = lib.mkIf (config.my.secrets.keys != { }) {
        systemd.services.opnix-secrets.serviceConfig.ExecStartPre = [ "${tokenCheck}" ];
      };
    };

  flake.modules.generic.personal-secrets =
    { config, ... }:
    let
      inherit (config.my.secrets) userName;
      home = config.users.users.${userName}.home;
    in
    {
      imports = [
        generic.secrets
        generic.opnix-cli
      ];

      # The host names the user with `my.secrets.userName`.
      my.secrets = {
        tokenFile = "/etc/opnix-token";
        keys.openrouterApiKey = {
          reference = network.personalSecretReferences.openrouterApiKey;
          path = "${home}/.opnix-openrouter-api-key";
        };
        keys.opencodeApiKey = {
          reference = network.personalSecretReferences.opencodeApiKey;
          path = "${home}/.opnix-opencode-api-key";
        };
      };

      # Referencing an undeclared key fails evaluation as a missing attribute.
      home-manager.users.${userName}.my.ai = {
        openrouterKeyFile = config.my.secrets.paths.openrouterApiKey;
        opencodeKeyFile = config.my.secrets.paths.opencodeApiKey;
      };
    };

  perSystem =
    { pkgs, ... }:
    let
      cli = serviceAccountCli pkgs "./token";
    in
    {
      checks.op-sa = pkgs.runCommand "op-sa-check" { } ''
        export HOME="$TMPDIR"
        # Missing credentials must not fall through to a personal or inherited account.
        export OP_SERVICE_ACCOUNT_TOKEN=unrelated
        reject() {
          if ${cli}/bin/op-sa --version >output 2>&1; then
            echo "op-sa ran without a usable machine token" >&2
            exit 1
          fi
          grep -q '^op-sa:' output
        }
        reject
        touch token
        reject
        printf 'invalid token\n' > token
        reject
        if grep -q 'invalid token' output; then
          echo 'op-sa disclosed the token' >&2
          exit 1
        fi
        printf 'test-token\n' > token
        chmod 000 token
        reject
        chmod 0400 token
        ${cli}/bin/op-sa --version > actual
        ${pkgs.lib.getExe pkgs._1password-cli} --version > expected
        cmp expected actual
        touch "$out"
      '';
    };

}
