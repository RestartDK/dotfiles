"""Geisha migration (Fedora) and native (NixOS) backup and restore drill."""

import fcntl
import hashlib
import ipaddress
import json
import os
import pwd
import re
import shutil
import socket
import stat
import subprocess as sp
import sys
import tempfile
import time
import uuid
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import urlsplit

STATE = Path('/var/lib/geisha')
SECRETS = Path('/run/geisha-onepassword')
ENV = {'PATH': os.environ['PATH'], 'LC_ALL': 'C', 'HOME': '/nonexistent'}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def run(*args, env=ENV, stdin=sp.DEVNULL, stdout=sp.PIPE, **options):
    # Never inherit RESTIC_*, PG*, proxies or Docker contexts. Never log child
    # output: even diagnostics can contain paths, credentials and row data.
    return sp.run(args, check=True, env=env, stdin=stdin, stdout=stdout,
                  stderr=sp.DEVNULL, **options).stdout


def private(path):
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and info.st_uid == 0 and
            info.st_nlink == 1 and stat.S_IMODE(info.st_mode) in (0o400, 0o600),
            'unsafe inventory or credential file')
    return path.read_text().removesuffix('\n')


def remote(repository):
    require(re.fullmatch(r's3:https://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._/-]+', repository),
            'expected an HTTPS S3 repository')
    endpoint = urlsplit(repository[3:])
    require(endpoint.path.strip('/') and '.' in endpoint.hostname and
            all(ipaddress.ip_address(a[4][0]).is_global for a in
                socket.getaddrinfo(endpoint.hostname, endpoint.port or 443)),
            'expected an off-host repository')


def restic_credentials():
    values = {key: private(SECRETS / ('restic-' + key))
              for key in ('repository', 'password', 'access-key', 'secret-key')}
    require(all(v.strip() and '\n' not in v for v in values.values()), 'invalid credential')
    remote(values['repository'])
    return ENV | {
        'RESTIC_REPOSITORY_FILE': str(SECRETS / 'restic-repository'),
        'RESTIC_PASSWORD_FILE': str(SECRETS / 'restic-password'),
        'AWS_ACCESS_KEY_ID': values['access-key'],
        'AWS_SECRET_ACCESS_KEY': values['secret-key'],
    }


def check_volume(mount, data_uuid):
    require(str(uuid.UUID(data_uuid)) == data_uuid and mount.is_absolute() and
            mount.resolve(strict=True) == mount and mount.stat().st_dev != STATE.stat().st_dev,
            'invalid data volume')
    actual = run('findmnt', '-nr', '-M', mount, '-o', 'FSTYPE,UUID').decode().split()
    require(actual == ['ext4', data_uuid], 'wrong data mount')


def scratch_directory(inventory, mount):
    if 'scratch' not in inventory:
        return '/var/tmp'
    scratch = Path(inventory['scratch'])
    info = scratch.lstat()
    require(scratch == Path('/mnt/geisha-backup') and scratch.resolve() == scratch and
            scratch.is_mount() and info.st_uid == 0 and stat.S_IMODE(info.st_mode) == 0o711 and
            info.st_dev not in (mount.stat().st_dev, STATE.stat().st_dev),
            'expected a separate backup scratch mount')
    return str(scratch)


def inventory_paths(files, migration, system_device):
    required = {'rustdesk', 'sparkyfitness', 'uploads', 'umami'}
    if migration:
        required.update(('dokploy', 'binds'))
    require(required <= files.keys(), 'incomplete application inventory')
    paths = set()
    for group in files.values():
        require(isinstance(group, list) and group, 'empty application inventory')
        for name in group:
            path = Path(name)
            require(path.is_absolute() and path.resolve(strict=True) == path and
                    not STATE.is_relative_to(path) and not SECRETS.is_relative_to(path) and
                    not path.is_relative_to(SECRETS) and
                    (path.is_dir() or path.is_file()), 'unsafe application path')
            paths.add(path)
        require(any((item.is_file() and not item.is_symlink() and item.stat().st_size)
                    for name in group for item in
                    ([Path(name)] if Path(name).is_file() else Path(name).rglob('*'))),
                'application group has no data')
    if migration:
        require(any(Path(p).is_file() and Path(p).stat().st_dev == system_device
                    for p in files['binds']), 'missing system-disk bind file')
    require(any(all((Path(p) / key).is_file() and not (Path(p) / key).is_symlink()
                    and (Path(p) / key).stat().st_size for key in ('id_ed25519', 'id_ed25519.pub'))
                for p in files['rustdesk']), 'missing RustDesk identity')
    return sorted(p for p in paths if not paths.intersection(p.parents))


