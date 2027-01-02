# Geisha application handoff

Each file in `services/` contributes to `flake.modules.nixos.srv-geisha`. All applications and stores default off. After review, update one release with `nix flake update <input>` and review the lock diff. Input names match the repository except `complai` for `compl.ai`. These applications keep their own toolchains. Roll back by restoring the reviewed lock revision, subject to database compatibility. Playora is not pinned: its published flake exports only a development shell. Keep it off until the Nitro package has been reviewed and supplied as `geisha.playora.package`.

After the host's writable-volume approval and a successful rehearsal, enable `geisha.<app>.postgres.enable` or `.redis.enable` separately to test restored stores without clients. Keep the switches set while rolling back writers. `geisha.<app>.enable` also requests its stores. The Flox queue consumer, scheduler and simulator each need a separate `worker.enable`, `classifier.enable` or `simulator.enable` under `geisha.flox`. Never run duplicate producers, consumers or webhook endpoints. A successful start gate is not proof of data freshness.

## Release and probe inventory

`geisha.sites."<fqdn>".visibility` is independent per endpoint. Enabled application sites default to `public` to retain their existing origins; override with `tailnet` for restricted access or `internal` to remove the Caddy route entirely. For example, `geisha.sites."ml.flox.danielkumlin.com".visibility = "internal";` leaves the Flox web and API routes unchanged. Never use visibility as a substitute for Bugpoint or Compl.ai authentication.

Monitoring follows service selection, not visibility. Probe the local backend even when its site is internal. PostgreSQL, Redis and RustDesk have TCP checks. Background workers have unit checks only. Check static sites through Caddy after DNS cutover: public DNS can still point at Fedora during rehearsal.

All ten owned sources are RestartDK repositories on `main`. The old port is the Dokploy target, not a proposed public listener. Each public label below ends in `.danielkumlin.com`. New HTTP ports bind only to loopback. `static` means serve the package root with an SPA fallback. Units are `geisha-<selection>.service`; static sites have no unit.

| Repository / output | Selection | Label, old → new port | Restore dependency and acceptance test |
| --- | --- | --- | --- |
| capstone / default | capstone | capstone, 3000 → 13101 | `artifact` server. Restore PG, then run `bin/capstone-migrate` once with the runtime database connection; compare participant, trial and questionnaire totals before enabling writes. GET `/`, existing session and authorized export. |
| holodeck / backend | holodeck-backend | api.holodeck, 5000 → 13102 | Restore PG + Redis before startup table creation. GET `/health`; verify existing login, OAuth callback `/auth/google/callback` and a cache hit. |
| holodeck / webapp | holodeck-webapp | holodeck, 3000 → 13103 | Rebuild assets; GET `/` and `/api/health` through the local proxy. Drain in-memory sessions before restart. |
| flox / backend | flox-backend | api.flox, 5000 → 13104 | Restore PG + Redis; start after ML. Keep seeding and memory fallback off. GET `/health`, compare nodes, history and faults with restored counts. |
| flox / ml | flox-ml | ml.flox, 8000 → 13105 | Model from package; GET `/health` and compare inference on a fixed non-production sample. |
| flox / webapp | flox-webapp | flox, 3000 → static | Verify `/`, a deep link and data fetched from `api.flox`. |
| flox / worker | flox-worker | private | Celery worker **without** beat. Restore PG + Redis together. Check worker ping and a controlled job once, with outbound side effects disabled. |
| flox / classifier | flox-classifier | private | This is `celery -A worker.worker:app beat`, not a second worker. Restore Redis and stopped scheduler files `celerybeat-schedule*` as a set. Verify one scheduler, next due time and no duplicate deliveries. |
| flox / simulator | flox-simulator | private | Rebuild; start last. Check one telemetry cycle reaches the restored backend, never the old one. |
| dandori / server | dandori-server | api.dandori, 3000 → 13106 | Restore PG including Drizzle journal before startup migrations. GET `/`, verify session, CORS and user/account totals. |
| dandori / web | dandori-web | web.dandori, 80 → static | Check deep link and login against `api.dandori`. |
| offline-leetcode / default | offline-leetcode | offline-leetcode, 3000 → 13107 | Preserve its credential separately even though this revision has no reader. GET `/settings`, `/problems.json`; browser progress stays on the client. |
| signscribe / default | signscribe | signscribe, 7860 → 13108 | Restore its own credential. GET `/`, check `/connect` and `/ws` upgrade with original forwarded host and HTTPS scheme. Drain calls first. |
| bugpoint / client | bugpoint-client | bugpoint, 80 → static | Check deep link and API origin, including access gate. |
| bugpoint / mcp | bugpoint-mcp | api.bugpoint, 8000 → 13109 | Preserve `contexts/` and `instructions/` if present; restart in-memory sessions. GET `/health`; verify `/sse` stream and MCP initialization. |
| compl.ai / default | complai | complai, 3000 → 13110 | Preserve unexpired `rules/dynamic/` if needed; reconcile external sandboxes before retrying jobs. GET `/api/health`. |
| playora / default | playora | playora and codex-hackathon, 3000 → 13111 | Single Nitro process; games and sessions are in memory. Drain, then verify both domains, `/api/health`, `/api/games` and Stockfish WASM. |
| oncall / client | oncall-client | oncall, 80 → static | Restore `oncall-server` alongside. Check SPA route, `/api/health` (strip `/api`) and `/api/auth/linear/callback`. |
| oncall / server | oncall-server | private, 3000 → 13112 | Restore stable signing secret, drain calls; verify `/health`, OAuth and session cookie. No database or Compose data volume. |

