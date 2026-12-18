# Install Hatchi

This procedure erases both configured internal disks. It does not select the installer USB.

The Hatchi configuration identifies these disks:

- System SSD: `/dev/disk/by-id/ata-LITEON_CV8-8E128-11_SATA_128GB_TW059X3VLOH008BC01G0`
- Data HDD: `/dev/disk/by-id/ata-ST1000LM049-2GH172_WGS2R867`

## Prepare Hatchi

1. Merge the installation PR and update a clean local `main` branch.
2. Boot Hatchi from the NixOS installer in UEFI mode.
3. Set a root password, start SSH, and find Hatchi's address:

   ```bash
   sudo passwd root
   sudo systemctl start sshd
   ip -br addr
   ```

4. Add the Mac's SSH key and confirm root access:

   ```bash
   ssh-copy-id root@<HATCHI_IP>
   ssh root@<HATCHI_IP>
   ```

## Install NixOS

Before erasing disks, prepare the private bootstrap bundle at `~/.local/state/hatchi-bootstrap`. The installer refuses missing or empty files. The bundle must contain the production 1Password service-account token, not the public test fixtures.

From the clean `main` checkout on the Mac, run:

```bash
traitor install srv-hatchi root@<HATCHI_IP> --confirm-destroy
```

`traitor install` accepts no additional installer options. It checks the configured disk identifiers, branch, upstream revision, hardware facts, working tree, and presence of the bootstrap files. It stages the clone at `/home/dkumlin/.config/dotfiles` and the bootstrap at `/var/lib/opnix`, with secret files at mode `0600`. It invokes the pinned `nixos-anywhere` with `#srv-hatchi` and copies both through `--extra-files`. Bootstrap files remain root-owned; the `.config` tree uses UID 1000 and GID 100. The pre-switch check rejects a missing or empty token before bootloader installation, after disk formatting. A rejected token can therefore leave an erased machine without a bootable system.

Disko creates a 1 GiB EFI partition and an ext4 root filesystem on the SSD. It formats the HDD as ext4 and mounts it at `/srv`.

## Verify the installation

After `nixos-anywhere` reboots Hatchi:

1. Remove the installer USB and boot from the SSD.
2. Confirm that SSH works.
3. Confirm that `/srv` is the HDD:

   ```bash
   findmnt / /boot /srv
   lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
   ```

4. Confirm that the host resolves as `srv-hatchi` before the first deployment.
5. Confirm that the provisioned secrets and application services started. Installation copies credentials from the prepared bundle; it does not generate them.

## Recover an interrupted deployment

If SSH is blocked, use Hatchi's local console. A Tailscale ping does not prove that TCP port 22 is allowed.

Inspect the running system and selected system profile:

```bash
readlink -f /run/current-system
readlink -f /nix/var/nix/profiles/system
ls -l /nix/var/nix/profiles/system-*-link
```

If the system profile points to the previous known-good generation, reactivate that generation:

```bash
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
```

This restarts affected services. It does not erase disks or application data. If the selected profile is not the known-good generation, stop and identify the correct generation first. Do not assume that rebooting selects the previous generation.

Verify SSH from the Mac before leaving the console:

```bash
ssh -o StrictHostKeyChecking=yes srv-hatchi hostname
```

## Provision secrets before deployment

The production configuration uses 1Password. It requires the service-account token on Hatchi before activation.

The prepared token is under `~/.local/state/hatchi-bootstrap` on the Mac. It is also backed up in the Homelab item `Hatchi production bootstrap`. Keep it private and outside the repository.

After recovering SSH, copy the token into a private staging directory:

```bash
ssh srv-hatchi 'install -d -m700 ~/hatchi-bootstrap'
scp ~/.local/state/hatchi-bootstrap/token srv-hatchi:~/hatchi-bootstrap/token
ssh -t srv-hatchi
```

On Hatchi, install the token with root ownership:

```bash
sudo install -d -m700 /var/lib/opnix
sudo install -o root -g root -m600 ~/hatchi-bootstrap/token /var/lib/opnix/token
```

