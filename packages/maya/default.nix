{
  lib,
  fetchFromGitHub,
  fetchurl,
  cudaPackages,
  cmake,
  ninja,
  gitMinimal,
  makeWrapper,
  autoAddDriverRunpath,
  addDriverRunpath,
  python3,
  engines ? [ "inkling" ],
  visionSupport ? true,
  cudaArchitectures ? [ "86" ],
}:
assert lib.assertMsg (
  engines != [ ]
  && lib.all (
    engine:
    builtins.elem engine [
      "inkling"
      "glm"
    ]
  ) engines
) "Maya engines must be a nonempty subset of inkling and glm";
let
  inklingSupport = builtins.elem "inkling" engines;
  glmSupport = builtins.elem "glm" engines;
  engineTargets = lib.optional inklingSupport "maya-ik2" ++ lib.optional glmSupport "maya";
  binaries = engineTargets ++ lib.optional visionSupport "maya-vision";
  architectures = lib.concatStringsSep ";" cudaArchitectures;
  python = python3.withPackages (
    ps:
    with ps;
    [
      jinja2
      regex
      jsonschema
      psutil
    ]
    ++ lib.optional visionSupport pillow
    ++ lib.optionals glmSupport [
      numpy
      pyyaml
    ]
  );
  apacheLicense = fetchurl {
    url = "https://www.apache.org/licenses/LICENSE-2.0.txt";
    hash = "sha256-z8d0m5b2O9McPEK1xHG/dWgUBT6EfBDz6wA0F7xSPTA=";
  };
  llamaSrc = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "3cf03257f219afbe7334045ff7c6a06ac68c627d";
    hash = "sha256-SRGoXa+4ACBCB3eaG9XFYhMN1i0FyPEy9Rrer+dFGYI=";
  };
  calibrationSetup = ''
    export MAYA_GLM_CPU_CAL="''${MAYA_GLM_CPU_CAL:-''${XDG_STATE_HOME:-$HOME/.local/state}/maya/glm-cpu-cal.txt}"
    mkdir -p "$(dirname "$MAYA_GLM_CPU_CAL")" || exit 1
  '';
