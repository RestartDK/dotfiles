# Where the lower-level modules live: `flake.modules.<class>.<name>`, with the
# classes `nixos`, `darwin`, `homeManager`, and `generic` for a module that
# more than one class imports. The dendritic pattern stores them as option
# values of the top-level configuration so any file can define or read one:
# https://github.com/mightyiam/dendritic#top-level-and-lower-level-modules-and-configurations
#
# flake-parts ships this option as `flakeModules.modules`. It is declared here
# instead for two reasons. That one wraps each value in two extra `imports`
# levels, and the module system collects imports breadth first, so the wrapper
# moves a module later in every merged list: `environment.systemPackages` on
# the Macs changed order under it. It also sets no key, so a module that two
# others import would be evaluated twice. A name with one definition is stored
# unwrapped and keyed here, which keeps every host's build identical to the
# build before the migration.
{ lib, flake-parts-lib, ... }:
let
  # Adds the defining file, the class and a key to a module without importing
  # it through a wrapper. The module's own `_file`, `_class` and `key` win.
  #
  # The key does what a path does for a module imported by file: a module that
  # two others import is evaluated once, and `disabledModules` can name it. The
  # key is also set on the function itself, where `disabledModules` looks.
  annotate =
    class: key: file: module:
    let
      function = if lib.isFunction module then module else _: module;
      info = {
        inherit key;
        _file = file;
      }
      // lib.optionalAttrs (class != "generic") { _class = class; };
    in
    lib.setFunctionArgs (args: info // function args) (lib.functionArgs function) // { inherit key; };

  module = lib.mkOptionType {
    name = "module";
    description = "module";
    descriptionClass = "noun";
    check = value: lib.isFunction value || lib.isAttrs value;
    merge =
      path: defs:
      let
        # A partition prefixes the option path with partitions.<name>.module.
        # Keep module classes and disabledModules keys identical in both scopes.
        loc = lib.drop (builtins.length path - 4) path;
        class = builtins.elemAt loc 2;
        only = builtins.head defs;
        key = file: "${file}#${lib.showOption (lib.drop 2 loc)}";
      in
      if builtins.length defs == 1 then
        # A module forwarded from a partition already has its original key.
        if only.value ? key && lib.isFunction only.value then
          only.value
        else
          annotate class (key only.file) only.file only.value
      else
        # Several files defining one name merge into a module that imports
        # them all, as `lib.types.deferredModule` does.
        annotate class (lib.showOption loc) (lib.showOption loc) {
          imports = map (def: annotate class (key def.file) def.file def.value) defs;
        };
  };
in
{
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    modules = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf module);
      default = { };
      description = "Lower-level modules by class and name. `generic` modules carry no class and can be imported anywhere.";
    };
  };
}