Remove the temporary upload after confirming the installed file. Retain the protected backup in 1Password. Never display the token in terminal logs or paste it into chat.

## Runner and cache credentials

The only host secret in the installer bundle is `/var/lib/opnix/token`. Enroll a fresh machine with `sudo tailscale up` and verify its SSH host keys separately. Do not copy another machine's identity.

Before switching, provision the fields named in `dotfiles-private`:

- `hatchiOnepasswordReferences.runnerRegistrationToken`: a fine-grained PAT for `RestartDK/dotfiles` with repository Administration read and write. The NixOS runner handles registration. Do not store an hour-long registration token.
- `hatchiOnepasswordReferences.runnerAccessToken`: a separate read-only contents PAT for `dotfiles-private`.
- `hatchiOnepasswordReferences.cacheSigningKey`: **the original single-line key** from `/var/lib/nix-cache/secret`, including its name. Do not print it or generate a replacement. On a fresh machine, Hatchi checks the embedded public key against the client pin before installing it. A refresh never replaces an installed signing key.

Provision all three before switching. The pre-switch check verifies the local bootstrap token exists and is nonempty, not whether 1Password or GitHub accepts it. Missing vault fields can prevent application startup.

From the Mac, check the deployment before switching:

```bash
traitor deploy srv-hatchi --remote-build --dry-run
```

The pinned deploy-rs ignores the activation script's failure status in dry-activation mode, so exit zero does not prove these checks passed. Inspect the diagnostics before a real deployment. Real activation still rejects failed pre-switch checks.

If the runner is offline, deploy from a trusted checkout on the Mac with `traitor deploy srv-hatchi --remote-build` after the dry run. If the previous generation left the runner stopped, run `sudo systemctl start github-runner-hatchi-deploy` on Hatchi. Verify registration and a successful main push before retiring `/var/lib/gh-runner/token` and `/etc/nix/runner-access-tokens.conf`. Keep them protected until rollback is no longer needed.

### Rotate a runner PAT

Update the matching field in 1Password. opnix refreshes all fields hourly without restarting services. To poll immediately:

```bash
ssh -t hatchi 'sudo systemctl start opnix-secrets-poll.service'
```

The next registration uses the updated PAT. Failed starts retry with backoff. Check `journalctl -u opnix-secrets-poll -u github-runner-hatchi-deploy` for failures. The GitHub-hosted CI token and deploy SSH key stay in GitHub Actions and rotate separately.

## Application credentials

Store service-ready values, not references to other fields. Use an environment file for Cloudflare and Mangy, a CouchDB `[admins]` entry, `ADMIN_USERNAME` and `ADMIN_PASSWORD` lines for Miniflux, and the Miniflux API token for Glance. AdGuard needs a bcrypt password hash and a separate Basic authorization value. qBittorrent needs its complete `@ByteArray(...)` PBKDF2 setting. Preserve Grafana's encryption key when restoring data.

Polling updates the files, not existing database accounts. Change passwords inside applications such as Nextcloud and Grafana too. To regenerate application configuration and restart dependent services, use `sudo systemctl restart opnix-secrets.service` during a maintenance window. This interrupts applications.

## First deployment and recovery access

A dry run does not prove application startup or automatic rollback. Confirm that Hatchi actually receives the address the private input declares as the DNS answer; that answer does not assign the address to an interface. Keep console access available during the first real deployment, particularly when the previous generation was not installed with deploy-rs.

The generation that first contains the deployment account must be activated by a credential that already exists on the host. Run that first activation as root over SSH from the Mac:

```bash
ssh root@srv-hatchi 'nixos-rebuild switch --flake "path:/home/dkumlin/.config/dotfiles#srv-hatchi"'
```

The `path:` prefix is required. Without it, Nix reads the checkout as a Git repository through libgit2, which refuses a repository owned by another user, so a root rebuild cannot evaluate a checkout owned by `dkumlin`.

After that generation is running, `traitor deploy srv-hatchi --remote-build` and CI both authenticate as the deployment account with no password.
