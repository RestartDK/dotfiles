{
  flake.modules.nixos.srv-geisha =
    { lib, pkgs, ... }:
    let
      # Only this pinned module is compiled. User input is data for the interpreter,
      # never a Wasmtime option, a host executable, or a precompiled module.
      archive = pkgs.fetchurl {
        url = "https://github.com/brettcannon/cpython-wasi-build/releases/download/v3.15.3/python-3.15.3-wasi_sdk-33.zip";
        hash = "sha256-XBZCM1Do6j/JHRl7oXo7/3nj/xfkN4yOR/j2m+J3rgk=";
      };
      limits = "fuel=10000000000,epoch-interruption=y,max-memory-size=67108864,threads=n";
      guest =
        pkgs.runCommand "cpython-wasi-3.15.3"
          {
            nativeBuildInputs = [
              pkgs.unzip
              pkgs.wasmtime
            ];
          }
          ''
            unzip -q ${archive}
            mkdir -p "$out"
            mv lib LICENSE "$out/"
            wasmtime compile --target x86_64-unknown-linux-gnu -W ${limits} -C cache=n \
              -o "$out/python.cwasm" python.wasm
          '';
      runner = pkgs.writeShellApplication {
        name = "python-wasi";
        text = ''
          # No inherited environment, network, working directory or service state.
          # The sole preopen is the immutable guest standard library.
          ${pkgs.coreutils}/bin/env -i ${pkgs.wasmtime}/bin/wasmtime run \
            --allow-precompiled -C cache=n -W ${limits},timeout=6s \
            -S inherit-env=n,inherit-network=n,tcp=n,udp=n,allow-ip-name-lookup=n \
            --dir ${guest}/lib::/usr/local/lib --env PYTHONHOME=/usr/local \
            ${guest}/python.cwasm -B -S -P "$@" \
            2> >(${pkgs.coreutils}/bin/head -c 65536 >&2) | ${pkgs.coreutils}/bin/head -c 1048576
        '';
      };
    in
    {
      options.geisha.pythonWasi = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        description = "Checked, resource-limited Python interpreter for Geisha app workers.";
        default = pkgs.runCommand "checked-python-wasi" { } ''
          export HOST_ONLY=not-for-guests
          echo private > host-file
          result=$(${runner}/bin/python-wasi - <<'PY'
          import json, os, sys
          assert sys.platform == 'wasi'
          assert 'HOST_ONLY' not in os.environ
          for path in ('host-file', '/etc/passwd', '/run/docker.sock', '/proc/self/environ'):
              assert not os.path.exists(path)
          print(json.dumps(6 * 7))
          PY
          )
          test "$result" = 42
          if ${runner}/bin/python-wasi -c 'while True: pass' 2>reason; then exit 1; fi
          grep -Eq 'fuel|interrupt|timeout' reason
          mkdir -p "$out/bin"
          ln -s ${runner}/bin/python-wasi "$out/bin/python-wasi"
        '';
      };
    };
}
