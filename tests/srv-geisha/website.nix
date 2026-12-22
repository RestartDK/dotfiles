{
  domain,
  host,
  pkgs,
  site,
}:
let
  enabled =
    extra:
    (host.extendModules {
      modules = [
        {
          geisha.website.enable = true;
          services.caddy.logDir = "/tmp/caddy";
        }
        extra
      ];
    }).config;
  public = enabled { };
  internal = enabled { geisha.sites.${domain}.visibility = "internal"; };
in
assert !(host.config.services.caddy.virtualHosts ? ${domain});
assert !(internal.services.caddy.virtualHosts ? ${domain});
assert !(internal.server.monitoring.http ? website);
assert public.server.monitoring.http.website == "https://${domain}/";
assert !public.geisha.storage.dataWritable;
assert builtins.all (item: item.assertion) public.assertions;
pkgs.runCommand "srv-geisha-website"
  {
    nativeBuildInputs = [
      pkgs.caddy
      pkgs.curl
    ];
    caddyfile = public.services.caddy.configFile;
    localSite = pkgs.writeText "portfolio.Caddyfile" ''
      {
        admin off
      }
      http://127.0.0.1:9081 {
        ${public.services.caddy.virtualHosts.${domain}.extraConfig}
      }
    '';
  }
  ''
    export HOME=$TMPDIR
    caddy validate --config "$caddyfile" --adapter caddyfile
    caddy run --config "$localSite" --adapter caddyfile &
    server=$!
    trap 'kill "$server"' EXIT
    base=http://127.0.0.1:9081
    curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "$base/" | cmp - ${site}/index.html
    for path in projects experience writing; do
      curl -fsS "$base/$path/" | cmp - "${site}/$path/index.html"
    done
    curl -fsS "$base/globals.css" | cmp - ${site}/globals.css
    for path in missing-page/ flake.nix src/data/projects.json; do
      test "$(curl -s -o /dev/null -w '%{http_code}' "$base/$path")" = 404
    done
    touch "$out"
  ''
