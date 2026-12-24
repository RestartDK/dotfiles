# RestartDK dotfiles

One flake describes every machine I run, and the tool config those machines read.

```mermaid
flowchart TB
  subgraph repo["this repo, one flake"]
    flake["flake.nix"]
    modules["modules/<br/>one file per feature"]
    config["config/<br/>canonical tool config"]
  end

  generation["one generation per machine"]
  flake --> generation
  modules --> generation
  config -->|"copied into the store at build time"| generation

  generation --> server["server<br/>headless NixOS, deployed from CI"]
  generation --> laptop["laptop I work on<br/>nix-darwin, rebuilt locally"]
  generation --> managed["managed machine<br/>Home Manager only"]

  subgraph layers["three layers on every machine"]
    direction LR
    canonical["canonical<br/>read-only, from the store"]
    local["local<br/>mine, writable, untracked"]
    state["state<br/>tool-written, never managed"]
  end
  server --> layers
  laptop --> layers
  managed --> layers
```

## The three layers

| Layer | Owned by | A change takes effect |
| --- | --- | --- |
| canonical | Nix, from `config/` | on rebuild or deploy |
| local | me, on the machine, untracked | immediately |
| state | the tool itself | never managed |

Nix owns the canonical layer, and a path Nix owns is never writable. The tool owns the state layer, and a path a tool writes is never managed. The local layer sits between them, and it is where work in progress goes without a rebuild and without a pull request:

```text
~/.config/zsh/local.zsh             sourced last by the generated zshrc
~/.config/nvim/lua/local/init.lua   loaded by config/nvim/init.lua
~/.agents/skills/<name>/            a local skill beside the canonical ones
<project>/.pi/settings.json         a project-scoped pi override
```

Directories that hold config are linked recursively, so the target is a real directory whose entries are store symlinks and a local file can sit beside them. `tests/live-checkout.sh` fails when delivered config reads the authoring checkout or reaches outside the store with an out-of-store symlink.

## Changing something

```bash
./bin/traitor re
./bin/traitor check
./bin/traitor deploy hatchi --remote-build
./bin/traitor update
./bin/traitor rollback
```

On Nana and Framework, use `traitor re` for checkout changes. For queued Omarchy
picks, use **Apply changes** or `nixarchy apply`. Nixarchy stages its generated
files in `hosts/<hostname>/` and runs the same `traitor re` with its progress
display and logs. Review `git diff --cached` before committing. A failed build
leaves the picks staged for correction.

Keep handwritten modules in `modules/`, not the generated directory. Apply
stops on conflicting checkout edits or custom menu code. A rebuild refreshes
unchanged menu files from Git and leaves pending choices alone.

Raw rebuilds work when the wrapper is not available:

```bash
sudo nixos-rebuild switch --flake .#<host>
darwin-rebuild switch --flake .#<host>
```

