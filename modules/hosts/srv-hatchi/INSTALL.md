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

- `hatchiInfrastructureReferences.runnerRegistrationToken`: a fine-grained GitHub PAT for `RestartDK/dotfiles` with repository Administration read and write. Do not save an hour-long registration token here.
- `hatchiInfrastructureReferences.cacheSigningKey`: **the original single-line key** from `/var/lib/nix-cache/secret`, including its name. Transfer it directly to the vault over a protected channel. Do not print it or generate a new key. Clients trust the existing public key.
- `hatchiOnepasswordReferences.runnerAccessToken`: the existing read-only contents PAT for `dotfiles-private`. This is not the registration PAT.

The pre-switch check fetches the application and infrastructure fields into private staging, checks for empty files, verifies the signing key against the client pin and tests both PATs for read access. It requires working DNS, 1Password and GitHub. It does not create a runner or prove registration write access.

From the Mac, check the deployment before switching:

```bash
traitor deploy srv-hatchi --remote-build --dry-run
```

The pinned deploy-rs ignores the activation script's failure status in dry-activation mode, so exit zero does not prove these checks passed. Inspect the diagnostics before a real deployment. Real activation still rejects failed pre-switch checks.

If the runner is offline, deploy from a trusted checkout on the Mac with `traitor deploy srv-hatchi --remote-build` after the dry run. Verify `systemctl status github-runner-hatchi-deploy` and a successful main push before retiring the legacy `/var/lib/gh-runner/token` and `/etc/nix/runner-access-tokens.conf` files. Keep them protected until rollback is no longer needed.

### Rotate a runner PAT

Update the matching 1Password field. Hatchi refreshes the three infrastructure fields at boot and hourly. To fetch them immediately:

```bash
ssh -t hatchi 'sudo systemctl start hatchi-credentials.service'
```

This does not restart applications or interrupt a running job. Nix reads the private input credential from `/run/hatchi-credentials/nix.conf`. Each new runner process exchanges the root-only PAT for a short-lived registration token. Failed starts retry with backoff. The signing key persists across reboots so an unavailable vault does not remove a working cache key.

Check `journalctl -u hatchi-credentials -u github-runner-hatchi-deploy` for failures. Enable GitHub Actions failure notifications for the `Hatchi credential health` workflow. It checks for stale refreshes and PATs within 14 days of expiration when GitHub reports an expiry. A separate GitHub-hosted schedule checks for stalled probes and Actions PAT failures.

### Sync GitHub Actions secrets

On a trusted Mac checkout, authenticate `op` and `gh` and install `jq` and OpenSSH. The operator needs write access to repository and deployment environment secrets. Use the three `githubActionsSecretReferences` fields in `dotfiles-private`:

- `DOTFILES_PRIVATE_TOKEN`: read-only contents access to `dotfiles-private`. Use a separate PAT from Hatchi's private input token.
- `FLAKE_UPDATE_TOKEN`: contents and pull requests write access to `dotfiles` for the lock update workflow.
- `SSH_PRIVATE_KEY`: the unencrypted multiline OpenSSH key matching `config/ssh/public-keys/ci-deploy.pub`.

```bash
./bin/traitor github-secrets          # validate local inputs only
./bin/traitor github-secrets --apply  # replace the two repo secrets and deploy environment key
```

The command validates all fields and matches the public key before writing. It cannot verify PAT permissions offline. GitHub writes are sequential. If one fails, correct the cause and rerun `--apply`. Keep the deploy key and flake update token outside the vault accessible to Hatchi. Renaming an item referenced by ID is safe. Moving it to another vault requires updating the ID in `dotfiles-private` and refreshing the flake pin.

## First deployment and recovery access

A dry run does not prove application startup or automatic rollback. Confirm that Hatchi actually receives the address the private input declares as the DNS answer; that answer does not assign the address to an interface. Keep console access available during the first real deployment, particularly when the previous generation was not installed with deploy-rs.

The generation that first contains the deployment account must be activated by a credential that already exists on the host. Run that first activation as root over SSH from the Mac:

```bash
ssh root@srv-hatchi 'nixos-rebuild switch --flake "path:/home/dkumlin/.config/dotfiles#srv-hatchi"'
```

The `path:` prefix is required. Without it, Nix reads the checkout as a Git repository through libgit2, which refuses a repository owned by another user, so a root rebuild cannot evaluate a checkout owned by `dkumlin`.

After that generation is running, `traitor deploy srv-hatchi --remote-build` and CI both authenticate as the deployment account with no password.
