{ pkgs }:
let
  version = "b${buildNumber}";
  buildNumber = "13085";

  src = pkgs.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "aa16847d7c49c1094d076dc8e1cdd2413b485a98";
    hash = "sha256-f13Ki0iQj+RDD7bTNYcuyXIIU2daw7EC+wkwHzyUlIM=";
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
    npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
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
