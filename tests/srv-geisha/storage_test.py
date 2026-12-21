import base64
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
from uuid import UUID

import install
import storage


SPEC = {
    "product_uuid": str(UUID(int=1)),
    "root_uuid": str(UUID(int=2)),
    "data_uuid": str(UUID(int=3)),
    "system_disk": "/dev/disk/by-id/synthetic",
    "root_partition": "/dev/disk/by-id/synthetic-part1",
}


def device(name, number, size, kind="disk", **properties):
    return {
        "kname": name, "pkname": None, "maj:min": number, "type": kind,
        "ro": False, "size": size * storage.GIB, "mountpoints": [None],
        "fstype": None, "label": None, "uuid": None, "pttype": None,
        **properties,
    }


class Storage(unittest.TestCase):
    def setUp(self):
        self.disk = device("system", "8:0", 38, pttype="dos")
        self.root = device("system1", "8:1", 37, "part", pkname="system", start=2048,
                           uuid=SPEC["root_uuid"], label="GEISHA_ROOT", fstype="ext4")
        self.data = device("volume", "8:16", 60, uuid=SPEC["data_uuid"], fstype="ext4")
        self.rows = [self.disk, self.root, self.data]

    def check(self, *rows):
        return storage.check_disks(SPEC, rows or self.rows, "8:0", "8:1", "8:16", rescue=True)

    def test_inventory(self):
        storage.check_inventory(SPEC, SPEC["product_uuid"], True)
        for spec in (SPEC | {"system_disk": "/dev/sda"}, SPEC | {"root_partition": "/dev/sda1"},
                     SPEC | {"data_uuid": SPEC["root_uuid"]}, SPEC | {"product_uuid": SPEC["root_uuid"]}):
            with self.assertRaises(SystemExit):
                storage.check_inventory(spec, SPEC["product_uuid"], True)
        with self.assertRaises(SystemExit):
            storage.check_inventory(SPEC, SPEC["product_uuid"], False)

    def test_original_fedora_disks(self):
        self.root.update(fstype="btrfs", label="fedora")
        boot = device("system2", "8:2", 1, "part", pkname="system")
        self.rows.append(boot)
        with self.assertRaises(SystemExit):
            self.check()
        args = (SPEC, self.rows, "8:0", "8:1", "8:16")
        self.assertEqual(storage.check_disks(*args, rescue=True, prepared=False),
                         (self.disk, self.root, self.data))
        boot.update(mountpoints=["/boot"])
        with self.assertRaises(SystemExit):
            storage.check_disks(*args, rescue=True, prepared=False)

    def test_volume_detached_only_for_system_preparation_and_install(self):
        original = self.root | {"fstype": "btrfs", "label": "fedora"}
        # Initial survey and normal operation must never accept a missing volume.
        for rescue, root in ((True, original), (False, self.root)):
            with self.assertRaises(SystemExit):
                storage.check_disks(SPEC, [self.disk, root], "8:0", "8:1", None,
                                    rescue=rescue, prepared=not rescue)

        for prepared, root in ((False, original), (True, self.root)):
            def detached(*extra):
                return storage.check_disks(SPEC, [self.disk, root, *extra], "8:0", "8:1", None,
                                           rescue=True, prepared=prepared, detached=True)

            self.assertEqual(detached(), (self.disk, root, None))
            self.assertEqual(detached(device("iso", "11:0", 2, "rom")), (self.disk, root, None))
            for unsafe in (self.data, device("unknown", "8:32", 60),
                           device("alias", "7:1", 1, "loop", uuid=SPEC["data_uuid"])):
                with self.assertRaises(SystemExit):
                    detached(unsafe)
            with self.assertRaises(SystemExit):
                detached(device("extra", "8:2", 1, "part", pkname="system", mountpoints=["/boot"]))
        self.assertEqual(self.check(), (self.disk, self.root, self.data))

    def test_bios_layout(self):
        # Exercise util-linux's actual argument and output contract on a
        # synthetic MBR, without touching any block device.
        with tempfile.NamedTemporaryFile() as image:
            image.truncate(16 * 1024**2)
            image.seek(446)
            image.write(struct.pack("<B3sB3sII", 0, b"", 0x83, b"", 2048, 8192))
            image.seek(510)
            image.write(b"\x55\xaa")
            image.flush()
            storage.read_layout(self.disk, self.rows, storage.partition_table(image.name))
        self.assertEqual(self.check(self.data, self.disk, self.root), tuple(self.rows))
        storage.read_layout(self.disk, self.rows, "2048 0x83 dos")
        self.assertEqual(self.check(), tuple(self.rows))
        with self.assertRaises(SystemExit):
            storage.read_layout(self.disk, self.rows, "")
        self.disk["pttype"] = "gpt"
        with self.assertRaises(SystemExit):
            self.check()
        boot = device("system2", "8:2", 1, "part", pkname="system", start=4096)
        storage.read_layout(self.disk, [*self.rows, boot], f"2048 synthetic gpt\n4096 {storage.BIOS_BOOT} gpt")
        self.assertEqual(self.check(*self.rows, boot), tuple(self.rows))
        with self.assertRaises(SystemExit):
            self.check(*self.rows, boot | {"fstype": "ext4"})

    def test_unsafe_disks(self):
        for index, bad in (
            (0, {"size": 60 * storage.GIB}), (0, {"mountpoints": ["/"]}),
            (1, {"pkname": "volume"}), (1, {"uuid": SPEC["data_uuid"]}),
            (1, {"mountpoints": ["[SWAP]"]}), (1, {"label": "other"}), (1, {"start": 63}),
            (2, {"mountpoints": ["/srv/geisha"]}), (2, {"fstype": "xfs"}),
            (2, {"uuid": SPEC["product_uuid"]}), (2, {"size": 38 * storage.GIB}),
            (2, {"type": "part", "pkname": "system"}),
        ):
            with self.subTest(index=index, change=bad), self.assertRaises(SystemExit):
                rows = self.rows.copy()
                rows[index] = rows[index] | bad
                self.check(*rows)
        with self.assertRaises(SystemExit):
            storage.check_disks(SPEC, self.rows, "8:0", "8:1", "8:0", rescue=True)
        for extra in ({"uuid": SPEC["data_uuid"]}, {"label": "GEISHA_ROOT"}, {"pkname": "volume"}):
            with self.assertRaises(SystemExit):
                self.check(*self.rows, device("other", "8:32", 1, **extra))

    def test_read_only_volume(self):
        line = "45 12 8:16 / /srv/geisha ro,nosuid,nodev - ext4 /dev/volume ro,norecovery"
        storage.check_mount([line], storage.VOLUME, self.data, False)
        storage.check_mount([line.replace("ro,", "rw,").replace(",norecovery", "")],
                            storage.VOLUME, self.data, True)
        for mounts in ([], [line, line], [line.replace("8:16", "8:1")], [line.replace(" / ", " /sub ")],
                       [line.replace(",norecovery", "")], [line.replace("ro,", "rw,")],
                       [line.replace(",nodev", "")]):
            with self.assertRaises(SystemExit):
                storage.check_mount(mounts, storage.VOLUME, self.data, False)

    def test_restore_proof(self):
        proof = f'v1 {SPEC["data_uuid"]} {SPEC["product_uuid"]} {"a" * 64} 1000\n'.encode()
        install.check_proof(proof, SPEC, 4600)
        for bad, now in ((proof, 4601), (proof, 999), (proof + proof, 1000),
                         (proof.replace(b"a" * 64, b"a" * 63), 1100)):
            with self.assertRaises(SystemExit):
                install.check_proof(bad, SPEC, now)
        for key in ("product_uuid", "data_uuid"):
            with self.assertRaises(SystemExit):
                install.check_proof(proof, SPEC | {key: SPEC["root_uuid"]}, 1100)

    def test_empty_root_and_seeding(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "root"
            lost = root / "lost+found"
            lost.mkdir(parents=True)
            install.check_empty(root)
            (lost / "recovered").touch()
            with self.assertRaises(SystemExit):
                install.check_empty(root)
            (lost / "recovered").unlink()
            files = {name: Path(tmp) / name for name in install.SEEDS}
            for path in files.values():
                path.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", files[install.HOST_KEY]], check=True)
            pin = Path(str(files[install.HOST_KEY]) + ".pub").read_text()
            files[install.TOKEN].write_text("synthetic\n")
            files[install.REFERENCES].write_text('{"synthetic":true}')
            files[install.BACKUP].write_text(json.dumps({"data_uuid": SPEC["data_uuid"]}))
            files["var/lib/geisha/storage.json"].write_text(json.dumps(SPEC))
            files[install.TAILSCALE].write_text(json.dumps({
                key: base64.b64encode(value).decode() for key, value in {
                    "_machinekey": b"synthetic", "_current-profile": b"profile-test", "profile-test": b"test",
                }.items()
            }))
            install.check_seeds(files, SPEC, pin)
            files["var/lib/geisha/deploy-enabled"] = files[install.TOKEN]
            install.seed(root, files)
            self.assertFalse((root / "var/lib/geisha/deploy-enabled").exists())
            for name in install.SEEDS:
                self.assertEqual((root / name).stat().st_mode & 0o777, 0o600)
            self.assertEqual((root / install.HOST_KEY).read_bytes(), files[install.HOST_KEY].read_bytes())
            with self.assertRaises(SystemExit):
                install.check_empty(root)
            with self.assertRaises(SystemExit):
                install.check_seeds(files, SPEC, "ssh-ed25519 mismatch")
            with self.assertRaises(SystemExit):
                install.check_seeds(files, SPEC | {"data_uuid": SPEC["root_uuid"]}, pin)
            files[install.TAILSCALE].write_text('{"_machinekey":"dGVzdA=="}')
            with self.assertRaises(SystemExit):
                install.check_seeds(files, SPEC, pin)
            files[install.TAILSCALE].write_bytes((root / install.TAILSCALE).read_bytes())
            files[install.TOKEN].write_text("\n")
            with self.assertRaises(SystemExit):
                install.check_seeds(files, SPEC, pin)


if __name__ == "__main__":
    unittest.main()