The Fedora inventory found both Flox backend-classifier and node-simulator at **0/1, No such image**. Their intended packages are `classifier` (standalone Celery beat) and `simulator` (telemetry producer). Keep both unselected until their restart and any replay have separate approval. Packaging is not evidence that either source replica was running.

Bugpoint and Compl.ai submit generated Python through separate, owner-only Unix sockets. Each connection starts a fresh systemd worker with a separate user, private network and no application credentials. The worker runs only the pinned Wasmtime guest. It exposes the Python standard library and, for Bugpoint only, the three read-only tracing modules. There is no native fallback. Compl.ai's Daytona validation remains separate.

Run `nix build --no-link .#checks.x86_64-linux.srv-geisha-wasi` for synthetic traces and compliance rules, then `traitor verify srv-geisha services-vm` for the socket and credential boundary. Before enabling either app, replay representative saved inputs on copies. Native extensions and host resources are unsupported. Each app has two concurrent workers. Each guest has 64 MiB linear memory and six seconds, plus fuel limits. Stdout over 1 MiB or stderr over 64 KiB fails the invocation instead of returning truncated results.

Keep both applications off until a trusted operator-only forward-auth service is available. `geisha.bugpoint.authPort` and `geisha.complai.authPort` must point to its loopback `/verify` endpoint. Verify unauthenticated denial on all three origins and authenticated browser/API flows, including cross-origin requests. Do not use authentication as a substitute for execution isolation.

## Secret delivery

SOPS covers only Geisha applications and their stores. Keep each service off until its own credentials are ready. Either of two identities can decrypt the files:

- Geisha uses its existing Ed25519 SSH host key. Preserve the pinned key through installation. No separate age key or 1Password access is needed for application startup.
- Administrators use the dedicated age identity in `op://Homelab/geisha-sops/password`. Every account with access to that item can decrypt **all** Geisha application secrets. Do not reuse the identity elsewhere or grant Geisha's backup account access to this vault.

1. On a trusted workstation with the 1Password CLI signed in, run `nix develop`. If the `geisha-sops` item does not exist, create it once as a Password item. Store only the private identity line from `age-keygen`, not its comments. Never paste the private key in a terminal command.
2. From the repo root, run `geisha-secrets init "$(op read op://Homelab/geisha-sops/password | age-keygen -y)"` once. The helper derives the second public recipient from the pinned SSH host key. Verify both recipients in `.sops.yaml` before encrypting anything.
3. Use `geisha-secrets edit capstone` or another application name below. The helper requests the administration key from 1Password on demand without creating a local key file. Use an editor that keeps temporary files, backups and history private. Enter **top-level string keys** with raw values, not shell assignments or app-prefixed keys. Remove example fields and comments. Never put plaintext in Nix, arguments, logs or the repository.
4. Run `geisha-secrets check` before staging, then `geisha-secrets check --staged`. Commit only the public policy and ciphertext. File names, keys, recipients and history are public. The checks inspect structure, not authenticity. Test decryption with each intended identity separately, directing output to `/dev/null`.
5. When replacing a recipient, review the host pin and public policy, run `sops updatekeys` on each affected file and rotate the data keys with `sops rotate -i`. Set `SOPS_AGE_KEY_CMD='op read op://Homelab/geisha-sops/password'` for those commands. Removing a recipient cannot revoke access to prior commits. Replace exposed credentials at their source too.

