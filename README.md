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
./bin/traitor deploy <host> --remote-build
./bin/traitor update
./bin/traitor rollback
```

On Nana and Framework, `traitor re` switches to the selections in Git's working
tree. To bring queued menu changes into that tree, use **Apply changes** or
`nixarchy apply`. It stages the generated files under `hosts/<hostname>/` and
calls `traitor re`. Review `git diff --cached` before committing. A failed
build leaves the selections staged. Nothing commits or pushes them for you.

If the checkout and the menu have both changed, reconcile them before applying.
A rebuild refreshes an unmodified menu from the host's selections. Put custom
Nix code in the host module, not in an automatically staged menu file.

Raw rebuilds work when the wrapper is not available:

```bash
sudo nixos-rebuild switch --flake .#<host>
darwin-rebuild switch --flake .#<host>
```

The Nix code follows the [dendritic pattern](https://github.com/mightyiam/dendritic). Every Nix file under `modules/` is a flake-parts module named for the feature it implements, and import-tree imports them all. `modules/hosts/` composes each machine and `nix flake show` lists them. A machine that only consumes config needs no checkout. `traitor sync` rebases a checkout on the machines that author it, and is run by hand.

## CI and deployment

Every CI run evaluates all Linux hosts, then all Darwin hosts. Only the server gets a full system build. Evaluation catches configuration errors, not compilation failures. Manual runs do not deploy.

After CI passes on a push to `main`, the server and gaming desktop each build and activate their own configuration. Laptops update separately.

## Geisha SSH access

Run `ssh geisha` or `ssh srv-geisha` on Nana or a Mac to log in as `dkumlin` over Tailscale. The Macs use the Geisha key in 1Password. Only Nana's tailnet address can use the shared homelab key on Geisha.

For an administrative shell from Nana, use `ssh root@geisha`. The root grant allows a terminal but disables SSH forwarding. On Fedora, run `nix build .#geisha-nana-root-key` on the Mac and append the single line from `result` to Geisha's `/root/.ssh/authorized_keys` once. Keep the existing Mac key. The `srv-geisha` NixOS module declares the same Nana grant for the migration.

If Geisha's SSH host key changes, verify the new key independently before updating `hosts.geisha` in `dotfiles-private`.

## Waking Nana

Keep Nana plugged in and connect Ethernet to the Intel port (`enp6s0`). In the ASUS BIOS, enable **Advanced → APM Configuration → Power On By PCI-E** and disable **ErP Ready**. Apply the NixOS configuration while Nana is on before testing wake from shutdown.

Run `ssh hatchi wake-nana` or turn on **Nana** in Home Assistant. The switch checks reachability with ping and does not shut the PC down. In `dotfiles-private`, update `hosts.nana.mac` if you change Ethernet ports and `network.broadcast` if the LAN broadcast address changes.

The deploy workflow sends one wake request if it cannot SSH into Nana, then waits up to three minutes for SSH before deploying. It leaves Nana on.

## Runtime secrets

Hatchi reads its 1Password service account token from `/var/lib/opnix/token`. Keep the runner registration PAT separate from the read-only PAT for private flake inputs. Back up the original Nix cache signing key in 1Password. Hatchi restores it only if the local key is missing.

Hatchi refreshes credentials hourly. Run `sudo systemctl start opnix-secrets-poll.service` on Hatchi to refresh sooner without interrupting jobs. The runner uses the new PAT at its next registration.

On each Mac and Nana, use a separate read-only 1Password service account with access to the required vault. Never provision these tokens on Cobb machines. Pipe the service-account token, not an API key, into `sudo opnix token set` after `sudo -v`. This writes `/etc/opnix-token`.

After rotating credentials, run `sudo launchctl kickstart -k system/org.nixos.opnix-secrets` on macOS or `sudo systemctl restart opnix-secrets.service` on Nana. Check `~/.opnix-openrouter-api-key` is nonempty and mode `0400` without printing it. Mint Nana's Mangy key in Mangy before updating its 1Password field. Removing a profile does not revoke tokens or erase cached keys.

## Rules

- Do not commit secrets, tokens, private keys, sessions, logs, caches, or generated state.
- Add new Nix files with `git add` before rebuilding; flakes only see tracked files.
- Put a machine-specific tweak in a local layer, never in a second copy of a tracked path.
