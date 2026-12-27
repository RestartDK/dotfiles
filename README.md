```mermaid
flowchart TD
  flake["flake.nix"] -->|imports| features["modules/<br/>Shared features"]
  config["config/<br/>Tool settings"] --> features

  features --> hosts["modules/hosts/<br/>Each host selects its features"]
  features --> portable["modules/portable.nix<br/>Home Manager for Cobb"]

  hosts --> nixos["NixOS"]
  hosts --> darwin["nix-darwin"]

  nixos -->|CI deploys changes| homelab["Hatchi and Nana"]
  nixos -->|Manual deploy| vps["Geisha"]
  nixos -->|Pulls from stable| framework["Framework"]
  darwin -->|Pulls from stable| personal["Personal MacBook"]
  darwin -->|Manual rebuild| work["Work MacBook"]
```

## 1Password on the command line

Use `op-sa vault list` to see what the machine's OpNix service account can access.
`op-sa` accepts the same arguments as `op` and does not require `op signin`.
Plain `op` still uses your usual account. A missing or unreadable token stops
`op-sa` instead of falling back to a personal login.

On Nana, Framework, both Macs and Hatchi, **any process running as the primary
user can read the service account token**. Keep the account's vault permissions
narrow. Start a new login session after the first deployment to pick up group
membership. Geisha keeps its token restricted to the system.
