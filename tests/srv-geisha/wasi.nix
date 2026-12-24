{
  pkgs,
  host,
  bugpoint,
  complai,
  workers,
}:
let
  inherit (pkgs) lib;
  enabled = {
    enable = true;
    authPort = 9080;
  };
  full =
    (host.extendModules {
      modules = [
        {
          geisha.bugpoint = enabled;
          geisha.complai = enabled;
          geisha.storage.dataWritable = true;
        }
      ];
    }).config;
  inherit (full.geisha) wasiWorkers wasiClients;
  # Exercise the actual subprocess client without importing the web server.
  mcp = pkgs.linkFarm "trace-client" {
    "core/debug_types.py" = "${bugpoint}/mcp/core/debug_types.py";
    "core/mcp_tools.py" = "${bugpoint}/mcp/core/mcp_tools.py";
    "core/storage.py" = "${bugpoint}/mcp/core/storage.py";
  };
  trace = pkgs.writeShellScript "exercise-tracing" ''
    set -eu
    export WASI_PYTHON=$1 PYTHONPATH=${mcp}
    ${pkgs.python312.interpreter} -B -P -S - <<'PY'
    import json, os, subprocess
    from core.mcp_tools import run_with_block_tracing_subprocess
    with open('${bugpoint}/mcp/tests/trace.json') as f:
        payload = json.load(f)
    payload['tests'] += '\nimport sys\nassert sys.platform == "wasi"'
    result = run_with_block_tracing_subprocess(payload)
    assert result['returncode'] == 0 and result['ok'] and 'test_execution_error' not in result, result
    assert result['trace'][0]['locals']['value'] == 42, result
    command = [os.environ['WASI_PYTHON'], '-']
    status = subprocess.run(command, input=b'import sys; sys.exit(17)', capture_output=True)
    assert status.returncode == 17, status
    PY
  '';
  rules = pkgs.writeText "exercise-rules.mjs" ''
    import assert from 'node:assert/strict';
    import { RulesExecutor } from '${complai}/server/src/services/rules-executor.ts';
    import { RulesStorage } from '${complai}/server/src/services/rules-storage.ts';
    const storage = new RulesStorage();
    await storage.saveRules('Example', [{
      active: true, rule_name: 'limit', policy_reference: 'A', applies_to_roles: [],
      python_code: `def check(employee, security, date):
        import os, sys
        assert sys.platform == 'wasi' and 'PROVIDER_KEY' not in os.environ
        assert not os.path.exists('/guest/core/block_trace_runner.py')
        return {'allowed': security['risk'] <= employee['limit'], 'reason': 'over limit'}`,
    }], 1);
    const executor = new RulesExecutor();
    const check = risk => executor.checkCompliance('Example', {limit: 5}, {risk}, '2026-01-01');
    const allowed = await check(5);
    assert.deepEqual(allowed.rules_checked, ['limit']);
    assert.equal(allowed.allowed, true, JSON.stringify(allowed));
    const denied = await check(6);
    assert.equal(denied.allowed, false);
    assert.deepEqual(denied.reasons, ['over limit']);
    delete process.env.WASI_PYTHON;
    assert.equal((await check(5)).allowed, false);
  '';
  compliance = pkgs.writeShellScript "exercise-compliance" ''
    set -eu
    export WASI_PYTHON=$1 PROVIDER_KEY=synthetic
    cd "$(${pkgs.coreutils}/bin/mktemp -d)"
    exec ${lib.getExe pkgs.bun} --no-install --no-env-file ${rules}
  '';
  # Probe the worker's OS boundary independently of the WebAssembly guest.
  probe = pkgs.writeShellScript "check-worker-isolation" ''
    set -eu
    test ! -r /run/geisha-onepassword/fixture
    test ! -r /srv/geisha/apps/fixture
    ${pkgs.python3.interpreter} -I -S - <<'PY'
    import os, socket
    assert os.getuid() != 0 and 'PROVIDER_KEY' not in os.environ
    try:
        socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    except OSError:
        pass
    else:
        raise AssertionError('worker can open an IPv4 socket')
    PY
  '';
in
{
  apps =
    assert host.config.geisha.wasiWorkers == { };
    assert lib.all (name: lib.elem "${name}-wasi.socket" full.systemd.services.${name}.bindsTo) (
      lib.attrNames wasiWorkers
    );
    pkgs.runCommand "check-wasi-apps" { } ''
      ${trace} ${lib.getExe wasiWorkers.geisha-bugpoint-mcp}
      ${compliance} ${lib.getExe wasiWorkers.geisha-complai}
      touch "$out"
    '';
  vm = pkgs.testers.runNixOSTest {
    name = "geisha-wasi";
    globalTimeout = 90;
    nodes.machine = {
      imports = [ workers ];
      geisha = { inherit wasiWorkers; };
      virtualisation.vlans = [ ];
      networking.useDHCP = false;
      users.groups = lib.mapAttrs (_: _: { }) wasiWorkers;
      users.users = lib.mapAttrs (name: _: {
        isSystemUser = true;
        group = name;
      }) wasiWorkers;
      systemd.services = lib.mapAttrs' (
        name: _:
        lib.nameValuePair "${name}-wasi@" {
          serviceConfig.ExecStartPre = probe;
        }
      ) wasiWorkers;
    };
    testScript = ''
      machine.start()
      machine.succeed("mkdir -p /run/geisha-onepassword /srv/geisha/apps; touch /run/geisha-onepassword/fixture /srv/geisha/apps/fixture; chmod 644 /run/geisha-onepassword/fixture /srv/geisha/apps/fixture")
      machine.succeed("systemctl start geisha-{bugpoint-mcp,complai}-wasi.socket")
      bug = "${wasiClients.geisha-bugpoint-mcp}"
      rules = "${wasiClients.geisha-complai}"
      machine.succeed(f"runuser -u geisha-bugpoint-mcp -- ${trace} {bug}")
      machine.succeed(f"runuser -u geisha-complai -- ${compliance} {rules}")
      machine.fail(f"runuser -u geisha-complai -- {bug} -c pass")
      machine.succeed("systemctl stop geisha-complai-wasi.socket")
      machine.fail(f"runuser -u geisha-complai -- {rules} -c pass")
    '';
  };
}
