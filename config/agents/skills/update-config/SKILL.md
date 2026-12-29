---
name: update-config
description: Use whenever Daniel asks to edit, add, refactor, validate, rebuild, update, or make a PR for this computer's configuration or any other computer/host configuration in Daniel's dotfiles/Nix setup, including fleet-wide and "homelab" changes that touch multiple hosts. Covers RestartDK/dotfiles, NixOS, nix-darwin, Home Manager, Cobb bridge profile usage, live dotfile symlinks, packages, app config, agent config, and the traitor CLI workflow.
---

# Update Config Skill

Use this skill for changes to Daniel's machine configuration: Nix flakes, NixOS hosts, nix-darwin hosts, Home Manager profiles, `config/` dotfiles, agent/Pi/OpenCode config, packages, overlays, Cobb user bridge config, and PRs for those changes.

## Source of truth

Primary repo:

```text
/Users/danielkumlin/.config/dotfiles
```

Remote:

```text
https://github.com/RestartDK/dotfiles
```

Do not recreate legacy checkout symlinks such as `~/Projects/nix-config`; the repo should live directly in `~/.config/dotfiles`.

Cobb host/profile repo, when editing Cobb integration:

```text
/Users/danielkumlin/Projects/cobb
```

## Always use `traitor` for this repo

Daniel's config operations CLI is `traitor`. Prefer it over raw `nix`, `nixos-rebuild`, `darwin-rebuild`, and `home-manager` commands. Invoke `traitor` directly when it is available on `PATH`; use `./bin/traitor` only as a fallback when PATH is not loaded yet.

Preferred:

```bash
cd ~/.config/dotfiles
traitor path
traitor check
traitor re
```

Common commands:

```bash
traitor path       # print resolved dotfiles checkout
traitor check      # run flake checks
traitor re         # rebuild current host with switch
traitor test       # rebuild current host with test
traitor update     # update flake inputs, Pi extensions and Pi Roam
traitor update pi-roam  # update only the Pi Roam desktop release
traitor upgrade    # update all pins, then rebuild current host
traitor rollback   # roll back current host generation
traitor nana       # rebuild srv-nana explicitly
traitor mac        # rebuild dkumlin-macbook-pro explicitly
traitor work-mac   # rebuild dkumlin-twin-macbook-pro explicitly
```

Only use raw `nix eval`, `nix build`, or Cobb-specific commands for targeted diagnostics/validation that `traitor` does not cover. If you do, explain why.

## Standard workflow

1. `cd ~/.config/dotfiles` and run `git status --short --branch` before editing.
2. Inspect the relevant host/profile/module files before changing them.
3. Preserve unrelated dirty user changes. Do not overwrite or silently include them in a commit.
4. Put app config under `config/`, not a nested `dotfiles/` directory.
5. Add new Nix files and new dotfiles to Git before evaluating; flakes only see tracked files.
6. Validate with `traitor check` when practical. For targeted validation, evaluate/build the affected flake output.
7. If a rebuild is requested, use `traitor re`/`traitor test` or an explicit host command (`traitor nana`, `traitor mac`, `traitor work-mac`).
8. After any edit, offer to open a PR for it. For PRs, create a branch, commit only intended changes, push, and create the PR with validation notes.

## Repo map