def check_system_binds(mounts, paths, system_device):
    for mount in mounts:
        if mount['Type'] != 'bind':
            continue
        source = Path(mount['Source']).resolve(strict=True)
        info = source.stat()
        if info.st_dev != system_device or stat.S_ISSOCK(info.st_mode):
            continue
        require(any(source.is_relative_to(path) for path in paths),
                'uncovered system-disk bind mount')


def docker_binds():
    # Include stopped containers. Ask only for mount metadata, never Config.Env.
    containers = run('docker', 'ps', '-aq', '--no-trunc').splitlines()
    require(containers, 'missing Docker inventory')
    records = run('docker', 'inspect', '--type', 'container', '--format', '{{json .Mounts}}',
                  *containers)
    return (mount for line in records.splitlines() for mount in (json.loads(line) or []))


def manifest(paths, root=Path('/')):
    # Scan without following symlinks. Compare content and ownership, not a
    # snapshot listing. Include empty directories and empty files too.
    result = {}
    size = 0

    def add(path):
        nonlocal size
        info = path.lstat()
        mode = info.st_mode
        if stat.S_ISREG(mode):
            size += info.st_size
            with path.open('rb') as stream:
                value = hashlib.file_digest(stream, 'sha256').digest()
        elif stat.S_ISLNK(mode):
            value = os.readlink(path)
        elif stat.S_ISDIR(mode):
            value = None
            for child in path.iterdir():
                add(child)
        else:
            raise ValueError('unsupported file in backup set')
        result[path.relative_to(root)] = (mode, info.st_uid, info.st_gid, value)

    for source in paths:
        add(root / source.relative_to('/'))
    return result, size


def connection(entry, migration, default_port):
    port = entry.get('port', default_port)
    require(type(port) is int and 0 < port < 65536, 'invalid database port')
    prefix = []
    host = '127.0.0.1'
    if migration:
        require(('service' in entry) != ('container' in entry) and 'socket' not in entry,
                'expected one Docker database selector')
        if 'service' in entry:
            selector = 'label=com.docker.swarm.service.name=' + entry['service']
        else:
            selector = 'name=^/' + re.escape(entry['container']) + '$'
        ids = run('docker', 'ps', '--no-trunc', '--filter', selector, '-q').splitlines()
        require(len(ids) == 1, 'expected one running database container')
        pid = int(run('docker', 'inspect', '-f', '{{.State.Pid}}', ids[0]))
        require(pid > 0, 'database container stopped')
        # Enter only its network namespace. Use trusted host dump tools and
        # never send credentials to docker exec or publish a database port.
        prefix = ['nsenter', '--target', str(pid), '--net', '--']
    else:
        require(not {'container', 'service'}.intersection(entry), 'unexpected Docker selector')
        if 'socket' in entry:
            host = entry['socket']
            require(Path(host).is_absolute(), 'expected an absolute socket path')
    return prefix, host, str(port)


def export_databases(inventory, passwords, target, migration):
    required = {'sparkyfitness', 'umami'}
    if migration:
        required.add('dokploy')
        require('dokploy' in inventory['redis'], 'missing Dokploy Redis')
    require(required <= inventory['postgres'].keys(), 'missing PostgreSQL database')
    for kind in ('postgres', 'redis'):
        for name, entry in inventory[kind].items():
            require(re.fullmatch('[a-z0-9_-]+', name), 'invalid database label')
            password = passwords[kind][name]
            if kind == 'postgres':
                prefix, host, port = connection(entry, migration, 5432)
                require(re.fullmatch('[A-Za-z0-9_-]+', entry['database']) and
                        re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*',
                                     entry['table']), 'invalid database or probe table')
                args = ['-w', '-h', host, '-p', port, '-U', entry['user']]
                env = ENV | {'PGPASSWORD': password}
                with (target / (name + '.roles.sql')).open('xb') as roles:
                    run(*prefix, 'pg_dumpall', *args, '--roles-only', '-l', entry['database'],
                        env=env, stdout=roles)
                with (target / (name + '.dump')).open('xb') as dump:
                    run(*prefix, 'pg_dump', *args, '-Fc', '-d', entry['database'],
                        env=env, stdout=dump)
            else:
                prefix, host, port = connection(entry, migration, 6379)
                args = ['-s', host] if host.startswith('/') else ['-h', host, '-p', port]
                if 'user' in entry:
                    args += ['--user', entry['user']]
                run(*prefix, 'redis-cli', *args, '--rdb', target / (name + '.rdb'),
                    env=ENV | ({'REDISCLI_AUTH': password} if password else {}))


