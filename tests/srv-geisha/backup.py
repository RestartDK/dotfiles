"""No production inputs, Docker daemon, TCP listeners or remote repository."""

import importlib.util
import json
import os
import subprocess as sp
import sys
import tempfile
import time
import uuid
from pathlib import Path
from unittest import TestCase

spec = importlib.util.spec_from_file_location('backup', sys.argv[1])
backup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(backup)
check = TestCase()
os.umask(0o077)

for unsafe in ('/volume/backups', 'local:/tmp', 's3:http://example.org/bucket',
               's3:https://127.0.0.1/bucket', 's3:https://localhost/bucket'):
    with check.assertRaises(ValueError):
        backup.remote(unsafe)

with tempfile.TemporaryDirectory() as root:
    root = Path(root)
    state = root / 'state'
    work = state / 'stage'
    exports = work / 'exports'
    exports.mkdir(parents=True)
    env = backup.ENV | {
        'RESTIC_REPOSITORY': str(root / 'repo'),
        'RESTIC_PASSWORD': 'isolated-roundtrip',
    }
    backup.run('restic', '--no-cache', 'init', env=env)
    files = {}
    for label in ('rustdesk', 'sparkyfitness', 'umami', 'uploads', 'dokploy', 'binds'):
        folder = root / label
        folder.mkdir()
        sample = folder / 'state file'
        sample.write_bytes(label.encode() + b'\x00\xff')
        files[label] = [str(sample if label == 'binds' else folder)]
    identity = root / 'rustdesk' / 'id_ed25519'
    identity.write_text('synthetic identity')
    device = state.stat().st_dev
    with check.assertRaisesRegex(ValueError, 'RustDesk'):
        backup.inventory_paths(files, True, device)
    identity.with_suffix('.pub').write_text('synthetic public identity')
    with check.assertRaisesRegex(ValueError, 'system-disk'):
        backup.inventory_paths(files | {'binds': [str(root / 'binds')]}, True, device)
    with check.assertRaisesRegex(ValueError, 'empty'):
        backup.inventory_paths(files | {'uploads': []}, True, device)
    paths = backup.inventory_paths(files, True, device)
    mounts = [{'Type': 'bind', 'Source': files['binds'][0]},
              {'Type': 'bind', 'Source': str(identity)}]
    backup.check_system_binds(mounts, paths, device)
    omitted = root / 'other.conf'
    omitted.write_text('also required')
    with check.assertRaisesRegex(ValueError, 'uncovered'):
        backup.check_system_binds([*mounts, {'Type': 'bind', 'Source': str(omitted)}], paths, device)
    alias = root / 'alias'
    alias.symlink_to(root / 'uploads')
    with check.assertRaisesRegex(ValueError, 'unsafe'):
        backup.inventory_paths(files | {'uploads': [str(alias)]}, True, device)

    product_uuid = str(uuid.uuid4())
    inventory = {'data_uuid': str(uuid.uuid4()), 'files': files, 'postgres': {}, 'redis': {}}
    passwords = {'postgres': {}, 'redis': {}}
    with check.assertRaisesRegex(ValueError, 'Dokploy'):
        backup.export_databases(inventory, passwords, exports, True)
    with backup.postgres(None, 'postgres') as (pg, _, sql, options), backup.redis(None) as (sock, cli, _):
        backup.run(*sql, '-c', 'CREATE ROLE app; CREATE TABLE messages (body text); '
                   "ALTER TABLE messages OWNER TO app; INSERT INTO messages VALUES ('survived');",
                   **options)
        backup.run(*cli, 'SET', 'example', 'survived')
        for name in ('sparkyfitness', 'umami', 'dokploy'):
            inventory['postgres'][name] = {
                'socket': str(pg), 'user': 'postgres', 'database': 'postgres',
                'table': 'public.messages',
            }
            passwords['postgres'][name] = ''
        for name in ('dokploy', 'cache'):
            inventory['redis'][name] = {'socket': str(sock)}
            passwords['redis'][name] = ''
        backup.export_databases(inventory, passwords, exports, False)

    # Sources are offline throughout the restore. No local-backend option is
    # exposed by the production entry point. Test the same snapshot/proof code.
    start = int(time.time())
    backup.verify_backup(inventory, env, state, work, None, product_uuid, mounts)
    proof = state / 'restore-proof'
    version, volume, host, snapshot_id, stamp = proof.read_text().split()
    check.assertEqual((version, volume, host), ('v1', inventory['data_uuid'], product_uuid))
    check.assertEqual(proof.stat().st_mode & 0o777, 0o600)
    check.assertGreaterEqual(int(stamp), start)
    check.assertGreaterEqual((state / 'backup-success').stat().st_mtime, start)
    records = json.loads(backup.run('restic', '--no-cache', 'snapshots', '--json', env=env))
    snapshots = {r['tags'][0]: r['id'] for r in records}
    check.assertEqual(snapshot_id, snapshots['geisha-migration'])
    check.assertIn('geisha-evidence', snapshots)
    evidence, = (work / 'evidence').rglob('restore-proof')
    check.assertEqual(evidence.read_bytes(), proof.read_bytes())
    check.assertEqual((work / 'restore' / identity.relative_to('/')).read_bytes(),
                      b'synthetic identity')
    for name in inventory['redis']:
        with backup.redis(None, exports / (name + '.rdb')) as (_, cli, _):
            check.assertEqual(backup.run(*cli, 'GET', 'example'), b'survived\n')

    # A perfectly readable snapshot with invalid database contents is not
    # recovery evidence. Use fresh destinations for each failed restore.
    proof.unlink()
    success = (state / 'backup-success').read_bytes()
    failed = state / 'failed'
    failed.mkdir()
    exports.rename(failed / 'exports')
    inventory['postgres']['sparkyfitness']['table'] = 'public.missing'
    with check.assertRaises(sp.CalledProcessError):
        backup.verify_backup(inventory, env, state, failed, None, product_uuid, mounts)
    check.assertFalse(proof.exists())
    check.assertEqual((state / 'backup-success').read_bytes(), success)
    bad = failed / 'broken.rdb'
    bad.write_bytes(b'REDIS0012corrupt')
    with check.assertRaises(sp.CalledProcessError):
        with backup.redis(None, bad):
            check.fail('accepted corrupt Redis data')