For native apps, each key maps to the uppercase environment name with hyphens replaced by underscores: `database-url` supplies `DATABASE_URL`, for example. Systemd loads credentials only into the units listed below. The runtime exports the selected variables when it starts the app. File credentials stay files. On rotation, sops-nix requests a restart of the selected consumers. Drain calls and jobs first, preserve signing and encryption keys across restores, then repeat the acceptance checks above.

| File under `modules/hosts/srv-geisha/services/` | Consumer | YAML keys |
| --- | --- | --- |
| `capstone.yaml` | `capstone` | `database-url`, `google-generative-ai-api-key`; `export-secret` only with `geisha.capstone.exports` |
| `compl-ai.yaml` | `complai` | `anthropic-api-key`, `daytona-api-key` |
| `dandori.yaml` | `dandori-server` | `database-url`, `better-auth-secret`, `google-client-id`, `google-client-secret`, `google-generative-ai-api-key` |
| `flox.yaml` | `redis-flox` (also store-only) | `redis-acl` as the complete `users.acl` file |
| `flox.yaml` | `flox-backend` | `database-url`; `openai-api-key` only with `geisha.flox.openai` |
| `flox.yaml` | `flox-backend` with `geisha.flox.voice` | `escalation-phone-number`, `elevenlabs-api-key`, `elevenlabs-agent-id`, `elevenlabs-phone-number-id`, `elevenlabs-webhook-secret` |
| `flox.yaml` | `flox-worker` | `database-url` shared with the backend, `redis-url` |
| `flox.yaml` | `flox-classifier` | `redis-url` shared with the worker |
| `holodeck.yaml` | `redis-holodeck` (also store-only) | `redis-acl` as the complete `users.acl` file |
| `holodeck.yaml` | `holodeck-backend` | `database-url`, `redis-url`, `app-secret-key`, `google-client-id`, `google-client-secret`, `openai-api-key`; `elevenlabs-api-key` only with `geisha.holodeck.textToSpeech` |
| `offline-leetcode.yaml` | `offline-leetcode` | `gpc-creds-json` as `gpc_creds.json` |
| `oncall.yaml` | `oncall-server` | `elevenlabs-api-key`, `elevenlabs-agent-id`, `google-generative-ai-api-key`, `linear-oauth-client-id`, `linear-oauth-client-secret`, `session-secret` |
| `playora.yaml` | `playora` | `openai-api-key` |
| `signscribe.yaml` | `signscribe` | `google-api-key`, `gpc-creds-json` as `gpc_creds.json` |
| `sparkyfitness.yaml` | `sparkyfitness` | `environment-file` as a systemd `EnvironmentFile` |
| `umami.yaml` | `umami` | `app-secret` → `APP_SECRET_FILE`, `database-url` → `DATABASE_URL_FILE`, `two-factor-encryption-key` → `TWO_FACTOR_ENCRYPTION_KEY_FILE` only with `geisha.umami.twoFactor` |

- Point database and Redis URLs at the matching loopback ports below, not Docker names. PostgreSQL alone needs no app secrets: restore roles and SCRAM first. Redis alone needs only its ACL. Bugpoint uses request-scoped credentials. Keep listener, model, origin, seed and fallback settings in Nix.
- Recover each application's original `/app/server/gpc_creds.json` mount independently. Store each complete JSON document as a string, not nested YAML. Validate the JSON and compare each digest privately with its own backup. Confirm only the matching unit receives the file through `LoadCredential`. Never place credentials under a web root.
- Restore Umami's original app secret. If it used a separate two-factor encryption key, restore it and enable `geisha.umami.twoFactor` together.
- SparkyFitness alone requires a complete environment file. Use one literal block scalar with systemd-compatible assignments for `SPARKY_FITNESS_DB_NAME`, `SPARKY_FITNESS_DB_USER`, `SPARKY_FITNESS_DB_PASSWORD`, `SPARKY_FITNESS_APP_DB_USER`, `SPARKY_FITNESS_APP_DB_PASSWORD`, `SPARKY_FITNESS_API_ENCRYPTION_KEY`, `BETTER_AUTH_SECRET` and `SPARKY_FITNESS_ADMIN_EMAIL`. Preserve the original roles and verify encrypted integrations still decrypt. Do not copy the container environment or override DB host, port, listener or directories. Review signup, proxy trust, timezone and log policy in `services.sparkyfitness.extraEnvironment` and `services.sparkyfitness.logLevel`.
- Backups use OpNix, not SOPS. Stage a dedicated read-only `/var/lib/opnix/token` and `/var/lib/geisha/opnix.json` (root, 0600) for installation. The JSON `secrets` array maps each private `reference` to a relative `path`, owner and group `root`, mode `0400`. Supply `restic-repository`, `restic-password`, `restic-rest-password`, `restic-ca` and `backup-databases` under `/run/geisha-onepassword`. The last file maps `postgres` and `redis` to password maps keyed by inventory name. Keep an independently recoverable encrypted copy with the matching backup.

