{ pkgs }:
let
  # Tracks upstream stable vX.Y.Z tags (since v0.1.0); bN tags are nightlies.
  # For HEAD builds use YYYYMMDD (e.g. "20260519").
  # Inkling's mainline GGUF requires b12611 or newer, after v1.0.0.
  version = "b${buildNumber}";
  # Nightly b-tag used for this build.
  buildNumber = "12651";

  src = pkgs.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "f5e6915c28f10330885fcb9243a93ae98d3115ab";
    hash = "sha256-7ElNzu/tl+847Q/jrAVDrR/WFbP0uGtBtFyzV033oZw=";
    leaveDotGit = true;
    postFetch = ''
      git -C "$out" rev-parse --short HEAD > $out/COMMIT
      find "$out" -name .git -print0 | xargs -0 rm -rf
    '';
  };
in
(pkgs.llama-cpp.override {
  cudaSupport = true;
  blasSupport = true;
  rocmSupport = false;
  metalSupport = false;
  vulkanSupport = true;
}).overrideAttrs
  (oldAttrs: {
    inherit version src;
    npmRoot = "ui/apps/chat";
    npmDepsHash = "sha256-3kJJJGgPvtoRozjjvXJ97ljxzt0tshwi88UUd1D3VsI=";
    buildInputs = (oldAttrs.buildInputs or [ ]) ++ [
      pkgs.spirv-headers
      pkgs.cudaPackages.cuda_nvml_dev
    ];

    # CPU ISA - ggml sets GGML_NATIVE_DEFAULT=OFF whenever SOURCE_DATE_EPOCH is defined, which
    # Nix always does, and `if (GGML_NATIVE OR NOT GGML_NATIVE_DEFAULT)` then defaults every
    # instruction-set option to OFF, leaving a baseline x86-64 CPU backend. These are the
    # Zen 3 set (no AVX512), which is also what ggml's own variant table picks for it.
    # -march=native is not an option: the builder is not always the target.
    cmakeFlags = (builtins.filter (f: !(pkgs.lib.hasPrefix "-DLLAMA_BUILD_NUMBER" f)) oldAttrs.cmakeFlags) ++ [
      "-DLLAMA_BUILD_NUMBER:STRING=${buildNumber}"
      "-DGGML_CUDA_ENABLE_UNIFIED_MEMORY=1"
      "-DCMAKE_CUDA_ARCHITECTURES=61;86" # GTX 1070 / GTX 1080ti / RTX 3090
      "-DGGML_SSE42=ON"
      "-DGGML_AVX=ON"
      "-DGGML_AVX2=ON"
      "-DGGML_BMI2=ON"
      "-DGGML_FMA=ON"
      "-DGGML_F16C=ON"
    ];
  })
