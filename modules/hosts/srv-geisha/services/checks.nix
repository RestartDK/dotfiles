{
  config,
  inputs,
  self,
  ...
}:
let
  host = self.nixosConfigurations.srv-geisha;
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      wasi = import ../../../../tests/srv-geisha/wasi.nix {
        inherit pkgs host;
        inherit (inputs) bugpoint complai;
        workers = config.flake.modules.nixos.geisha-wasi;
      };
    in
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        srv-geisha-wasi = wasi.apps;
        srv-geisha-wasi-vm = wasi.vm;
        srv-geisha-stores-vm = import ../../../../tests/srv-geisha/stores-vm.nix {
          inherit pkgs host;
          stores = config.flake.modules.nixos.geisha-stores;
        };
        srv-geisha-apps = import ../../../../tests/srv-geisha/apps.nix { inherit pkgs host; };
      };
    };
}
