{ config, inputs, ... }:
let
  network = config.private;
in
{
  flake.modules.darwin.determinate-nix =
    { ... }:

    {
      imports = [ inputs.determinate.darwinModules.default ];

      determinateNix = {
        enable = true;
        customSettings = {
          fallback = true;
          connect-timeout = 5;
          extra-substituters = [
            "https://cache.${network.domain}"
            "https://cache.numtide.com"
          ];
          extra-trusted-public-keys = [
            "hatchi-cache-1:LrCQUUSFDL/+vRytC8mskDaygp91ALVrqAZ8jPwweJI="
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
          ];
        };
      };
    };

}