@contextmanager
def sandbox(account):
    # PostgreSQL dumps contain executable SQL. Never restore as OS root or
    # into the running application cluster. Both servers listen on sockets only.
    with tempfile.TemporaryDirectory() as tmp:
        options = {'cwd': tmp}
        if account:
            os.chown(tmp, account.pw_uid, account.pw_gid)
            options.update(user=account.pw_uid, group=account.pw_gid, extra_groups=[])
        yield Path(tmp), options


@contextmanager
def server(command, probe, options):
    with sp.Popen(command, env=ENV, stdin=sp.DEVNULL, stdout=sp.DEVNULL,
                  stderr=sp.DEVNULL, **options) as process:
        try:
            deadline = time.monotonic() + 120
            while True:
                require(process.poll() is None and time.monotonic() < deadline,
                        'disposable database startup failed')
                try:
                    if run(*probe, **options).strip() in (b'1', b'PONG'):
                        break
                except sp.CalledProcessError:
                    pass  # The socket is not accepting connections yet.
                time.sleep(0.05)
            yield
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except sp.TimeoutExpired:
                    process.kill()


@contextmanager
def postgres(account, admin='geisha_restore'):
    with sandbox(account) as (tmp, options):
        run('initdb', '-D', 'db', '-U', admin, '--auth-local=trust',
            '--auth-host=reject', '--no-sync', '--locale=C', '-E', 'UTF8', **options)
        db = ['-h', tmp, '-U', admin, '-d', 'postgres']
        psql = ['psql', '-XAt', '-v', 'ON_ERROR_STOP=1', *db]
        with server(['postgres', '-D', 'db', '-F', '-h', '', '-k', tmp],
                    [*psql, '-c', 'SELECT 1'], options):
            yield tmp, db, psql, options


@contextmanager
def redis(account, dump=None):
    with sandbox(account) as (tmp, options):
        if dump:
            target = tmp / 'dump.rdb'
            shutil.move(dump, target)
            if account:
                os.chown(target, account.pw_uid, account.pw_gid)
            report = run('redis-check-rdb', target, **options)
            count = re.search(rb'(\d+) keys read', report)
            require(count, 'missing Redis key count')
        sock = tmp / 'redis.sock'
        cli = ['redis-cli', '-s', sock, '--raw', '-e']
        with server(['redis-server', '--port', '0', '--unixsocket', sock, '--save', '',
                     '--appendonly', 'no', '--dbfilename', 'dump.rdb',
                     '--repl-diskless-sync-delay', '0'], [*cli, 'PING'], options):
            if dump:
                info = run(*cli, 'INFO', 'persistence', **options)
                counts = re.findall(rb'rdb_last_load_keys_(?:loaded|expired):(\d+)', info)
                require(len(counts) == 2 and sum(map(int, counts)) == int(count[1]),
                        'restored Redis key count mismatch')
            yield sock, cli, options


def recover(inventory, exports, account):
    for name, entry in inventory['postgres'].items():
        with postgres(account) as (_, db, psql, options):
            with (exports / (name + '.roles.sql')).open('rb') as roles:
                run(*psql, stdin=roles, stdout=sp.DEVNULL, **options)
            with (exports / (name + '.dump')).open('rb') as dump:
                run('pg_restore', '--exit-on-error', *db, stdin=dump, **options)
            schema, table = entry['table'].split('.')
            query = f'SELECT 1 FROM "{schema}"."{table}" LIMIT 1'
            require(run(*psql, '-c', query, **options).strip() == b'1',
                    'restored PostgreSQL probe table is empty')
    for name in inventory['redis']:
        with redis(account, exports / (name + '.rdb')) as (_, cli, options):
            require(run(*cli, 'DBSIZE', **options).strip().isdigit(), 'Redis query failed')