## Recovery sets

Follow the host's restore drill first. Keep the data mount read-only until infrastructure approves the writable phase. After comparing a restored set to the verified snapshot, the operator records the snapshot reference and check result in a root-owned, nonempty mode 0600 file under `/var/lib/geisha/restored/` (directory 0700). Use the store name for each database or Redis, `rustdesk` for both identity consumers, `sparkyfitness-server` for the file pair and the selection name for each native writable directory. Remove the corresponding attestation before replacing a set. A generation never issues attestations. These start gates do not grant deployment permission or replace the host's proof, backup or deployment controls.

Offline procedure for the infrastructure backup framework, **not** a deployment script. Freeze writes, record a cutoff and capture all members of each set at the same point. Use a private encrypted staging area, compare checksums after transfer and retain the prior generation. Practice on an isolated network with outbound mail, webhooks and external jobs disabled. Keep old data intact and read-only until acceptance. Once new writes begin, rollback requires reconciliation or a fresh reverse restore, not just a DNS change.

All data binds below are relative to `/srv/geisha/apps/` on the verified data volume. Reserve `/var/lib/geisha` for infrastructure control files. Data units bind to `srv-geisha.mount` and `geisha-data.service` and require a writable mount. Preserve modes, ACLs and symlinks, mapping owners to the target service accounts. Back up PostgreSQL logically, **not** by copying live files. Each managed source is its own Dokploy `<appName>-data` volume; resolve the exact project and mount before capture. The two embedded sources are separate Compose volumes, not managed databases.

| Store name / source | PG major, source mount | Destination bind / access | Restore checks |
| --- | --- | --- | --- |
| capstone-postgres / capstone | 18, `/var/lib/postgresql/18/docker` | `capstone-postgres`, 13201 | `participants`, `trials`, `questionnaire_responses`, Drizzle journal |
| holodeck-postgres / holodeck | 15, `/var/lib/postgresql/data` | `holodeck-postgres`, 13202 | `users`, `auth_sessions`, OAuth associations |
| flox-postgres / Flox | 15, `/var/lib/postgresql/data` | `flox-postgres`, 13203 | `backend_nodes`, `backend_node_history`, `backend_faults`, `building_documents` |
| dandori-postgres / Dandori AI | 15, `/var/lib/postgresql/data` | `dandori-postgres`, 13204 | user, account and session rows plus migrations |
| umami-postgres / Umami `db-data` | 15 Alpine, `/var/lib/postgresql/data` | `umami-postgres`, 13207 | website IDs, users, sessions, events per website and latest event timestamp |
| sparkyfitness-postgres / SparkyFitness `postgresql` | 18.3 Alpine, `/var/lib/postgresql` | `sparkyfitness-postgres`, 13208 | both DB roles and grants, user and food log totals, upload references |

Register selected database endpoints by loopback port, not Docker selectors. Use `capstone`, `holodeck`, `flox`, `dandori`, `umami`, `sparkyfitness` under `postgres` and `holodeck`, `flox` under `redis`. Pick a populated, schema-qualified probe table per cluster. Selecting a store alone adds its database requirement without selecting any writer. This does not relax the host's mandatory recovery checks.

Under `files`, use `rustdesk` for the whole identity directory, `sparkyfitness` for its backups, `uploads` for its uploads, and `umami` for the encrypted recovery configuration. Umami analytics live in PostgreSQL. Use `flox-classifier`, `bugpoint-mcp` and `complai` for the corresponding writable directories when selected. Each group must contain at least one non-empty regular file across the registered paths. If a directory is genuinely empty, retain its verified recovery inventory alongside it. Do not invent application data or add empty marker files to pass the check.

1. Inventory all non-template databases, roles, ownership, extensions, collations, migrations and sequences for each cluster. Capture `pg_dumpall --globals-only` into encrypted storage and `pg_dump --format=custom` per database using a compatible client. Check every exit code, `pg_restore --list` and archive digest. Globals contain sensitive role material. Never print them. Also keep a consistent stopped-volume recovery copy for same-version rollback.
2. On an **isolated** machine initialize an empty native cluster with the target Nixpkgs `postgresql_15` or `postgresql_18` package. Never reuse Docker data directories. Reconcile bootstrap roles, restore globals with `psql -X -v ON_ERROR_STOP=1`, install extensions, recreate database owners and restore custom archives with `pg_restore --exit-on-error` preserving grants. Check locale differences from Alpine and verify SCRAM authentication for each restored login before cutover. Run `ANALYZE`, compare counts, sequences and migrations to the cutoff and test as the actual application role. Shut down cleanly. Restore PGDATA directly under the store name, mode 0700, owned by `geisha-<store>`. The matching unit never initializes an empty directory.
3. Check `PG_VERSION` and owner, start the store alone, verify authenticated reads and `pg_isready` before clients. The original managed external ports 55557 (capstone) and 55555 (Dandori) are **not** republished. Inventory external consumers before moving them to private access. Never override `PGDATA` in an env file.

