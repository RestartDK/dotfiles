{
  lib,
  stdenv,
  apple-sdk_15,
  darwinMinVersionHook,
  omarchy,
  rcodesign,
  sqlite,
}:
stdenv.mkDerivation {
  pname = "omarchy-bar";
  version = "1";
  src = ./.;
  nativeBuildInputs = [ rcodesign ];
  buildInputs = [
    apple-sdk_15
    sqlite
    (darwinMinVersionHook "15.0")
  ];
  buildPhase = ''
    runHook preBuild
    $CC -fobjc-arc -fblocks -O2 -Wall -Wextra -Wno-unused-parameter \
      -DELSEWHEN_ASSETS=\"$out/share/omarchy-bar\" *.m -o omarchy-bar \
      -framework Cocoa -framework QuartzCore -framework ApplicationServices \
      -framework CoreAudio -framework AudioToolbox -framework CoreGraphics -framework IOKit \
      -framework CoreWLAN -framework CoreLocation -framework SystemConfiguration \
      -framework IOBluetooth -framework CoreBluetooth -framework CoreImage -lsqlite3
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    contents="$out/Applications/Omarchy Bar.app/Contents"
    mkdir -p "$contents/MacOS" "$out/bin" "$out/share/omarchy-bar"
    install -m755 omarchy-bar "$contents/MacOS/omarchy-bar"
    install -m644 Info.plist "$contents/Info.plist"
    ln -s "$contents/MacOS/omarchy-bar" "$out/bin/omarchy-bar"
    cp ${omarchy}/shell/plugins/panels/elsewhen/{world,cities}.json ${omarchy}/LICENSE "$out/share/omarchy-bar/"
    runHook postInstall
  '';
  # Sign the bundle after stripping so TCC sees its identifier and usage strings.
  postFixup = ''
    rcodesign sign "$out/Applications/Omarchy Bar.app"
  '';
  meta = {
    description = "Native controls for the Omarchy-style macOS bar";
    platforms = lib.platforms.darwin;
    mainProgram = "omarchy-bar";
  };
}