The Nix code follows the [dendritic pattern](https://github.com/mightyiam/dendritic). Each feature under `modules/` is a top-level flake-parts module discovered by import-tree. Share configuration through options, not relative imports or special arguments. A host may use its own assets or shared files, but must get another host's assets through an option. `nix run .#dendritic -- modules` runs the same syntax rules as the pre-commit hook. CI also checks import-tree discovery and the evaluated module registry. See `modules/flake/dendritic.nix` for exact exceptions. Review feature ownership and the need for enable switches separately.

`modules/hosts/` composes each machine and `nix flake show` lists them. A machine that only consumes config needs no checkout. `traitor sync` rebases a checkout on the machines that author it, and is run by hand.

## Fleet commands

`fleet run all` includes the current computer and managed hosts that opt in with `my.host.fleet.enable = true`. Set `my.host.fleet.alias` if the SSH alias differs from the hostname. Framework, Hatchi and Nana opt in. Both MacBooks can run commands locally without becoming remote targets. Titan and Titan-2 remain SSH-only. VPS hosts cannot participate.

`fleet list` shows the inventory. Membership does not grant deployment access or change which systems CI evaluates.

## CI and deployment

`modules/deploy/homelab.nix` owns the default deploy-rs targets, Hatchi and Nana. `modules/deploy/vps.nix` owns the separate VPS group. Adding an SSH alias does not add a fleet member. Laptops update separately.

Both groups verify pull requests and pushes to `main`. Only a successful same-repository push to `main` can start its group's rollout. Manual verification cannot deploy. The planner compares each enabled host's NixOS system output with its last healthy GitHub deployment, not the files touched or the previous commit. No history means an initial rollout for enabled hosts. Subsequent unchanged outputs skip SSH, including Wake-on-LAN. A failed rollout does not advance that host's baseline.

The workflow summary shows why each host was selected or skipped. The baseline records what CI last verified, not the live state after a manual rollback or a runtime secret rotation. Use `traitor deploy hatchi`, `traitor deploy nana` or `traitor deploy geisha` to target one host explicitly. The full `srv-` names work too. Homelab `--dry-run` uses deploy-rs remote dry activation. VPS `--dry-run` builds and verifies the candidate locally without SSH or activation.

### Laptop upgrades

After CI passes on a push to `main`, an independent job fast-forwards `stable` to the tested commit. Personal laptops pull `github:RestartDK/dotfiles/stable` without changing the branch, files or staging area in your checkout. Automatic upgrades can replace a locally applied generation.

- Framework runs `nixos-upgrade.service` on boot, resume, network reconnect and every two hours while awake. It switches without rebooting. Run `sudo systemctl start --no-block nixos-upgrade.service` to check now, or `journalctl -u nixos-upgrade.service` to see results.
- The personal MacBook runs `darwin-rebuild switch` daily at 04:30 or on wake after a missed run. See `/var/log/auto-upgrade.log`. The work MacBook stays manual.

For first setup, give each laptop's 1Password service account access to a read-only GitHub token for `dotfiles-private` and `mangy`. Set `personalSecretReferences.autoUpgradeGithubToken` in `dotfiles-private` to the 1Password reference and update the private input. Once CI publishes `stable`, run `traitor re` from an up-to-date `main` checkout on each personal laptop.

## Geisha SSH access

Run `ssh geisha` or `ssh srv-geisha` on Nana or a Mac to log in as `dkumlin` over Tailscale. The Macs use the Geisha key in 1Password. Only Nana's tailnet address can use the shared homelab key on Geisha.

For an administrative shell use `ssh root@geisha`. On Fedora, run `nix build .#geisha-nana-root-key` on the Mac and append the single line from `result` to Geisha's `/root/.ssh/authorized_keys` once. Keep the existing Mac key. On NixOS, `root` and `dkumlin` each accept the Mac key and the same Nana-only grant. The latter allows a terminal but disables SSH forwarding on both accounts. Use a Mac for SSH tunnels.

If Geisha's SSH host key changes, verify the new key independently before updating `hosts.geisha` in `dotfiles-private`.

## Geisha migration and deployment

The portfolio is a separate static release. With read access to `RestartDK/dk-website`, run `./bin/traitor update website` and `nix build --no-link .#checks.x86_64-linux.srv-geisha-website` to check a new version. Review the lock change before deploying. `geisha.website.enable` is off during migration. Enabling it serves `danielkumlin.com` without starting a website process, database or any of the linked projects.

Geisha is not a homelab target. `vps.srv-geisha.autoDeploy` is off and `deployKey` is null. Keep both that way through migration. There is no automation account while the key is unset.

Run `./bin/traitor verify geisha` from an x86_64-linux checkout with KVM for all four checks, or select one. None contacts the VPS:

- `./bin/traitor verify srv-geisha policy` checks access, deployment refusals, synthetic disk layouts, installer proof validation and backup inventory coverage.
- `./bin/traitor verify srv-geisha storage-vm` tests guarded mounts and recovery in a disposable NixOS VM with KVM.
- `./bin/traitor verify srv-geisha services-vm` tests Caddy and the full Restic recovery drill: Fedora proof, native uploads, denied deletes, database restores without the sender, retention and alerts.
- `./bin/traitor verify srv-geisha closures` builds the system and checks its isolated deploy-rs profile.

### Backups on Hatchi

Geisha sends encrypted Restic snapshots to Hatchi over Tailscale. No public listener, cloud bucket or credentials for another machine are needed. The receiver is **off** until the private input supplies `geishaRecovery`. Enabling it is a separate, reviewed Hatchi change. Do not start migration before then.

1. Check `/srv` capacity for retained backups, a full temporary restore and a disposable database cluster. Restrict the tailnet policy to Geisha reaching Hatchi on TCP 8000. Create a dedicated TLS certificate with Hatchi's Tailscale IPv4 address in its IP SAN and a bcrypt htpasswd record for only `geisha`. Give Hatchi's OpNix account four private field references in `geishaRecovery`: `cert` (PEM chain), `key` (PEM private key), `htpasswd` and `password` (independent repository recovery password). These are references, never literal values. The last file is root-only. Keep the receiver's keys and recovery password off Geisha.
2. After an approved Hatchi rollout, verify `/srv` is mounted and `restic-rest-server.socket` is listening only on the tailnet device. Start that socket once if the device predates enablement. Initialize the repository locally as `restic` under `/srv/restic/geisha` using the recovery password. Use `restic key add` locally to add a separate repository password for Geisha. Use protected files or prompts, not command-line secrets. Escrow the recovery password independently of both systems. With the sender credentials confirm a test backup and restore, and that deletion is denied.
3. Geisha uploads nightly at 02:00 UTC with up to 30 minutes of jitter. Hatchi's `geisha-verify.service` restores the latest native snapshot at 06:00 UTC without contacting Geisha. It compares files and loads PostgreSQL and Redis on isolated sockets. `geisha-prune.service` requires a successful drill and applies a 30-day window plus 12 monthly snapshots on Sundays to **native snapshots only**. Never expire migration or evidence snapshots automatically.
4. Hatchi alerts on missing or stale **snapshot time**, not just the time of the last test. A home outage can interrupt backups. Monitor Hatchi independently, route alerts before cutover, and test again after network or certificate changes. With no third copy, losing Hatchi also loses backup history.

### Geisha credentials

Geisha uses sops-nix, not a 1Password token. The base host builds without secrets for review. Installation and deployment require encrypted backup credentials. Each enabled application also needs its own file. Hatchi's receiver still uses OpNix.

1. Prepare three independent age identities: Daniel's editor, Geisha and offline recovery. Generate each on its intended trusted device with `age-keygen -o` and a private path **outside the checkout**. Verify the public recipients out of band. Only Geisha's private key belongs on the VPS. Never reuse an SSH key.
2. Run `nix develop` in a clean checkout before editing. From the repo root, run `geisha-secrets init "$DANIEL_PUBLIC" "$GEISHA_PUBLIC" "$RECOVERY_PUBLIC"` once. Review `.sops.yaml`. Each of the three recipients can decrypt independently.
3. Run `sops edit modules/hosts/srv-geisha/backup.yaml` with an editor that keeps temporary files, backups and history private. Use the five filenames below as top-level string keys. Encode `backup-databases` as one JSON string and `restic-ca` as a PEM block scalar. Remove example fields and comments. See [application keys](modules/hosts/srv-geisha/apps/recovery.md#secret-delivery) for `services/<app>.yaml`.
4. Run `geisha-secrets check` before staging, then `geisha-secrets check --staged`. Commit only the public policy and ciphertext. File names, keys, recipients and history are public. The checks inspect structure, not authenticity. Test decryption with each intended identity separately, directing output to `/dev/null`. The installer verifies the dedicated host identity and decrypts the backup file offline.
5. Rotate values with `sops edit`, then deploy and verify the affected services. When replacing a recipient, review the public policy, run `sops updatekeys` on every affected file and rotate the data keys with `sops rotate -i`. Removing a recipient cannot revoke access to prior commits. Replace any exposed credentials at their source too.

### Recovery gate on Fedora

Do not prepare the system disk until a final off-host restore drill passes, with a working provider console, an independent rollback image of Fedora and a verified recovery copy of the SSH host key and Tailscale state. Keep the original data volume intact. Rehearse on isolated storage first.

1. Stage root-only files `restic-repository` (`rest:https://<Hatchi-tailnet-IPv4>:8000/geisha/`), `restic-ca` (trusted PEM certificate for that endpoint), `restic-rest-password` (HTTP credential), `restic-password` (Geisha's repository password) and `backup-databases` in `/run/secrets/geisha`. The database file maps `postgres` and `redis` to objects keyed by inventory name with password strings as values. Never put plaintext in Git or Nix.
2. Keep `/var/lib/geisha` mode 0700 and `backup.json` inside it mode 0600, all root-owned. Record `data_uuid`, `data_mount` and the maps below. The drill rejects uncovered bind sources on the state directory's filesystem, including stopped containers. Independently reconcile **all** persistent mounts, other filesystems, inactive services and additional databases against the inventory.
   - `postgres`: entries `dokploy`, `sparkyfitness`, `umami`. Each needs `user`, `database`, `table` (a populated, schema-qualified probe table), and exactly one of `service` (Swarm) or `container`. Set `port` for a non-default port. Allow role and database dumps.
   - `redis`: at least `dokploy`, with the same container selector, optional `user` and `port`, and replication permission for the RDB export.
   - `files`: nonempty arrays of absolute paths for `rustdesk` (directory containing the identity pair), `sparkyfitness`, `uploads`, `umami`, `dokploy` (including configuration, credentials and state) and `binds` (enumerate system-disk bind files). Include every file needed for recovery, not live database directories in place of logical exports.
3. Use trusted Fedora tools: Bash, jq, GNU coreutils, findutils, grep, sed, diffutils, iproute2, Docker CLI, util-linux, restic 0.18+, PostgreSQL 18 and Redis 8 clients and servers. Provide a nonlogin `geisha-restore` user and space for a full restore plus exports and a disposable database cluster. Stop application writes, leave databases running, and keep writers stopped through final shutdown. From a trusted checkout as root run `bash -p modules/hosts/srv-geisha/migration/backup.sh`. Require a fresh `restore-proof`, not just an uploaded snapshot. On Hatchi require `geisha-migration@<full-snapshot-id>.service` to pass for that exact proof before touching disks. A failed or expired drill blocks installation. Keep the encrypted snapshot and evidence independently of later native backups.

If the system disk lacks space, set `scratch` to `/mnt/geisha-backup` on a separate protected temporary filesystem (root-owned mountpoint, mode 0711). Never use the data volume as scratch. For recovery, select the full `geisha-migration` snapshot ID from the proof, not `latest`. Restore with `restic restore` to an empty isolated target with `--verify`. Files keep their absolute paths below that target. The temporary `exports` directory contains the inventory, role SQL, custom PostgreSQL dumps and Redis RDBs. Recover roles before restoring databases into fresh clusters. Validate the probe tables, Redis contents, RustDesk identity and uploads before redirecting traffic. Keep the original encrypted migration snapshot even after `geisha-native` backups start.

### Rescue and first boot

Use a local virtual or serial console on a trusted x86_64 NixOS installer ISO booted in legacy BIOS mode. SSH and terminal multiplexers use pseudo-terminals and will be rejected. Use a clean `main` matching `origin/main`, with Bash, util-linux, Git, flakes, the pinned sources and verified system closure cached locally. No remote installer, automatic partitioning or formatting is provided.

- Prepare `/run/geisha-bootstrap` and its `var/lib/geisha` and `var/lib/sops-nix` subdirectories as root, mode 0700. Use regular root-owned 0600 files: `restore-proof` from the drill (valid for one hour), `etc/ssh/ssh_host_ed25519_key`, `var/lib/tailscale/tailscaled.state` from the stopped machine, Geisha's dedicated age identity at `var/lib/sops-nix/key.txt`, and `var/lib/geisha/{storage,backup}.json`. Never run two copies of the same Tailscale identity.
- `storage.json` records actual lowercase `product_uuid` (DMI), `data_uuid`, `root_uuid`, and stable `system_disk` and `root_partition` paths under `/dev/disk/by-id` or `/dev/disk/by-path`. Verify the original devices independently. With both disks inactive, run `./bin/traitor install srv-geisha --preflight` **before** any external system-disk preparation. Stop on any mismatch.
- After separate cutover approval, detach the data volume and any other disks. Keep the original root partition untouched until `./bin/traitor install srv-geisha --preflight-detached` confirms the original system disk is the only disk present and the proof is still valid. Never repartition or format the data volume.
- Keep the volume detached through external system-only preparation and installation. Supply an empty ext4 root of at least 32 GiB labelled `GEISHA_ROOT` on a BIOS-ready disk (single MBR partition starting at sector 2048 or later, or GPT root plus an empty BIOS boot partition of at least 1 MiB). On the existing Fedora GPT, preserve the unmounted 64 MiB VFAT ESP (14) and BIOS boot partition (15). No repartitioning is needed. Update only the root partition path and UUID in the inventory. `./bin/traitor install srv-geisha --confirm-install` checks disk isolation, identity, layout, proof and seeds before prompting and again checks isolation before writing. It does not reboot. Reattach the original data volume before first boot. Only the matching ext4 filesystem passes the mount guard.
- Check `sops-install-secrets.service` and the root-only files under `/run/secrets/geisha` without printing them. For native `backup.json` use the same volume UUID, rebase paths to `/srv/geisha`, replace container selectors with local ports or `socket` paths, and remove retired Dokploy sources only after recovery. Keep the `redis` map even if empty.
- Before enabling deployment, check pinned logins as `root` and `dkumlin` from both clients in a second session, Rex, the console recovery path, firewall, `geisha-data.service` and secret provisioning. The data volume starts read-only without journal replay. Data consumers must bind to and start after both `srv-geisha.mount` and `geisha-data.service`. Writes require separate review of `geisha.storage.dataWritable`, a clean filesystem and a controlled remount. No app is enabled by the base host.

### Registering a Geisha service

Each service owns its endpoints under `geisha.sites.<fqdn>`. Set `extraConfig` to Caddy handlers and list any `serverAliases` on the same site. Names must be unique, lowercase FQDNs. Omit `logFormat` for the native access log or set it to `null` to disable logging.

- `tailnet` (default): point private DNS for the name and every alias at Geisha's Tailscale address. Verify the Caddy root certificate fingerprint over a trusted channel and install only that public certificate in each client's trust store before use. Never distribute the CA private key. Non-tailnet clients cannot reach handlers, even through an alias.
- `public`: explicitly allow internet traffic with automatic HTTPS.
- `internal`: no Caddy route. Keep the service on loopback or a local socket.

Register probes and units through `server.monitoring.http`, `.tcp` and `.units`. Declare the logical inventory names a service needs in `geisha.backup.postgres`, `.redis` and `.files`. The native backup rejects missing groups. Each file group must include a nonempty regular file. Paths, database connection details and secrets stay in the private runtime inventory and secret files.

### Subsequent releases

Only after acceptance, provision `/var/lib/geisha/deploy-enabled` on the target as a regular root-owned 0600 file containing `srv-geisha`. Remove it to lock deployments. From a clean, synchronized `main`, run `./bin/traitor deploy geisha` and type `srv-geisha` at the prompt. It builds locally, pins SSH, checks the remote marker before copying and during activation, and uses deploy-rs rollback. Keep the previous generation and console access until health checks pass. The two authorized administrator keys have passwordless sudo; the shared key is source-restricted.

Caddy handles automatic HTTPS for named app virtual hosts. Its health endpoint, Prometheus and both exporters listen only on loopback. Inspect `/alerts` on local port 9090 over a Mac SSH tunnel. Blackbox probes Caddy and the tailnet SSH port. Geisha reports the last successful upload; Hatchi reports the time of the last snapshot it successfully restored. Both alert after 30 hours. Require a manual `geisha-backup.service` run on Geisha and `geisha-verify.service` on Hatchi after importing application data. Configure independent external uptime and alert delivery before relying on local monitoring for outages.

### Enabling automatic VPS deployment

After cutover and recovery acceptance, use two reviewed changes:

1. Configure the `vps-deploy` GitHub environment for protected `main` only. Provide a dedicated `VPS_SSH_PRIVATE_KEY`, `VPS_TS_OAUTH_CLIENT_ID` and `VPS_TS_AUDIENCE`. Limit the `tag:vps-deploy` workload identity to SSH on this host. Pin the matching Ed25519 public key in the private input and set `vps.srv-geisha.deployKey` to that file via `config.private.sshPublicKeys`. This provisions a root-equivalent `vps-deploy` account, not the homelab or operator identity. Leave `autoDeploy` false, apply manually and verify the account and rollback path.
2. Set `autoDeploy = true` in `modules/hosts/srv-geisha/vps.nix`. The first successful VPS verification on `main` can now deploy. Each group queues its own rollouts so a new plan cannot race an earlier deployment. The workflow rechecks the revision and last healthy output before using deployment credentials. The host unlock and data guard still apply. A successful activation must match the planned system and pass the unit checks before recording success.

Remove the host unlock to stop future activations immediately. Set `autoDeploy = false` to stop scheduling them. Removing `deployKey` also requires a manual release to remove the account.

## Waking Nana

Keep Nana plugged in and connect Ethernet to the Intel port (`enp6s0`). In the ASUS BIOS, enable **Advanced → APM Configuration → Power On By PCI-E** and disable **ErP Ready**. Apply the NixOS configuration while Nana is on before testing wake from shutdown.

Run `ssh hatchi wake-nana` or turn on **Nana** in Home Assistant. The switch checks reachability with ping and does not shut the PC down. In `dotfiles-private`, update `hosts.nana.mac` if you change Ethernet ports and `network.broadcast` if the LAN broadcast address changes.

The deploy workflow sends one wake request if it cannot SSH into Nana, then waits up to three minutes for SSH before deploying. It leaves Nana on.

## Runtime secrets

Hatchi reads its 1Password service account token from `/var/lib/opnix/token`. Keep the runner registration PAT separate from the read-only PAT for private flake inputs. Back up the original Nix cache signing key in 1Password. Hatchi restores it only if the local key is missing.

Hatchi refreshes credentials hourly. Run `sudo systemctl start opnix-secrets-poll.service` on Hatchi to refresh sooner without interrupting jobs. The runner uses the new PAT at its next registration.

On each Mac, Nana and Framework, use a separate read-only 1Password service account with access to the required vault. Never provision these tokens on Cobb machines. Pipe the service-account token, not an API key, into `sudo opnix token set` after `sudo -v`. This writes `/etc/opnix-token`.

After rotating credentials, run `sudo launchctl kickstart -k system/org.nixos.opnix-secrets` on macOS or `sudo systemctl restart opnix-secrets.service` on Nana and Framework. Check `~/.opnix-openrouter-api-key` is nonempty and mode `0400` without printing it. Mint Nana's Mangy key in Mangy before updating its 1Password field. Removing a profile does not revoke tokens or erase cached keys.

## Rules

- Do not commit secrets, tokens, private keys, sessions, logs, caches, or generated state.
- Add new Nix files with `git add` before rebuilding; flakes only see tracked files.
- Put a machine-specific tweak in a local layer, never in a second copy of a tracked path.
