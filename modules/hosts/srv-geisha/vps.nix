{ config, ... }:
let
  inherit (config.vps.srv-geisha) requiredUnits;
in
{
  vps.srv-geisha = {
    alias = "geisha";
    deployKey = null;
    # Enabling this opts the host into automatic rollout. Keep off through migration.
    autoDeploy = false;
    unlockFile = "/var/lib/geisha/deploy-enabled";
    preflight = ''
      mountpoint -q /srv/geisha
      systemctl is-active --quiet geisha-data.service
    '';
    requiredUnits = [
      "caddy.service"
      "sshd.service"
      "tailscaled.service"
      "geisha-data.service"
      "opnix-secrets.service"
    ];
  };

  flake.modules.nixos.srv-geisha =
    { config, ... }:
    {
      assertions = map (unit: {
        assertion =
          (config.systemd.units.${unit}.enable or false)
          && !(builtins.elem unit config.systemd.suppressedSystemUnits);
        message = "Geisha requires an enabled systemd unit for deployment: ${unit}";
      }) requiredUnits;
    };
}
