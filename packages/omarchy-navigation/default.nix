{
  stdenv,
  cmake,
  qt6,
}:
stdenv.mkDerivation {
  name = "omarchy-navigation";
  src = ./.;
  nativeBuildInputs = [ cmake ];
  buildInputs = [ qt6.qtbase ];
  dontWrapQtApps = true;
  doCheck = true;
}
