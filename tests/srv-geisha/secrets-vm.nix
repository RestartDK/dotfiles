{
  pkgs,
  runtime,
  sops,
}:
let
  # Only the VM sees the disposable identity and plaintext. The two forms of
  # delivery must agree byte-for-byte, including punctuation and final LF.
  encrypt = pkgs.writeShellScript "encrypt-probe" ''
    set -euo pipefail
    umask 077
    key=/etc/ssh/ssh_host_ed25519_key
    mkdir -p /etc/ssh
    if [[ ! -e $key ]]; then ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -f "$key"; fi
    public=$(${pkgs.ssh-to-age}/bin/ssh-to-age -i "$key.pub")
    ${pkgs.jq}/bin/jq -n --arg phase "$1" '{value: ($phase + "\n$HOME $(exit 2) # \"\\\n"), other: "private"}' |
      ${pkgs.sops}/bin/sops encrypt --age "$public" --input-type json --output-type yaml /dev/stdin >/run/probe.yaml
  '';
  probe = pkgs.writeShellScriptBin "probe" ''
    set -eu
    test ! -r /run/secrets/probe/value
    test ! -r /run/secrets/probe/other
    test ! -e "$CREDENTIALS_DIRECTORY/other"
    printf '%s' "$PROBE_INPUT" | ${pkgs.diffutils}/bin/cmp - "$CREDENTIALS_DIRECTORY/input.txt"
    case $PROBE_INPUT in
      first*) touch first;;
      second*) touch second;;
      *) exit 1;;
    esac
    exec sleep infinity
  '';
in
pkgs.testers.runNixOSTest {
  name = "srv-geisha-secrets";
  nodes.machine = { config, ... }: {
    imports = [
      runtime
      sops
    ];
    virtualisation.vlans = [ ];
    networking.useDHCP = false;
    sops = {
      age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      gnupg.sshKeyPaths = [ ];
      useSystemdActivation = true;
      # This guest creates its own mutable ciphertext after boot.
      validateSopsFiles = false;
      defaultSopsFile = "/run/probe.yaml";
      secrets."probe/value" = {
        key = "value";
        restartUnits = [ "geisha-probe.service" ];
      };
      secrets."probe/other" = {
        key = "other";
        restartUnits = [ "geisha-other.service" ];
      };
    };
    systemd.services.sops-install-secrets.preStart = ''
      if [ ! -e /run/probe.yaml ]; then ${encrypt} first; fi
    '';
    server.apps.other = {
      package = pkgs.writeShellScriptBin "other" ''
        test -s "$CREDENTIALS_DIRECTORY/other" || exit 1
        exec sleep infinity
      '';
      credentials.other = config.sops.secrets."probe/other".path;
    };
    server.apps.probe = {
      package = probe;
      secretEnvironment.PROBE_INPUT = config.sops.secrets."probe/value".path;
      credentials."input.txt" = config.sops.secrets."probe/value".path;
    };
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("geisha-probe.service")
    machine.wait_for_file("/run/geisha-probe/first")
    machine.succeed("test $(stat -c %u:%a /run/secrets/probe/value) = 0:400")
    machine.wait_for_unit("geisha-other.service")
    invocation = "systemctl show -p InvocationID --value geisha-other"
    before = machine.succeed(invocation)
    machine.succeed("${encrypt} second && systemctl restart sops-install-secrets")
    machine.wait_until_succeeds("test -e /run/geisha-probe/second", timeout=20)
    assert before.strip() and machine.succeed(invocation) == before
    machine.succeed("systemctl stop geisha-probe sops-install-secrets; rm /etc/ssh/ssh_host_ed25519_key")
    machine.fail("systemctl start geisha-probe")
    machine.fail("systemctl is-active --quiet geisha-probe")
  '';
}
