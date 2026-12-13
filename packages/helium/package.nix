{
  appimageTools,
  fetchurl,
  lib,
}:

# Helium is not in nixpkgs (NixOS/nixpkgs#498572 is open), so this wraps the official Linux AppImage. The
# Macs install it from the helium-browser Homebrew cask instead.
let
  pname = "helium";
  version = "0.23.1.1";

  src = fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${version}/helium-${version}-x86_64.AppImage";
    hash = "sha256-wnixBfFwhBQCVGAizUwTXXyxfsbfLhK9olcHcfwMsLY=";
  };

  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  # The entry already runs `helium` and names the `helium` icon, which is what
  # the wrapper and the hicolor copy below provide.
  extraInstallCommands = ''
    install -Dm444 ${contents}/helium.desktop $out/share/applications/helium.desktop
    cp -r ${contents}/usr/share/icons $out/share/icons
  '';

  meta = {
    description = "Privacy-focused Chromium-based browser";
    homepage = "https://helium.computer";
    license = lib.licenses.gpl3Only;
    mainProgram = "helium";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
