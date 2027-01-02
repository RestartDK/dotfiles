```mermaid
flowchart TD
  flake["flake.nix"] -->|imports| features["modules/<br/>Shared features"]
  config["config/<br/>Tool settings"] --> features

  inputs["inputs/personal/flake.nix"] -->|personal partition| hosts
  features --> hosts["modules/hosts/<br/>Each host selects its features"]
  features --> dev["modules/dev.nix<br/>Development tools"]
  dev --> shell["nix develop .#dev"]
  dev --> home["Home Manager"]

  hosts --> nixos["NixOS"]
  hosts --> darwin["nix-darwin"]

  nixos -->|CI deploys changes| homelab["Hatchi and Nana"]
  nixos -->|Manual deploy| vps["Geisha"]
  nixos -->|Pulls from stable| framework["Framework"]
  darwin -->|Pulls from stable| personal["Personal MacBook"]
  darwin -->|Manual rebuild| work["Work MacBook"]
```

## Development tools

The root lockfile covers the development shell, Home Manager module and editor. Hosts, deployments and repository checks use a separate lockfile in `inputs/personal`. Run `traitor update` to refresh both, or `traitor update <input>` to update one input.

- `nix develop .#dev` opens a temporary development shell. It doesn't activate Home Manager or change your login shell.
- Plain `nix develop` is for maintaining this repository.
- `nix run .#neovim` starts the configured editor without installing anything into `~/.config/nvim`. The `v` command in the dev shell uses NeoRex for interactive Rex sessions and Neovim elsewhere.

For a persistent setup, import `inputs.dotfiles.homeManagerModules.dev` into an existing Home Manager configuration. It installs Pi and OMP by default. To use host-provided executables, set `my.packages.pi` or `my.packages.omp` to the corresponding package. Each override replaces the default executable and keeps the agent's settings.

For just the editor, import `inputs.dotfiles.modules.homeManager.neovim`. It uses `programs.neovim` and the same Lua, parsers and language tools as the standalone editor.

`home-manager build --flake .#dkumlin` builds the standalone environment for `/home/dkumlin` on x86-64 Linux without activating it. Use the module instead if your account or home directory differs.
