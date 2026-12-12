{ lib
, pkgs
, buildNpmPackage
, fetchgit
, makeWrapper
, nodejs_22
}:

buildNpmPackage rec {
  pname = "pi-remote";
  version = "0.2.0-unstable-2026-12-12";

  src = fetchgit {
    url = "https://gitea.va.reichard.io/evan/pi-remote.git";
    rev = "7bba5185312be90beb28947690c68ba03ed490f3";
    hash = "sha256-sNjrhT2zg9PNkBWE9Gv68RCRkpeqT/SuaeDQZl/LAJg=";
  };

  nodejs = nodejs_22;
  npmDepsHash = "sha256-kc2b/FGvM5C0QZd32plbiJ75WJnR7oFSY4T+8H1l0HI=";
  npmFlags = [ "--legacy-peer-deps" ];
  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    # Runtime Closure - The browser is already built; retain only the wrapper's production dependency graph.
    npm ci --offline --omit=dev --ignore-scripts --legacy-peer-deps --workspace=@pi-remote/cli

    mkdir -p $out/lib/pi-remote/packages/web $out/bin
    cp package.json $out/lib/pi-remote/
    cp -r extensions node_modules $out/lib/pi-remote/
    for package in cli runtime protocol server; do
      cp -r packages/$package $out/lib/pi-remote/packages/
    done
    cp -r packages/web/dist $out/lib/pi-remote/packages/web/

    makeWrapper ${nodejs_22}/bin/node $out/bin/pi-remote \
      --add-flags "$out/lib/pi-remote/packages/cli/src/cli.ts" \
      --set-default PI_REMOTE_PI_PACKAGE "${pkgs.reichard.pi-coding-agent}/lib/pi-coding-agent/packages/coding-agent"

    runHook postInstall
  '';

  meta = {
    description = "Native browser workspace for Pi, as a wrapper or a patched-Pi extension";
    homepage = "https://gitea.va.reichard.io/evan/pi-remote";
    maintainers = with lib.maintainers; [ evanreichard ];
    mainProgram = "pi-remote";
  };
}
