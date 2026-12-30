# https://github.com/Kryzern/ember-engine - single-model CUDA worker and Python OpenAI server
# for Kryzern/Ember-Glimmer-1.5-30B (Muse Glimmer 1.5 EXL3).
{ pkgs }:
let
  cudart = pkgs.cudaPackages.cuda_cudart;
  nvcc = pkgs.cudaPackages.cuda_nvcc;
  cccl = pkgs.cudaPackages.cuda_cccl;
  python = pkgs.python3.withPackages (ps: [
    ps.pillow
    ps.numpy
  ]);
in
pkgs.gcc13Stdenv.mkDerivation {
  pname = "ember-glimmer";
  version = "2.3.0";

  src = pkgs.fetchFromGitHub {
    owner = "Kryzern";
    repo = "ember-engine";
    rev = "e3cf75e7b6a3bf1eef8e5bba9d07553e837ca3ce";
    hash = "sha256-yjAy/0zOwUVd1IMYQV1rPAXbSX18MZI+SLjVyAmyMZ0=";
  };

  nativeBuildInputs = [
    nvcc
    pkgs.autoAddDriverRunpath
    pkgs.makeWrapper
  ];

  buildInputs = [
    cudart
    cccl
  ];

  # glimmer_worker.cu is the whole engine; the repo's build_glimmer.sh only wraps this nvcc
  # call. sm_86 is the RTX 3090.
  buildPhase = ''
    runHook preBuild
    mkdir -p src/glimmer/build
    ${nvcc}/bin/nvcc -std=c++20 -O3 --use_fast_math --threads "$NIX_BUILD_CORES" \
      -Xcompiler -pthread -lpthread \
      -gencode arch=compute_86,code=sm_86 \
      -I${cudart}/include -I${cccl}/include -L${cudart}/lib \
      src/glimmer/glimmer_worker.cu -o src/glimmer/build/glimmer_worker
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 src/glimmer/build/glimmer_worker $out/libexec/ember-glimmer/glimmer_worker
    install -Dm644 src/glimmer/ember_glimmer_serve.py $out/libexec/ember-glimmer/ember_glimmer_serve.py
    install -d $out/bin
    ln -s ../libexec/ember-glimmer/glimmer_worker $out/bin/glimmer_worker
    makeWrapper ${python}/bin/python3 $out/bin/ember-glimmer-serve \
      --add-flags $out/libexec/ember-glimmer/ember_glimmer_serve.py
    runHook postInstall
  '';

  meta = {
    description = "Ember Glimmer CUDA worker and OpenAI server for Muse Glimmer 1.5 EXL3";
    homepage = "https://github.com/Kryzern/ember-engine";
    license = pkgs.lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
  };
}
