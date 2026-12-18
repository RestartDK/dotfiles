# Hatchi 1Password secrets

Nix owns application configuration. The physical Hatchi configuration enables opnix in `hosts/srv-hatchi/production.nix` and fetches service-ready credentials into runtime files. opnix is the only secret delivery path.

## Credential contract

Set each `my.hatchi.onepassword.references` option to a field containing the following value, not the field's reference text.

| Option | Field content |
| --- | --- |
| `cloudflare` | An ACME environment file containing `CF_DNS_API_TOKEN=<token>` |
| `adguardPasswordHash` | The complete bcrypt password hash for `daniel` |
| `adguardGlanceAuth` | The complete `Authorization` header value for AdGuard Home's stats API, `Basic ` followed by base64 of `daniel:<password>` |
| `couchdbAdmin` | An INI fragment with an `[admins]` section and the administrator's `username = password` entry |
| `glanceKey` | A base64-encoded 64-byte session-signing key |
| `glancePassword` | The normal Glance login password |
| `grafanaKey` | Grafana's encryption key |
| `grafanaPassword` | The initial Grafana administrator password |
| `nextcloudPassword` | The initial Nextcloud administrator password |
| `mangyEnv` | An environment file with `DATABASE_URL`, `BETTER_AUTH_SECRET`, and `BETTER_AUTH_URL` |
| `minifluxAdmin` | An environment file with `ADMIN_USERNAME` and `ADMIN_PASSWORD` for Miniflux's first login |
| `minifluxApiKey` | A Miniflux API token, created under Settings, API keys |
| `qbittorrentPasswordHash` | The complete qBittorrent `@ByteArray(base64-salt:base64-digest)` value for `daniel`, using PBKDF2-HMAC-SHA512 with 100000 iterations |

Production references point to the `nixos-acme-environment`, `nixos-admin-config`, `nixos-password-hash`, and `nixos-secret-key` fields in the existing Homelab items. These fields were prepared for a fresh installation. Do not point the formatted credential options at plain-token or plain-password fields. Store only credentials and their required wrappers, not entire application configurations.

Changing an AdGuard or qBittorrent password requires updating its stored hash too. Obtain each hash with the application's supported tooling or configuration export. Hashes are not generated at boot. Changing Cloudflare or CouchDB credentials also requires updating the corresponding environment or INI field. Keep any separate login fields in sync.

The production Glance references retain the normal `password` field and the top-level `secret password` session key. Do not substitute Glance's separate `hashed password` field for its normal password. A new session key invalidates sessions but does not erase configuration. Grafana instead needs its original encryption key when restoring encrypted database credentials. Its password reference uses the built-in field ID `password`, not its displayed label `confirmNew`.

A fresh CouchDB administrator login does not prove access to a restored database. Confirm the existing administrator and Grafana restoration key before migration.

## Bootstrap and runtime

Missing references fail evaluation. Glance, AdGuard, Grafana, Nextcloud, and qBittorrent use `daniel` for their fresh login accounts; the corresponding 1Password usernames match. CouchDB uses the administrator in its INI credential.

`my.hatchi.onepassword.tokenFile` selects the 1Password service-account token file, provisioned out of band and outside the Nix store. Production uses `/var/lib/opnix/token`. The `srv-hatchi-production` service account has read-only access to Homelab. Its token is backed up in the `Hatchi production bootstrap` item and never belongs in Git or the Nix store.

NixOS's native pre-switch check rejects a missing or empty token file before changing the bootloader or restarting services. This does not prove 1Password is reachable from Hatchi or that every application can start. See [the provisioning procedure](../../hosts/srv-hatchi/INSTALL.md#provision-secrets-before-deployment).

```text
1Password service-account token
  → opnix-secrets.service fetches the application credentials
  → hatchi-secret-files.service substitutes two stored hashes
  → dependent services start
```

opnix writes files under `/run/hatchi-onepassword` with mode `0400`. Grafana owns its two files; root owns the others. Most consumers use these files directly. AdGuard and qBittorrent receive Nix-generated configurations under `/run/hatchi-secrets`, with their stored hashes substituted through Nixpkgs' `replace-secret` utility. That upstream utility uses Python internally; this repository has no custom Python renderer, manifest, or hashing code.

The two generated configurations are root-owned `0400` files in a `0700` directory. systemd passes them through `LoadCredential`. Secret values never enter Nix evaluation or command-line arguments. Failed retrieval or empty files prevent dependent startup. Service-ready field syntax is the operator's responsibility; this is not a general-purpose secret-format validator.

Application polling and the automatic change watcher remain disabled. `systemctl restart opnix-secrets.service` refetches application credentials and restarts dependent services. This interrupts applications. Inspect failures before clearing the upstream start limit with `systemctl reset-failed opnix-secrets.service` and restarting failed consumers.

For runner and cache credentials use the [separate hourly refresh](../../modules/hosts/srv-hatchi/INSTALL.md#runner-and-cache-credentials). It uses the same opnix service account without restarting applications.

Grafana's initial administrator password does not rotate existing database accounts. Nextcloud creates its first administrator only if no users exist. Miniflux does the same, so rotating `minifluxAdmin` changes nothing after the first boot and the password has to change inside Miniflux instead. Nextcloud's separate credential-backed service uses `NC_PASS` and `--password-from-env`, rather than the upstream installer's password argument that journald can retain. Nginx waits for that service.

## Verification

```sh
traitor check --print-build-logs
nix build --no-link --print-build-logs .#checks.x86_64-linux.srv-hatchi-onepassword
```

The second command requires x86 Linux with KVM. It uses the standard NixOS VM test driver and public synthetic fixtures. A test-only fetch command replaces the 1Password network call, but the provider unit, runtime substitutions, credentials, and real services are exercised. The test checks six logins, permissions, provider restart propagation, missing-token and empty-file failures, and reboot. VM tests are manual, not part of the default CI job.

The VM test does not authenticate to 1Password or validate production field references. A private check on the Mac used the pinned opnix binary and the production service account to fetch all nine declared references and compare their contents with 1Password. That verifies credential delivery from the Mac, not Hatchi's live services.

For a later private SDK check, `onepassword-machine.nix` composes the real modules without SSH, Tailscale, production ACME, or production data. Supply the VM platform separately, explicit test-only key references, and service-ready fixture fields in a test vault. Its Glance and Grafana key references default to null to prevent production-key inheritance. Use a short-lived read-only account, stream its token through stdin, and retire the account and VM afterward. Do not put real credentials in public tests or rebuild the revoked earlier test account implicitly.
