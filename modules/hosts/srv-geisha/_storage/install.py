"""Install the exact cached closure on an already prepared, empty system root."""

import base64
from contextlib import contextmanager
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
import time

from storage import capture, inventory, probe, protected, require, verify_mount

BOOTSTRAP = Path("/run/geisha-bootstrap")
HOST_KEY = "etc/ssh/ssh_host_ed25519_key"
TAILSCALE = "var/lib/tailscale/tailscaled.state"
TOKEN = "var/lib/opnix/token"
REFERENCES = "var/lib/geisha/opnix.json"
BACKUP = "var/lib/geisha/backup.json"
SEEDS = (HOST_KEY, TAILSCALE, TOKEN, REFERENCES, BACKUP, "var/lib/geisha/storage.json")


def check_proof(proof, spec, now):
    match = re.fullmatch(rb"v1 (\S+) (\S+) [0-9a-f]{64} ([1-9][0-9]*)\n", proof)
    require(match and match[1] == spec["data_uuid"].encode() and match[2] == spec["product_uuid"].encode()
            and 0 <= now - int(match[3]) <= 3600, "missing, stale or mismatched restore proof")


def check_seeds(files, spec, pin):
    public = capture("ssh-keygen", "-y", "-P", "", "-f", files[HOST_KEY]).split()
    require(public[0] == "ssh-ed25519" and public[:2] == pin.split()[:2], "SSH host key mismatch")
    state = json.loads(files[TAILSCALE].read_bytes())
    # Tailscale's file store holds base64 values. Profile selection varies by
    # version and OS, but a fresh or logged-out store is not a usable seed.
    require(base64.b64decode(state["_machinekey"], validate=True)
            and any(base64.b64decode(value, validate=True) for key, value in state.items()
                    if key.startswith("profile-") or key == "_daemon"), "missing Tailscale identity")
    require(re.fullmatch(rb"\S+\n?", files[TOKEN].read_bytes()), "invalid opnix token file")
    require(json.loads(files[REFERENCES].read_bytes()), "empty opnix references")
    require(json.loads(files[BACKUP].read_bytes())["data_uuid"] == spec["data_uuid"],
            "backup configured for another device")


def check_empty(root):
    for entry in root.iterdir():
        require(entry.name == "lost+found" and not entry.is_symlink() and entry.is_dir()
                and not any(entry.iterdir()), "system root must be empty")


def seed(root, files):
    for name in ("etc", "etc/ssh", "var", "var/lib"):
        (root / name).mkdir()
        (root / name).chmod(0o755)
    for name in ("geisha", "tailscale", "opnix"):
        (root / "var/lib" / name).mkdir(mode=0o700)
    for name in SEEDS:
        with (root / name).open("xb") as target:
            os.fchmod(target.fileno(), 0o600)
            target.write(files[name].read_bytes())


@contextmanager
def mounted(root, spec, partition, *, writable):
    # First inspect without journal replay. Recheck after mounting read-write.
    options = "rw" if writable else "ro,noload,nodev,nosuid,noexec"
    capture("mount", "-t", "ext4", "-o", options, spec["root_partition"], root)
    try:
        verify_mount(root, partition, writable)
        check_empty(root)
        yield
    finally:
        capture("umount", root)


def rescue_only():
    require(os.geteuid() == 0 and platform.machine() == "x86_64" and sys.stdin.isatty()
            and capture("systemd-detect-virt") == "kvm", "requires KVM rescue console")
    for mount, expected in (("/", "tmpfs"), ("/iso", "iso9660"), ("/nix/.ro-store", "squashfs")):
        require(capture("findmnt", "-rnM", mount, "-o", "FSTYPE") == expected,
                "boot the NixOS installer ISO")


def cached_system():
    system = json.loads(capture(
        "nix", "--offline", "--store", "local", "eval", "--json", "--no-update-lock-file",
        ".#nixosConfigurations.srv-geisha.config", "--apply", """cfg: {
          path = cfg.system.build.toplevel.outPath;
          key = cfg.environment.etc."geisha/ssh-host.pub".text;
          writable = cfg.geisha.storage.dataWritable;
        }""",
    ))
    require(system["writable"] is False, "installer requires the read-only migration configuration")
    subprocess.run(["nix", "--offline", "--store", "local", "path-info", "--recursive", system["path"]],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    return system


def install():
    require(sys.argv[1:] in ([], ["--preflight"], ["--preflight-detached"]), "unexpected installer arguments")
    preflight = bool(sys.argv[1:])
    detached = sys.argv[1:] != ["--preflight"]
    rescue_only()
    protected(BOOTSTRAP, directory=True)
    spec = inventory(BOOTSTRAP / "var/lib/geisha")
    disks = probe(spec, rescue=True, prepared=not preflight, detached=detached)
    files = {name: BOOTSTRAP / name for name in SEEDS}
    for path in files.values():
        protected(path)
    proof = BOOTSTRAP / "restore-proof"
    protected(proof)
    check_proof(proof.read_bytes(), spec, int(time.time()))
    system = cached_system()
    check_seeds(files, spec, system["key"])
    if preflight:
        print("Verified machine, restore proof, bootstrap and closure. No disks mounted.")
        print("Only the system disk is present." if detached else "Verified both original disks.")
        return

    # Never recursively clean up a mount point, even when unmount fails.
    root = Path(tempfile.mkdtemp(dir="/run", prefix="geisha-install-"))
    try:
        with mounted(root, spec, disks[1], writable=False):
            print("Verified empty root. The separate data volume is detached.")
        require(input("Type 'install srv-geisha' to write the system disk and BIOS loader: ")
                == "install srv-geisha", "cancelled")
        require(probe(spec, rescue=True, detached=True) == disks, "device inventory changed")
        check_proof(proof.read_bytes(), spec, int(time.time()))
        with mounted(root, spec, disks[1], writable=True):
            seed(root, files)
            check_seeds({name: root / name for name in SEEDS}, spec, system["key"])
            require(inventory(root / "var/lib/geisha") == spec, "inventory changed")
            capture("nixos-install", "--root", root, "--system", system["path"], "--no-channel-copy",
                    "--no-root-passwd", "--option", "substituters", "", "--option", "builders", "")
    finally:
        root.rmdir()
    print("Installation finished. No reboot or deployment was requested.")


if __name__ == "__main__":
    try:
        install()
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError):
        sys.exit("Geisha install failed. Check rescue environment, bootstrap, cached closure and disk state.")