def snapshot(env, tag, paths, destination):
    expected, size = manifest(paths)
    require(shutil.disk_usage(destination.parent).free > size + 256 * 1024**2,
            'insufficient space to restore snapshot')
    output = run('restic', '--no-cache', 'backup', '--json', '--host', 'srv-geisha',
                 '--tag', tag, *paths, env=env)
    summary = json.loads(output.splitlines()[-1])
    snapshot_id = summary['snapshot_id']
    require(summary['message_type'] == 'summary' and re.fullmatch('[0-9a-f]{64}', snapshot_id),
            'expected full restic snapshot ID')
    run('restic', '--no-cache', 'restore', snapshot_id, '--target', destination, '--verify',
        env=env, stdout=sp.DEVNULL)
    require(manifest(paths, destination)[0] == expected, 'restored file content or metadata changed')
    return snapshot_id


def verify_backup(inventory, env, state, work, account, product_uuid, mounts):
    exports = work / 'exports'
    (exports / 'inventory.json').write_text(json.dumps(inventory))
    print('Backing up and verifying restored files', flush=True)
    tag = 'geisha-migration' if product_uuid else 'geisha-native'
    paths = inventory_paths(inventory['files'], bool(product_uuid), state.stat().st_dev)
    if product_uuid:
        check_system_binds(mounts, paths, state.stat().st_dev)
    require(not any(work.is_relative_to(p) for p in paths), 'backup set includes scratch')
    snapshot_id = snapshot(env, tag, [*paths, exports], work / 'restore')
    print('Testing database recovery', flush=True)
    recover(inventory, work / 'restore' / exports.relative_to('/'), account)
    # Keep publication atomic even when the restore used another filesystem.
    with tempfile.TemporaryDirectory(dir=state) as publish:
        if product_uuid:
            proof = Path(publish) / 'restore-proof'
            proof.write_text(f"v1 {inventory['data_uuid']} {product_uuid} {snapshot_id} {int(time.time())}\n")
            proof.chmod(0o600)
            snapshot(env, 'geisha-evidence', [proof], work / 'evidence')
            proof.replace(state / 'restore-proof')
        stamp = Path(publish) / 'backup-success'
        stamp.write_text(f'{int(time.time())}\n')
        stamp.replace(state / 'backup-success')


def main():
    os.umask(0o077)
    require(os.geteuid() == 0 and sys.argv[1:] in ([], ['--native']), 'invalid invocation')
    migration = not sys.argv[1:]
    info = STATE.lstat()
    require(info.st_uid == 0 and info.st_mode == stat.S_IFDIR | 0o700, 'unsafe state directory')
    with (STATE / 'backup.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        (STATE / 'restore-proof').unlink(missing_ok=True)
        inventory = json.loads(private(STATE / 'backup.json'))
        mount = Path(inventory['data_mount']) if migration else Path('/srv/geisha')
        check_volume(mount, inventory['data_uuid'])
        product_uuid = None
        if migration:
            product_uuid = str(uuid.UUID(Path('/sys/class/dmi/id/product_uuid').read_text().strip()))
            docker_root = Path(run('docker', 'info', '-f', '{{.DockerRootDir}}').decode().strip())
            require(docker_root.stat().st_dev == mount.stat().st_dev, 'Docker data volume mismatch')
        env = restic_credentials()
        account = pwd.getpwnam('geisha-restore')
        passwords = json.loads(private(SECRETS / 'backup-databases'))
        tempfile.tempdir = scratch_directory(inventory, mount)
        with tempfile.TemporaryDirectory() as work:
            work = Path(work)
            exports = work / 'exports'
            exports.mkdir()
            print('Exporting databases', flush=True)
            export_databases(inventory, passwords, exports, migration)
            verify_backup(inventory, env, STATE, work, account, product_uuid,
                          docker_binds() if migration else ())


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, sp.SubprocessError) as error:
        # Omit exception text. It can contain private values or command arguments.
        sys.exit(f'Geisha backup failed ({type(error).__name__})')
