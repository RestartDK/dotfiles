"""Shared checks for rescue, BIOS installation and the separate data mount."""

import json
import os
from pathlib import Path
import platform
import re
import stat
import subprocess
import sys
from uuid import UUID

STATE = Path("/var/lib/geisha")
VOLUME = Path("/srv/geisha")
ROOT_LABEL = "GEISHA_ROOT"
GIB = 1024**3
BIOS_BOOT = "21686148-6449-6e6f-744e-656564454649"


def require(condition, reason):
    if not condition:
        raise SystemExit(f"Geisha storage: {reason}")


def capture(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL).strip()


def protected(path, directory=False):
    info = path.lstat()
    kind = stat.S_ISDIR(info.st_mode) if directory else stat.S_ISREG(info.st_mode) and info.st_nlink == 1
    require(kind and info.st_uid == info.st_gid == 0 and path.resolve(strict=True) == path
            and stat.S_IMODE(info.st_mode) == (0o700 if directory else 0o600),
            f"unsafe owner, mode or link at {path.name}")


def inventory(state):
    protected(state, directory=True)
    path = state / "storage.json"
    protected(path)
    return json.loads(path.read_bytes())


def check_inventory(spec, product, bios):
    require(bios, "legacy BIOS required")
    for key in ("product_uuid", "root_uuid", "data_uuid"):
        value = UUID(spec[key])
        require(str(value) == spec[key] and 0 < value.int < 2**128 - 1, "invalid inventory UUID")
    require(product.lower() == spec["product_uuid"], "wrong machine")
    require(spec["root_uuid"] != spec["data_uuid"], "root and data UUIDs coincide")
    disk = spec["system_disk"]
    require(re.fullmatch(r"/dev/disk/by-(id|path)/[a-zA-Z0-9][a-zA-Z0-9_.:+-]*", disk)
            and re.fullmatch(re.escape(disk) + r"-part[1-9][0-9]*", spec["root_partition"]),
            "expected a stable system disk and its explicit partition")


def device_id(path):
    info = Path(path).stat()
    require(stat.S_ISBLK(info.st_mode), "not a block device")
    return f"{os.major(info.st_rdev)}:{os.minor(info.st_rdev)}"


def check_disks(spec, rows, disk_id, root_id, data_id, *, rescue, prepared=True, detached=False):
    by_id = {row["maj:min"]: row for row in rows}
    disk, root = by_id[disk_id], by_id[root_id]
    require(disk["type"] == "disk" and root["type"] == "part" and root["pkname"] == disk["kname"],
            "wrong system or root ancestry")
    require(37 * GIB <= disk["size"] <= 40 * GIB and 0 < root["size"] < disk["size"]
            and not disk["ro"] and not root["ro"] and not disk["fstype"],
            "unexpected system disk size or layout")
    require(root["uuid"] == spec["root_uuid"] and sum(row["uuid"] == root["uuid"] for row in rows) == 1,
            "wrong or ambiguous root filesystem")
    matches = [row for row in rows if row["uuid"] == spec["data_uuid"]]
    if detached:
        # A missing udev link is not proof of detachment: reject every other
        # whole disk, including unlabelled disks and replacement volumes.
        require(data_id is None and not matches and [r for r in rows if r["type"] == "disk"] == [disk],
                "detach the volume and every other disk before system preparation or installation")
        data = None
    else:
        data = by_id.get(data_id)
        require(data is not None and disk_id != data_id and matches == [data] and data["type"] == "disk"
                and not data["pttype"] and data["fstype"] == "ext4" and 59 * GIB <= data["size"] <= 61 * GIB,
                "expected the separate, unique ext4 data volume")

    others = [row for row in rows if row["pkname"] == disk["kname"] and row is not root]
    targets = [disk, root, *others]
    if data is not None:
        targets.append(data)
    leaves = {dev["kname"] for dev in targets[1:]}
    require(all(row["type"] == "part" for row in others)
            and not any(row["pkname"] in leaves for row in rows), "unexpected holders or partitions")
    if rescue:
        require(not any(any(dev["mountpoints"]) for dev in targets), "target already mounted or in use")
    if not prepared:
        return disk, root, data

    require(root["fstype"] == "ext4" and root["size"] >= 32 * GIB and root["label"] == ROOT_LABEL
            and sum(row["label"] == ROOT_LABEL for row in rows) == 1, "invalid or ambiguous prepared root")
    # Leave space for BIOS embedding, or require a dedicated empty BIOS boot partition.
    if disk["pttype"] == "gpt":
        require(len(others) == 1 and others[0]["type"] == "part" and not others[0]["fstype"]
                and others[0]["parttype"] == BIOS_BOOT and others[0]["size"] >= 1024**2,
                "expected one BIOS boot partition and root")
    else:
        require(disk["pttype"] == "dos" and not others and root["start"] >= 2048,
                "expected BIOS-ready MBR layout")
    return disk, root, data


