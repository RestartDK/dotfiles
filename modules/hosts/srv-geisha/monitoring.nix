{ config, ... }:
{
  flake.modules.nixos.srv-geisha = {
    imports = [ config.flake.modules.nixos.server-monitoring ];
    server.monitoring = {
      units = config.vps.srv-geisha.requiredUnits;
      mounts = [ "/srv/geisha" ];
      http.caddy = "http://localhost:9080/healthz";
      tcp.tailnet-ssh = "${config.private.hosts.geisha.tailnet}:22";
      backup = true;
    };
  };
}
