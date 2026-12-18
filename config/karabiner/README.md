# Karabiner configuration

Edit the `DK` profile in [`default.nix`](default.nix). Both Macs use [karabiner.nix](https://github.com/RestartDK/karabiner.nix) to apply it through Home Manager. Run `traitor re` on the Mac to apply changes.

Karabiner keeps a writable `~/.config/karabiner/karabiner.json`. Activation updates DK’s complex modifications without resetting device settings, other profiles or the current selection. If another profile is selected, switch to **DK** in Karabiner-Elements.

On the Keychron Q1 Pro, Caps Lock sends Hyper, Left Shift stays Shift and home-row mods are off. Right Shift acts as Hyper when held on every keyboard.
