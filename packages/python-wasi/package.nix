{
  lib,
  coreutils,
  fetchurl,
  runCommand,
  unzip,
  wasmtime,
  writeShellApplication,
  guestModules ? null,
}:
let
  version = "3.15.3";
  archive = fetchurl {
    url = "https://github.com/brettcannon/cpython-wasi-build/releases/download/v${version}/python-${version}-wasi_sdk-33.zip";
    hash = "sha256-XBZCM1Do6j/JHRl7oXo7/3nj/xfkN4yOR/j2m+J3rgk=";
  };
  limits = "fuel=10000000000,epoch-interruption=y,max-memory-size=67108864,threads=n";
  # Only the hash-pinned interpreter is precompiled, never submitted code.
  guest =
    runCommand "cpython-wasi-${version}"
      {
        nativeBuildInputs = [
          unzip
          wasmtime
        ];
      }
      ''
        unzip -q ${archive}
        mkdir -p "$out"
        mv lib LICENSE "$out/"
        wasmtime compile --target x86_64-unknown-linux-gnu -W ${limits} -C cache=n \
          -o "$out/python.cwasm" python.wasm
      '';
  runner = writeShellApplication {
    name = "python-wasi";
    runtimeInputs = [ coreutils ];
    text = ''
      run() {
        env -i ${lib.getExe wasmtime} run --allow-precompiled -C cache=n \
          -W ${limits},timeout=6s \
          -S inherit-env=n,inherit-network=n,tcp=n,udp=n,allow-ip-name-lookup=n \
          --dir ${guest}/lib::/usr/local/lib --env PYTHONHOME=/usr/local \
          ${
            lib.optionalString (guestModules != null) "--dir ${guestModules}::/guest --env PYTHONPATH=/guest"
          } \
          ${guest}/python.cwasm -B -S -P "$@"
      }

      # Read one byte past each limit. Truncated JSON must never count as a result.
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      bound() {
        head -c "$(($2 + 1))" > "$work/$1"
        if (( $(stat -c %s "$work/$1") > $2 )); then
          echo "$1 limit exceeded" >&2
          return 1
        fi
        cat "$work/$1"
      }
      # Both readers must run concurrently and propagate failure through pipefail.
      { run "$@" 2>&1 >&3 | bound stderr 65536 >&2; } 3>&1 | bound stdout 1048576
    '';
  };
in
runCommand "python-wasi-${version}"
  {
    meta = {
      mainProgram = "python-wasi";
      platforms = [ "x86_64-linux" ];
    };
  }
  ''
    export HOST_ONLY=not-for-guests
    echo private > host-file
    python=${lib.getExe runner}
    "$python" - <<'PY'
    import errno, os, sys
    assert sys.platform == 'wasi'
    assert 'HOST_ONLY' not in os.environ
    for path in ('host-file', '/etc/passwd', '/run/docker.sock', '/proc/self/environ'):
        assert not os.path.exists(path)
    import socket
    for kind in (socket.SOCK_STREAM, socket.SOCK_DGRAM):
        try:
            socket.socket(socket.AF_INET, kind)
        except OSError as error:
            assert error.errno == errno.ENOTSUP, error
        else:
            raise AssertionError('guest opened a network socket')
    PY
    reject() {
      if "$python" -c "$1" >result 2>reason; then exit 1; fi
      grep -Eq "$2" reason || { cat reason >&2; exit 1; }
      test ! -s result
    }
    reject 'while True: pass' 'fuel|interrupt|timeout'
    reject 'bytearray(67108864)' 'MemoryError|out of memory'
    reject 'print("x" * 1048576)' 'stdout limit exceeded'
    reject 'import sys; print("x" * 65536, file=sys.stderr)' 'stderr limit exceeded'
    "$python" -c 'import sys; sys.stdout.write("x" * 1048576); sys.stderr.write("x" * 65536)' >result 2>reason
    test "$(wc -c <result)" = 1048576
    test "$(wc -c <reason)" = 65536
    mkdir -p "$out/bin"
    ln -s "$python" "$out/bin/python-wasi"
  ''
