{ self, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        srv-geisha-stores-vm = import ../../../../tests/srv-geisha/stores-vm.nix { inherit pkgs; };
        srv-geisha-apps = import ../../../../tests/srv-geisha/apps.nix {
          inherit pkgs;
          host = self.nixosConfigurations.srv-geisha;
        };
      };
    };
}