in
cudaPackages.backendStdenv.mkDerivation {
  pname = "maya";
  version = "1.1.94";

  src = fetchFromGitHub {
    owner = "mw00";
    repo = "project-maya";
    rev = "cacbe736262f938ef11fa459d006001da81006f8";
    hash = "sha256-uwBQmp+KYlM/qIurrHZ3uDXQ4FUVRUnAZRrEgGsX4tQ=";
  };

  patches = [
    ./inkling-image-only.patch
    ./require-vram.patch
    ./vision-device.patch
  ];

  # Writable GGML - CMake preserves copied permissions; read-only MMQ sources silently skip its prefill patch.
  postPatch = ''
    cp -r ${llamaSrc} third_party/llama.cpp
    chmod -R u+w third_party/llama.cpp
  ''
  + lib.optionalString visionSupport ''
    cp -r ${llamaSrc} third_party/llama-vision
    chmod -R u+w third_party/llama-vision
    python tools/vision/glm5next_patch.py third_party/llama-vision
    python tools/vision/inkling2v_patch.py third_party/llama-vision
  '';

  nativeBuildInputs = [
    cmake
    ninja
    gitMinimal
    makeWrapper
    autoAddDriverRunpath
    cudaPackages.cuda_nvcc
    python
  ];
  buildInputs = with cudaPackages; [
    cuda_cccl
    cuda_cudart
    cuda_nvml_dev
    cuda_profiler_api
    cuda_nvtx
    libcublas
  ];
  strictDeps = true;

  preConfigure = ''
    cmakeFlagsArray+=("-DMAYA_GGML_DIR=$PWD/third_party/llama.cpp")
  '';
  cmakeFlags = [
    "-DMAYA_ENABLE_CUDA=ON"
    "-DCMAKE_CUDA_ARCHITECTURES=${architectures}"
    "-DMAYA_BUILD_TESTS=OFF"
    "-DMAYA_PORTABLE=ON"
    "-DMAYA_NATIVE_EXPERTS=ON"
    "-DFETCHCONTENT_FULLY_DISCONNECTED=ON"
  ];
  postConfigure = lib.optionalString glmSupport ''
    test -f strata-ggml-cuda/.strata-stamp
  '';
  ninjaFlags = engineTargets;

  postBuild = lib.optionalString visionSupport ''
    cmake -S ../tools/vision -B ../build-vision -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DLLAMA_DIR="$PWD/../third_party/llama-vision" \
      -DMAYA_PORTABLE=ON -DMAYA_VISION_CUDA=ON \
      -DCMAKE_CUDA_ARCHITECTURES='${architectures}' \
      -DMAYA_VISION_TOWERS='${
        lib.concatStringsSep ";" (
          lib.optional inklingSupport "inkling2v" ++ lib.optional glmSupport "glm5next"
        )
      }'
    cmake --build ../build-vision --target maya-vision -j "$NIX_BUILD_CORES"
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    (cd ..; python -B -m unittest \
      ${lib.optionalString inklingSupport "tools.test_tokenizer_inkling serve.test_inkling2_frontend serve.test_inkling2_nothink serve.test_inkling2_think_budget"} \
      ${lib.optionalString glmSupport "tools.test_tokenizer_glm tools.test_strata_tokenizer"} \
      ${lib.optionalString visionSupport "tools.test_inkling2v_patch"})
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/share/maya" "$out/share/licenses/maya"
    install -m755 ${lib.escapeShellArgs engineTargets} "$out/bin/"
    ${lib.optionalString visionSupport ''install -m755 ../build-vision/bin/maya-vision "$out/bin/"''}
    cp -r ../serve ../tools ../VERSION "$out/share/maya/"
    cp ../LICENSE* "$out/share/licenses/maya/"
    cp ${llamaSrc}/LICENSE "$out/share/licenses/maya/LICENSE-llama.cpp"
    cp ${apacheLicense} "$out/share/licenses/maya/LICENSE-Apache-2.0"

    makeWrapper ${python}/bin/python "$out/bin/maya-server" \
      --add-flags "$out/share/maya/serve/server.py --engine maya" \
      --prefix LD_LIBRARY_PATH : "${addDriverRunpath.driverLink}/lib" \
      --set PYTHONDONTWRITEBYTECODE 1 --set MAYA_UPDATE_CHECK 0 \
      ${lib.optionalString glmSupport "--run ${lib.escapeShellArg calibrationSetup}"}
    makeWrapper ${python}/bin/python "$out/bin/maya-tokenizer" \
      --add-flags "$out/share/maya/tools/strata_tokenizer.py" \
      --set PYTHONDONTWRITEBYTECODE 1
    ${lib.optionalString glmSupport ''
      mkdir -p "$out/share/maya/data"
      cp ../data/expert-profile-glm.bin "$out/share/maya/data/"
      wrapProgram "$out/bin/maya" --run ${lib.escapeShellArg calibrationSetup}
      makeWrapper ${python}/bin/python "$out/bin/maya-glm-pack" \
        --add-flags "$out/share/maya/tools/iq_pack.py" \
        --set MAYA_GGUF_PY "${llamaSrc}/gguf-py" \
        --set PYTHONDONTWRITEBYTECODE 1
    ''}
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    ${lib.optionalString glmSupport "export XDG_STATE_HOME=\"$TMPDIR/maya-state\"\n"}(cd "$TMPDIR"; "$out/bin/maya-server" --help; "$out/bin/maya-tokenizer" --help)
    ${lib.optionalString glmSupport ''XDG_STATE_HOME="$TMPDIR/maya-state" ''}LD_LIBRARY_PATH="${cudaPackages.cuda_cudart}/lib/stubs''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
      python -B ${./smoke-test.py} "$out" ${lib.escapeShellArgs binaries}
    python -B ${./test-capabilities.py} "$out/share/maya"
    ${lib.optionalString glmSupport ''"$out/bin/maya-glm-pack" --help''}
    runHook postInstallCheck
  '';

  passthru = { inherit engines visionSupport; };
  meta = {
    description = "Maya CUDA inference engines with HTTP server and optional vision encoder";
    homepage = "https://github.com/mw00/project-maya";
    license = with lib.licenses; [
      mit
      asl20
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "maya-server";
  };
}
