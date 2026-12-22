{ pkgs, edge }:
let
  inherit (pkgs) lib;
  site.extraConfig = "respond 204";
  sites = {
    "public.example.test" = site // {
      visibility = "public";
      serverAliases = [ "www.example.test" ];
    };
    "private.example.test" = {
      serverAliases = [ "alias.example.test" ];
      logFormat = null;
      extraConfig = ''
        handle_path /api/* {
          respond 201
        }
        handle {
          reverse_proxy 127.0.0.1:9080 {
            header_up Host localhost
          }
        }
      '';
    };
    "redirect.example.test" = {
      visibility = "tailnet";
      logFormat = "output discard";
      extraConfig = "redir * /start 302";
    };
    "internal.example.test" = site // {
      visibility = "internal";
      serverAliases = [ "hidden.example.test" ];
    };
  };
  # Evaluate the production module, not a second implementation of its rules.
  evaluate = modules: (pkgs.nixos { imports = [ edge ] ++ modules; }).config;
  rejected =
    modules:
    let
      cfg = evaluate modules;
      valid = builtins.all (a: a.assertion || !(lib.hasPrefix "Geisha " a.message)) cfg.assertions;
    in
    !(builtins.tryEval (
      assert valid;
      true
    )).success;
  registration.geisha.sites = sites;
  virtualHosts = (evaluate [ registration ]).services.caddy.virtualHosts;
  overridden = evaluate [
    {
      geisha.sites."origin.test" = site // {
        visibility = lib.mkDefault "public";
      };
    }
    { geisha.sites."origin.test".visibility = "internal"; }
  ];
in
assert !(evaluate [ ]).networking.nftables.enable;
assert
  !(evaluate [ { geisha.sites."public.example.test" = sites."public.example.test"; } ])
  .networking.nftables.enable;
assert virtualHosts."public.example.test".logFormat != null;
assert virtualHosts."private.example.test".logFormat == null;
assert virtualHosts."redirect.example.test".logFormat == "output discard";
assert !(virtualHosts ? "internal.example.test");
assert overridden.geisha.sites."origin.test".extraConfig == site.extraConfig;
assert !(overridden.services.caddy.virtualHosts ? "origin.test");
assert rejected [ { geisha.sites."missing.test".visibility = "public"; } ];
assert rejected [
  registration
  { geisha.sites."internal.example.test" = site; }
];
assert builtins.all (name: rejected [ { geisha.sites.${name} = site; } ]) [
  "no-domain"
  "*.example.test"
  "https://bad.example.test"
  "bad..test"
  "Bad.example.test"
  "-bad.example.test"
  "bad.example.test:8080"
  "127.0.0.1"
  "${lib.concatStrings (lib.replicate 64 "x")}.test"
];
assert rejected [
  registration
  { geisha.sites."public.example.test" = site; }
];
assert rejected [
  registration
  { geisha.sites."hidden.example.test" = site; }
];
assert rejected [
  registration
  {
    geisha.sites."different.test" = site // {
      serverAliases = [ "www.example.test" ];
    };
  }
];
assert rejected [
  {
    geisha.sites."bad.test" = site // {
      serverAliases = [ "bad/name.test" ];
    };
  }
];
assert rejected [
  {
    geisha.sites."bad.test" = site // {
      visibility = "unknown";
    };
  }
];
assert rejected [ { services.caddy.virtualHosts."bypass.test" = site; } ];
assert rejected [
  registration
  { services.caddy.virtualHosts."private.example.test" = site; }
];
assert rejected [ { services.caddy.extraConfig = "bypass.test { respond 204 }"; } ];
assert rejected [ { services.caddy.settings.apps.http.servers = { }; } ];
pkgs.testers.runNixOSTest {
  name = "geisha-caddy";
  globalTimeout = 180;
  nodes.geisha = {
    imports = [
      edge
      registration
    ];
    networking.useDHCP = false;
    networking.firewall.allowedTCPPorts = [
      80
      443
    ];
    services.caddy.globalConfig = ''
      local_certs
      skip_install_trust
    '';
    environment.systemPackages = [
      pkgs.curl
      pkgs.iproute2
    ];
    virtualisation.vlans = [ ];
  };

  testScript = ''
    geisha.start()
    geisha.wait_for_unit("caddy.service")
    geisha.wait_for_open_port(443)
    geisha.succeed("curl -fsS http://localhost:9080/healthz")
    ca = geisha.succeed("find /var/lib/caddy -name root.crt -type f -print -quit").strip()
    assert ca, "Caddy did not issue a local CA"

    def connect(peer: str, interface: str, prefix: str) -> None:
        geisha.succeed(
            f"ip netns add {peer}",
            f"ip link add {interface} type veth peer name client netns {peer}",
            f"ip addr add {prefix}.1/24 dev {interface}",
            f"ip link set {interface} up",
            f"ip -n {peer} addr add {prefix}.2/24 dev client",
            f"ip -n {peer} link set client up",
        )

    def request(peer: str, host: str, path: str = '/', tls: bool = True, flags: str = "") -> str:
        addr = '192.0.2.1' if peer == 'wan' else '100.64.1.1'
        scheme, port = ('https', 443) if tls else ('http', 80)
        return (f"ip netns exec {peer} curl --cacert {ca} -sS --max-time 3 --noproxy '*' "
                f"--resolve {host}:{port}:{addr} -o /dev/null -w '%{{http_code}}' "
                f"{flags} {scheme}://{host}{path}")

    def expect(code: int, peer: str, host: str, path: str = '/', tls: bool = True, flags: str = "") -> None:
        cmd = request(peer, host, path, tls, flags)
        result = geisha.succeed(cmd).strip()
        assert result == str(code), (cmd, code, result)

    # No Tailscale device or daemon exists yet. The public listener must fail closed.
    connect('wan', 'public0', '192.0.2')
    for host in ['public.example.test', 'www.example.test']:
        expect(204, 'wan', host)
        expect(308, 'wan', host, tls=False)
    spoof = "-H 'X-Forwarded-For: 100.64.1.2' -H 'X-Real-IP: 100.64.1.2'"
    for host in ['private.example.test', 'alias.example.test', 'redirect.example.test']:
        for path in ['/', '/api/test', '/healthz', '/mcp']:
            expect(403, 'wan', host, path, flags=spoof)
            expect(403, 'wan', host, path, tls=False, flags=spoof)
    for host in ['private.example.test', 'internal.example.test', 'hidden.example.test']:
        expect(421, 'wan', 'public.example.test', flags=f"-H 'Host: {host}'")
    for host in ['internal.example.test', 'hidden.example.test']:
        geisha.fail(request('wan', host))

    # A peer using a tailnet source on the wrong interface must not even reach Caddy.
    geisha.succeed('ip -n wan addr add 100.64.2.2/32 dev client',
                   'ip route add 100.64.2.2/32 dev public0')
    geisha.fail(request('wan', 'private.example.test', '/healthz', flags='--interface 100.64.2.2'))
    connect('tail', 'tailscale0', '100.64.1')
    for host in ['private.example.test', 'alias.example.test']:
        expect(201, 'tail', host, '/api/test')
        expect(200, 'tail', host, '/healthz')
        expect(308, 'tail', host, tls=False)
        expect(403, 'wan', host, '/healthz')
    expect(302, 'tail', 'redirect.example.test')
    geisha.fail(request('tail', 'internal.example.test'))
  '';
}
