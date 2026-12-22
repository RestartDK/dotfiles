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
}