The Nix code follows the dendritic pattern (https://github.com/mightyiam/dendritic). Each feature under `modules/` is a top-level flake-parts module discovered by import-tree. Do not import neighboring files by path, hide helpers under `_`, or pass configuration through `specialArgs` or `extraSpecialArgs`. Keep private functions local. Share policy through typed options and merge contributions to the same module. Review feature ownership and duplicate abstractions manually. Keep enable switches only where the operator needs a real independent control, such as a staged migration.

Run `nix run .#dendritic -- modules` after changes. CI also checks import-tree discovery and the evaluated module registry. Do not widen the exact exceptions in `modules/flake/dendritic.nix` to bypass a failure.

```text
flake.nix                         # inputs and one line of outputs
bin/traitor                       # config operations CLI
modules/<feature>.nix             # one feature, for every class it applies to
modules/<feature>/                # a feature split across files
modules/hosts/<host>/default.nix  # host system module, its Home Manager module, and the configuration
modules/flake/                    # module storage option, systems, formatter
modules/**/_*.nix                 # skipped by import-tree: generated or data files
config/                           # source dotfiles, copied into the store at build time
packages/                         # local package definitions
tests/                            # flake check expressions and scripts
```

A NixOS, nix-darwin or Home Manager module is an option value:

```nix
{
  flake.modules.nixos.docker = {
    virtualisation.docker.enable = true;
  };
}
```

Classes are `nixos`, `darwin`, `homeManager`, and `generic` for a module more than one class imports. Read another module with `config.flake.modules.<class>.<name>`. Read flake inputs from the file's own `inputs` argument and private values from `config.private`. Do not add `specialArgs`.

`_hardware-configuration.nix` files are generated plain NixOS modules. Do not wrap them.

## How to add things

### Add/edit app dotfiles

1. Put source files in `config/<app>/`.
2. Link them from the Home Manager module for that feature, for example `modules/ghostty.nix`, `modules/neovim.nix`, `modules/shell/shell.nix` or `modules/agents/<agent>.nix`. Add a `modules/<feature>.nix` that defines `flake.modules.homeManager.<feature>` when none fits.
3. Importing the module is the switch. Add `homeManager.<feature>` to the import list of each host that wants it: `modules/linux-home.nix` for the Linux desktops, the host files for the Macs and Hatchi, and `modules/portable.nix` for Cobb. There are no enable flags.

### Add user packages

- A package that belongs to a feature: that feature's module, for example `neovim` in `modules/neovim.nix` or `codex` in `modules/agents/codex.nix`.
- Shell utilities go in `shell` (`modules/shell/shell.nix`). Neovim's language servers and formatters go in `neovim`.
- A language toolchain gets an aspect under `modules/dev-toolchains/`, added to the `dev-toolchains` import list.
- Host-specific user packages: the `homeManager.<host>` module in `modules/hosts/<host>/default.nix`.
- Do not add random host-only tools globally unless Daniel asks.

### Add system config

- A feature several hosts share: a new `modules/<feature>.nix` that defines `flake.modules.nixos.<feature>` or `flake.modules.darwin.<feature>`, then add the name to each host's import list.
- One NixOS host: `modules/hosts/<host>/default.nix`, or a file beside it.
- One nix-darwin host: `modules/hosts/dkumlin-macbook-pro/default.nix` or `modules/hosts/dkumlin-twin-macbook-pro/default.nix`.
- Home Manager user config: the host's `homeManager.<host>` module, `modules/portable.nix`, or a feature module.
- A package: `packages/<name>/` and a line in `modules/packages.nix`.
- A flake check: `perSystem.checks` in the file of the feature it tests.

### Add or edit agent skills

Every skill lives in one tree:

```text
config/agents/skills/<skill-name>/SKILL.md
```

The `agent-skills` module in `modules/agents/skills.nix` links that directory at `~/.agents/skills`, where Pi, Codex, and opencode read it, and at `~/.claude/skills`, the only place Claude Code looks. Both are real directories of store links, so other skills can sit beside these. `.system/` is Codex's regenerated system skills and is not hand-edited.

### Cobb bridge changes

Cobb owns Cobb machines. Do not copy Daniel's dotfiles into Cobb. Cobb consumes the portable Home Manager module and keeps its own host gate.

Dotfiles side:

```text
modules/portable.nix            # exported as homeManagerModules.default
```

Cobb side:

```text
/Users/danielkumlin/Projects/cobb/nix/hosts/profiles/daniel.nix
```

That file imports `inputs.daniel-dotfiles.homeManagerModules.default` only on development hosts, and sets `my.ai.profile = "work"`. The module contributes packages and config groups only; it never touches users, services, or networking.

Validate Cobb against a local dotfiles checkout before the remote/lock is updated:

```bash
cd /Users/danielkumlin/Projects/cobb/nix/hosts
nix eval --override-input daniel-dotfiles path:/Users/danielkumlin/.config/dotfiles \
  --no-write-lock-file --allow-dirty \
  .#nixosConfigurations.titan.config.home-manager.users.daniel.home.homeDirectory
```

After the dotfiles PR is merged/pushed, update Cobb's lock/input from the Cobb repo when needed.

## Validation checklist

Run the narrowest useful checks first, then `traitor check` before PR when practical:

```bash
cd ~/.config/dotfiles
traitor check
```

For targeted diagnostics:

```bash
nix eval --raw .#darwinConfigurations.dkumlin-macbook-pro.config.system.build.toplevel.drvPath --no-write-lock-file --allow-dirty
nix eval --raw .#darwinConfigurations.dkumlin-twin-macbook-pro.config.system.build.toplevel.drvPath --no-write-lock-file --allow-dirty
nix eval --raw .#nixosConfigurations.srv-nana.config.system.build.toplevel.drvPath --no-write-lock-file --allow-dirty
```

Use `traitor test` or `traitor re` only when Daniel has asked to apply the configuration or when the task clearly requires a local rebuild.

## Safety rules

- Never commit secrets, tokens, auth files, SSH private keys, sessions, logs, caches, sockets, or generated state.
- Be explicit about whether a change only edits files, validates Nix, or actually rebuilds/applies a host.
- Ask before destructive changes, rollbacks, removing profiles, deleting state, or changing production Cobb hosts.
- Keep PR summaries clear: changed files, affected hosts, validation commands, and any pending manual steps.
