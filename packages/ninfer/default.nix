# https://github.com/schlambos/ninfer-nemochonk-3090 (fork of iamwavecut/ninfer-all)
#
# The 3090 fork carries the sm_86 tuning the upstream tree lacks: FXS exclusive VRAM/host expert
# swap, PAL1 scale codec, fixed-VA workspace loans and the wide prefill spans. Pinned by commit
# because the fork moves quickly and the launch flags in the model profile are measured against
# one revision. fetchFromGitHub strips the git metadata the fork stamps its build id from, so the
# binary reports `untagged+unknown`; this revision is the identity.
{
  lib,
  fetchFromGitHub,
  fetchurl,
  linkFarm,
  symlinkJoin,
  gcc13Stdenv,
  cudaPackages,
  cmake,
  ninja,
  meson,
  gnumake,
  nasm,
  pkg-config,
  python3,
  autoAddDriverRunpath,
  zlib,
  zstd,
  curl,
  # sm_86 is the RTX 3090 this fork is tuned for; CMake also accepts 80 and 89, and a list.
  cudaArchitectures ? [ "86" ],
}:
let
  architectures = lib.concatStringsSep ";" cudaArchitectures;

  # nvcc 12.9 accepts host compilers up to gcc 14; gcc13 is the fork's validated toolchain.
  #
  # FindCUDAToolkit wants one root with bin/, include/ and lib/ side by side, which only the merged
  # cudaPackages.cudatoolkit provides - and that pulls every toolkit component (cupti, cufft,
  # cusparse, cuda-gdb, ...) into the build and the closure. Merging just what this build uses
  # gives it the same layout at a fraction of the weight.
  cuda = symlinkJoin {
    name = "cuda-${cudaPackages.cuda_nvcc.version}-ninfer";
    paths = with cudaPackages; [
      cuda_nvcc
      cuda_cudart
      cuda_cccl
      cuda_nvtx.include
      libcublas.lib
      libcublas.include
    ];
  };

  # Release archives cmake/MediaSources.cmake pins. The build verifies each digest and never
  # downloads: an archive missing from this directory is a configure failure.
  mediaSources = linkFarm "ninfer-media-sources" [
    {
      name = "ffmpeg-9.0.2.tar.xz";
      path = fetchurl {
        urls = [
          "https://ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz"
          "https://distfiles.gentoo.org/distfiles/62/ffmpeg-9.0.2.tar.xz"
        ];
        hash = "sha256-jDhQKD6yX6AmSCB4oEBR4L4XNHsJ74GghJvsFaluAC4=";
      };
    }
    {
      name = "dav1d-1.5.4.tar.xz";
      path = fetchurl {
        urls = [
          "https://downloads.videolan.org/pub/videolan/dav1d/1.5.4/dav1d-1.5.4.tar.xz"
          "https://distfiles.gentoo.org/distfiles/8b/dav1d-1.5.4.tar.xz"
        ];
        hash = "sha256-aGYWt8aeuI1ERZORqyXKwTtmR6OyiINcV4TnHBUUpcU=";
      };
    }
    {
      name = "mbedtls-4.3.0.tar.bz2";
      path = fetchurl {
        urls = [
          "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-4.3.0/mbedtls-4.3.0.tar.bz2"
          "https://distfiles.macports.org/mbedtls4/mbedtls-4.3.0.tar.bz2"
        ];
        hash = "sha256-HIfLoJTLQPCX6+DrpECnSTm3HatOHQ1Wa8kHSf84HRg=";
      };
    }
  ];
in
gcc13Stdenv.mkDerivation {
  pname = "ninfer";
  version = "0.6.1-unstable-2026-12-25";

  src = fetchFromGitHub {
    owner = "schlambos";
    repo = "ninfer-nemochonk-3090";
    rev = "5735c34b56c4706367ad6696ba5ebc5992fd123e";
    hash = "sha256-7nicszrQZBB9iSQmItRuvxqmoss/+NL1su0HBk7kMPg=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    meson
    gnumake
    nasm
    pkg-config
    python3
    autoAddDriverRunpath
    cuda
  ];

  buildInputs = [
    zlib
    zstd
    curl
  ];

  # meson builds dav1d inside the CMake build; it must not take over the configure phase.
  dontUseMesonConfigure = true;

  cmakeFlags = [
    "-DCMAKE_BUILD_TYPE=Release"
    "-DCMAKE_CUDA_ARCHITECTURES=${architectures}"
    "-DCMAKE_CUDA_COMPILER=${cuda}/bin/nvcc"
    "-DCUDAToolkit_ROOT=${cuda}"
    "-DNINFER_BUILD_APPS=ON"
    # One binary plus symlinks: five separate programs would each link the same ~0.5 GB kernel image.
    "-DNINFER_MULTICALL=ON"
    "-DBUILD_TESTING=OFF"
    "-DNINFER_BUILD_BENCHMARKS=OFF"
    "-DNINFER_MEDIA_SOURCES_DIR=${mediaSources}"
    # FindCUDAToolkit resolves its include directory through nvcc's own store path, which holds the
    # runtime headers but not cublas_v2.h. ggml-quants includes that header without linking
    # CUDA::cublas, so the merged root's include directory has to be on every compiler's path.
    "-DCMAKE_C_FLAGS=-I${cuda}/include"
    "-DCMAKE_CXX_FLAGS=-I${cuda}/include"
    "-DCMAKE_CUDA_FLAGS=-I${cuda}/include"
  ];

  # CUDA device-link steps hold a device-wide slot, and the out-of-source CMake tree may live
  # under build/ instead of the source root depending on the cmake hook.
  preBuild = ''
    export NINFER_JOBS="$NIX_BUILD_CORES"
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin"
    bundle="$(find . -maxdepth 3 -name ninfer-multicall -type f | head -n1)"
    if [ -z "$bundle" ]; then
      echo "ninfer-multicall not found in the build tree" >&2
      exit 1
    fi
    install -Dm755 "$bundle" "$out/bin/ninfer-multicall"
    for program in ninfer ninfer-serve ninfer-calibrate ninfer-perplexity ninfer-ngram-profile; do
      ln -sf ninfer-multicall "$out/bin/$program"
    done
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/ninfer-serve" --version
    runHook postInstallCheck
  '';

  meta = {
    description = "NInfer-3090 CUDA inference engine for Mistral 5 Nano on one RTX 3090";
    homepage = "https://github.com/schlambos/ninfer-nemochonk-3090";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
  };
}
