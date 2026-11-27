{
  lib,
  fetchFromGitHub,
  fetchurl,
  cudaPackages,
  cmake,
  ninja,
  makeWrapper,
  autoAddDriverRunpath,
  addDriverRunpath,
  python3,
}:
let
  python = python3.withPackages (
    ps: with ps; [
      jinja2
      regex
      jsonschema
      psutil
      pillow
    ]
  );
  apacheLicense = fetchurl {
    url = "https://www.apache.org/licenses/LICENSE-2.0.txt";
    hash = "sha256-z8d0m5b2O9McPEK1xHG/dWgUBT6EfBDz6wA0F7xSPTA=";
  };
  llamaSrc = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "b12590";
    hash = "sha256-NEhdB5Ziy2K6PWaG7pch2U55f2sMPb10x360+zhZ4qo=";
  };
in
cudaPackages.backendStdenv.mkDerivation {
  pname = "maya-inkling-mini";
  version = "0-unstable-2026-11-23";

  src = fetchFromGitHub {
    owner = "alesha-pro";
    repo = "maya-inkling-mini";
    rev = "27daec5e608aa59dab45184e82a1f0611ea7c1aa";
    hash = "sha256-mkFu5LwA9w+JO3MdQf102ZPAP8AGj/rfCWj1rF3+hlY=";
  };

  patches = [
    ./inkling-image-only.patch
    ./require-vram.patch
    ./vision-precision-compat.patch
  ];

  postPatch = ''
    cp -r ${llamaSrc} third_party/llama-vision
    chmod -R u+w third_party/llama-vision
    python tools/vision/ggml_vision_precision.py third_party/llama-vision
  '';

  nativeBuildInputs = [
    cmake
    ninja
    makeWrapper
    autoAddDriverRunpath
    cudaPackages.cuda_nvcc
    python
  ];
  buildInputs = with cudaPackages; [
    cuda_cccl
    cuda_cudart
    cuda_nvml_dev
    libcublas
  ];
  strictDeps = true;

  cmakeFlags = [
    "-DSTRATA_ENABLE_CUDA=ON"
    "-DCMAKE_CUDA_ARCHITECTURES=86"
    "-DSTRATA_BUILD_TESTS=OFF"
    "-DSTRATA_PORTABLE=ON"
    # Independent Engine - maya-ik2 does not use the other engines' fetched ggml expert backend.
    "-DSTRATA_NATIVE_EXPERTS=OFF"
  ];
  ninjaFlags = [ "maya-ik2" ];

  postBuild = ''
    cmake -S ../tools/vision -B ../build-vision -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DLLAMA_DIR="$PWD/../third_party/llama-vision" \
      -DSTRATA_PORTABLE=ON \
      -DSTRATA_VISION_CUDA=ON \
      -DCMAKE_CUDA_ARCHITECTURES=86
    cmake --build ../build-vision --target maya-vision -j "$NIX_BUILD_CORES"
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    (cd ..; python -B -m unittest tools.test_tokenizer_inkling serve.test_inkling2_frontend)
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/share/maya-inkling-mini"
    install -m755 maya-ik2 ../build-vision/bin/maya-vision "$out/bin/"
    cp -r ../serve ../tools ../VERSION "$out/share/maya-inkling-mini/"
    mkdir -p "$out/share/maya-inkling-mini/docs" "$out/share/licenses/maya-inkling-mini"
    cp -r ../docs/inkling2-mini "$out/share/maya-inkling-mini/docs/"
    cp ../LICENSE* "$out/share/licenses/maya-inkling-mini/"
    cp ${apacheLicense} "$out/share/licenses/maya-inkling-mini/LICENSE-Apache-2.0"

    # Python NVML - ELF runpaths do not cover ctypes loads in the server's Python process.
    makeWrapper ${python}/bin/python "$out/bin/maya-inkling-server" \
      --add-flags "$out/share/maya-inkling-mini/serve/server.py --engine maya" \
      --prefix LD_LIBRARY_PATH : "${addDriverRunpath.driverLink}/lib" \
      --set PYTHONDONTWRITEBYTECODE 1 \
      --set MAYA_UPDATE_CHECK 0
    makeWrapper ${python}/bin/python "$out/bin/maya-inkling-tokenizer" \
      --add-flags "$out/share/maya-inkling-mini/tools/strata_tokenizer.py" \
      --set PYTHONDONTWRITEBYTECODE 1
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    (cd "$TMPDIR"; "$out/bin/maya-inkling-server" --help; "$out/bin/maya-inkling-tokenizer" --help)
    # Driver-Free Checks - The sandbox lacks a driver; usage and mock-server tests never execute GPU work.
    LD_LIBRARY_PATH="${cudaPackages.cuda_cudart}/lib/stubs''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
      python -B ${./smoke-test.py} "$out"
    python -B ${./test-capabilities.py} "$out/share/maya-inkling-mini"
    runHook postInstallCheck
  '';

  meta = {
    description = "Inkling 2 Mini CUDA inference engine with HTTP server and CPU/CUDA vision encoder";
    homepage = "https://github.com/alesha-pro/maya-inkling-mini";
    license = with lib.licenses; [
      mit
      asl20
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "maya-inkling-server";
  };
}