def partition_table(device):
    return capture("partx", "--show", "--noheadings", "--output", "START,TYPE,SCHEME", device)


def read_layout(disk, rows, table):
    # nixos-enter has /dev and /sys but not the rescue system's udev database.
    # Ask libblkid for the on-disk table and cross-check kernel partition starts.
    partitions = {row["start"]: row for row in rows
                  if row["type"] == "part" and row["pkname"] == disk["kname"]}
    schemes = set()
    for line in table.splitlines():
        start, kind, scheme = line.split()
        partitions.pop(int(start))["parttype"] = kind.lower()
        schemes.add(scheme)
    require(not partitions and len(schemes) == 1, "kernel and on-disk partitions differ")
    disk["pttype"] = schemes.pop()


def probe(spec, *, rescue=False, wait=False, prepared=True, detached=False):
    product = Path("/sys/class/dmi/id/product_uuid").read_text().strip()
    check_inventory(spec, product, not Path("/sys/firmware/efi").exists())
    volume = "/dev/disk/by-uuid/" + spec["data_uuid"]
    if wait:
        capture("udevadm", "wait", "--timeout=30", volume)
    rows = json.loads(capture(
        "lsblk", "--list", "--bytes", "--json", "--properties-by", "blkid", "--output",
        "KNAME,PKNAME,MAJ:MIN,TYPE,SIZE,START,RO,FSTYPE,LABEL,UUID,PTTYPE,MOUNTPOINTS",
    ))["blockdevices"]
    disk_id = device_id(spec["system_disk"])
    if prepared:
        disk = next(row for row in rows if row["maj:min"] == disk_id)
        require(disk["type"] == "disk", "system disk not a whole device")
        read_layout(disk, rows, partition_table(spec["system_disk"]))
    disk, root, data = check_disks(spec, rows, disk_id, device_id(spec["root_partition"]),
                                   None if detached else device_id(volume), rescue=rescue,
                                   prepared=prepared, detached=detached)
    if prepared:
        require(device_id("/dev/disk/by-label/" + ROOT_LABEL) == root["maj:min"], "root label mismatch")
    if not rescue:
        for path in ("/", "/boot"):
            dev = os.stat(path).st_dev
            require(f"{os.major(dev)}:{os.minor(dev)}" == root["maj:min"], "wrong running root or boot")
    return disk, root, data


def check_mount(lines, path, device, writable):
    entries = [fields for fields in map(str.split, lines) if fields[4] == str(path)]
    require(len(entries) == 1, "missing or stacked mount")
    fields = entries[0]
    sep = fields.index("-")
    flags = set(fields[5].split(","))
    fsflags = set(fields[sep + 3].split(","))
    mode = "rw" if writable else "ro"
    require(fields[2:4] == [device["maj:min"], "/"] and fields[sep + 1] == "ext4"
            and mode in flags and mode in fsflags, "wrong mount source, type or mode")
    if path == VOLUME:
        require({"nosuid", "nodev"} <= flags, "unsafe volume mount options")
    if not writable:
        require(fsflags & {"noload", "norecovery"}, "journal replay not disabled")


def verify_mount(path, device, writable):
    require(path.resolve(strict=True) == path, "mount path redirects")
    check_mount(Path("/proc/self/mountinfo").read_text().splitlines(), path, device, writable)


def main(action, argument):
    require(os.geteuid() == 0 and platform.machine() == "x86_64", "requires x86_64 root")
    spec = inventory(STATE)
    stamp = STATE / "grub-package"
    # First GRUB installation runs inside the installer's target chroot. Later
    # updates, like all data consumers, require the verified volume back.
    disk, _, data = probe(spec, wait=action == "prepare", detached=action == "grub" and not stamp.exists())
    if action == "grub":
        # NixOS generates the menu, but only this guarded step may write the MBR.
        if os.getenv("NIXOS_INSTALL_BOOTLOADER") == "1" or not stamp.exists() or stamp.read_text() != argument:
            capture(argument + "/sbin/grub-install", "--target=i386-pc", "--recheck",
                    "--boot-directory=/boot", "/dev/" + disk["kname"])
            stamp.write_text(argument)
    elif action == "prepare":
        if any(data["mountpoints"]):
            # A second consumer can pull this oneshot into an already active mount.
            verify_mount(VOLUME, data, argument == "rw")
            return
        require(not data["ro"] or argument == "ro", "volume not writable")
        require(VOLUME.resolve() == VOLUME and (not VOLUME.exists() or not any(VOLUME.iterdir())),
                "volume would hide files or follow links")
        link = Path("/run/geisha-data-device")
        link.unlink(missing_ok=True)
        link.symlink_to("/dev/disk/by-uuid/" + spec["data_uuid"])
    elif action == "verify":
        verify_mount(VOLUME, data, argument == "rw")
    else:
        raise SystemExit("unknown storage operation")


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError):
        sys.exit("Geisha storage: inventory, device probe or GRUB operation failed")
