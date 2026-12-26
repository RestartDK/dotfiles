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