### Redis 7 to native Redis 8

`holodeck-redis` (13205) and `flox-redis` (13206) each have a native data directory of the same name owned by `redis-holodeck` and `redis-flox` respectively. Preserve all logical DBs, TTLs and ACLs. Stop producers and drain or account for queued, scheduled and unacknowledged tasks first. Record `INFO keyspace`, queue depths and TTL samples privately. Complete `BGSAVE`, verify `LASTSAVE` advanced and persistence status succeeded. Archive the final `dump.rdb` plus the stopped volume including any multipart AOF directory and manifest. Verify with `redis-check-rdb` and `redis-check-aof` without repair. Never mix generations or replay a stale AOF over a newer snapshot.

Rehearse each upgrade separately on a copy. Keep the original Redis 7 volume for rollback; do not load a rewritten Redis 8 snapshot into 7. Supply `redis-acl` in the matching application's SOPS file with authenticated access and no anonymous default user. Preserve backup replication permissions. For a multipart AOF restore set `geisha.<app>.redis.appendOnly` and verify the complete manifest before starting. For RDB-only restore keep the archived AOF outside the live directory. Require unauthenticated rejection, authenticated `PING`, per-DB counts adjusted for expirations, TTL samples and clean restart. Check Holodeck cache/session continuity separately from Flox broker/result state and scheduler. Do not purge queues to make checks pass.

### Files and upstream stacks

- `rustdesk`: stop both daemons. Encrypt and restore the **entire** shared `rustdesk-data` volume (`/root`) to `rustdesk/`, owned by `rustdesk`, including the identity pair and SQLite database with sidecars. Keep private permissions. Compare the public fingerprint privately and run SQLite integrity checks on a copy before either process starts. Supply the approved `geisha.rustdesk.relayHost`. Test an existing client's registration, NAT test, direct session and relay. TCP 21115/21116 and UDP 21116 go to hbbs, TCP 21117 to hbbr, TCP 21118 to hbbs and 21119 to hbbr. The native daemons can listen on all interfaces. The module opens no firewall ports. Require separate ingress review.
- `excalidraw`: no server volume. Keep the original origin for browser storage. Caddy serves the static webroot extracted from the pinned upstream image. Check editor assets, deep links and reopening a local drawing. Do not mistake client data for server backups.
- `umami`: rehearse the **3.0.3 to 3.5.1 upgrade** against a separate restored analytics cluster before permitting migrations. Compare `/api/heartbeat`, existing dashboards, tracker URL and historical event totals before a controlled test event on port 13114 in rehearsal. Keep an untouched pre-upgrade backup; a package rollback alone cannot undo schema changes.
- `sparkyfitness`: stop the old frontend and backend for the database cutoff. Archive `/app/SparkyFitnessServer/uploads` and `/app/SparkyFitnessServer/backup` with checksums. Restore to `sparkyfitness/uploads` and `sparkyfitness/backups`, owned by `sparkyfitness:sparkyfitness`. Verify both manifests and record the `sparkyfitness-server` attestation. Test PG18 alone before allowing `sparkyfitness.service` to run startup migrations. Keep the original database and role names in the runtime environment, not listener or directory overrides. The service binds the two restored directories into its private working tree; never back up temporary upload staging. Caddy serves the v1.11.0 frontend and routes API, health-data, uploads, MCP and OAuth discovery to the native backend on loopback port 13115. Verify `/api/health`, login, an existing attachment, a mobile sync and opening a restored backup in isolation.
- Native writable state: back up the stopped `flox-classifier`, `bugpoint-mcp` and `complai` directories under `/srv/geisha/apps/`. Restore or create each directory with mode 0700 owned by its `geisha-<selection>` system user and group. Each unit sees only its own directory bound over its runtime working directory. Recover available files from the old writable layers before retiring containers. If no scheduler file survives, reconcile due tasks and broker contents before the first tick. All other native packages use disposable runtime directories. Never archive `/run` or the Nix store as application data.
