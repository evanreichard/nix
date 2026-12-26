{ pkgs }:
let
  rev = "7f427ed587b0890153e1f46501212c1b896717c5";
in
pkgs.reichard.ninfer.overrideAttrs (old: {
  pname = "ninfer-glimmer";
  version = "unstable-2026-12-25";
  src = pkgs.fetchFromGitHub {
    owner = "iamwavecut";
    repo = "ninfer-all";
    inherit rev;
    hash = "sha256-jUfa9YdH3E5zjHLqflMzap5D35wSKGowkp+xSneLvww=";
  };
  NINFER_BUILD_ID = rev;
  NINFER_VERSION = "2026-12-25";
  meta = old.meta // {
    description = "Upstream NInfer with Muse Glimmer 1.5 support, built for the RTX 3090";
    homepage = "https://github.com/iamwavecut/ninfer-all";
  };
})
