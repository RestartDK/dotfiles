k:
let
  shiftHyper =
    side:
    k.tapHold {
      from = "${side}⇧";
      hold = k.toKey {
        key = "${side}⇧";
        modifiers = "${side}⌘⌥⌃";
      };
    };
in
{
  devices.keychronQ1Pro = {
    vendor_id = 13364;
    product_id = 1552;
  };
  profiles.DK = {
    parameters."basic.to_if_held_down_threshold_milliseconds" = 120;
    bindings = {
      capsLock = {
        order = 10;
        description = "Caps Lock -> Escape";
        manipulators = [
          (k.tapHold {
            from = "⇪";
            tap = "⎋";
          })
        ];
        overrides.keychronQ1Pro = {
          description = "Keychron Q1 Pro: Caps Lock -> Hyper";
          manipulators = [
            (k.map {
              from = "⇪";
              modifiers = "optionalAny";
              to = k.toHyper { };
            })
          ];
        };
      };
      leftShift = {
        order = 20;
        description = "Left Shift -> Hyper";
        manipulators = [ (shiftHyper "l") ];
        overrides.keychronQ1Pro.enable = false;
      };
      rightShift = {
        order = 30;
        description = "Right Shift -> Hyper";
        manipulators = [ (shiftHyper "r") ];
      };
      homeRow = {
        order = 40;
        description = "Home row mods - ctrl, alt, cmd, shift";
        overrides.keychronQ1Pro.enable = false;
        manipulators = k.homeRowMods {
          # Keep the original three-key chords and the special canceled F tap.
          triples = [
            [
              0
              1
              2
            ]
            [
              0
              2
              3
            ]
            [
              1
              2
              3
            ]
          ];
          haltOnCancel = [ "f" ];
        };
      };
    };
  };
}
