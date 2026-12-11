{
  lib,
  stdenv,
  fetchgit,
  cmake,
  ninja,
  nodejs,
  kdePackages,
  makeFontsConf,
  dejavu_fonts,
}:

stdenv.mkDerivation {
  pname = "shan-shui-greetd";
  version = "0.1.0";

  src = fetchgit {
    url = "https://gitea.va.reichard.io/evan/shan-shui-greetd.git";
    rev = "18c4cf15c35117edd577c67e0e009bc3e5dfa37d";
    hash = "sha256-iCLC4UGrQy0+29qeK1gdsS2JI1fi5jkSCH5M07ImeeM=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    nodejs
  ];
  buildInputs = [
    kdePackages.qtbase
    kdePackages.qtdeclarative
    kdePackages.qtsvg
  ];
  dontWrapQtApps = true;
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    export SHANSHUI_TEST_EXTENDED=1
    export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1
    export QT_PLUGIN_PATH="${kdePackages.qtbase}/lib/qt-6/plugins:${kdePackages.qtsvg}/lib/qt-6/plugins"
    export FONTCONFIG_FILE=${makeFontsConf { fontDirectories = [ dejavu_fonts ]; }}
    export XDG_RUNTIME_DIR=$TMPDIR/runtime XDG_CACHE_HOME=$TMPDIR/cache
    mkdir -m 700 "$XDG_RUNTIME_DIR"
    ctest --output-on-failure
    (cd ..; bash scripts/test.sh --generator)
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    cmake --install .
    cd ..
    greeter=$out/share/shanshui
    mkdir -p "$greeter/landscape"
    cp -r components vendor assets "$greeter/landscape/"
    cp -r LICENSE LICENSES "$greeter/"
    for entry in greeter locker; do
      mkdir -p "$greeter/$entry/components"
      cp "$entry/shell.qml" "$greeter/$entry/"
      cp components/AuthButton.qml components/LoginField.qml components/palette.mjs "$greeter/$entry/components/"
    done
    runHook postInstall
  '';

  meta = {
    description = "Quickshell greetd greeter and session locker with random Shan Shui landscapes";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
