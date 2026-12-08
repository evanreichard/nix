{
  pkgs,
  backends,
  reasoning,
}:
let
  modelId = "qwen4-35b-strata-vl-cuda0";
  dataDir = "/mnt/ssd/Strata/Qwen4-v0.2.29";
  serverConfig = (pkgs.formats.json { }).generate "${modelId}.json" {
    exe = "/opt/strata/engine/strata";
    arch = "qwen4exp_q4_lite";
    backend = "cuda";
    model_name = "qwen4-35b-a3b-ud-q4_k_xl";
    tokenizer = "/data/prepared/pack/tokenizer";
    gpu = [ 0 ];
    parallel = 1;
    drafting = "off";
    mtp = false;
    reasoning_effort = "high";
    answer_room = false;
    engine_ready_s = 900;
    env = {
      CUDA_DEVICE_ORDER = "PCI_BUS_ID";
      STRATA_NO_ARENA_THP = "1";
      OMP_NUM_THREADS = "6";
    };
    args = [
      "--pack"
      "/data/prepared/pack"
      "--native"
      "/data/prepared/trunk40.gguf"
      "--native-dense-gguf"
      "/data/prepared/trunk40.gguf"
      "--ple-gguf"
      "/models/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf"
      "--expert-profile"
      "/data/prepared/expert-profile.bin"
      "--expert-cache"
      "auto"
      "--prefill"
      "8192"
      "--pool-workers"
      "6"
      "--max-context"
      "524288"
      "--kv"
      "int8"
      "--kv-resident"
      "20480"
      "--vram-reserve-mib"
      "768"
      "--ple-io"
      "ram"
      "--prompt-cache"
      "1"
      "--conversation-cache-mib"
      "4096"
      "--spec"
      "2"
      "--suffix-draft"
      "0"
      "--lookup-chain"
      "0"
      "--vision"
    ];
    vision = {
      exe = "/opt/strata/engine/strata-vision";
      mmproj = "/models/mmproj-BF16.gguf";
      model = "/data/prepared/trunk40.gguf";
      gpu = true;
      threads = 6;
      max_tokens = 4096;
      elastic = true;
      elastic_idle_s = 10;
      elastic_mib = 3072;
    };
    vram_elastic = true;
    vram_segment_mib = 512;
  };
  launcher = pkgs.writeShellApplication {
    name = "${modelId}-launch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      state="''${STATE_DIRECTORY:?STATE_DIRECTORY must be set}/${modelId}"
      if ! test -f ${dataDir}/prepared/complete; then
        printf 'Missing prepared Strata model: %s\n' ${dataDir}/prepared >&2
        exit 1
      fi
      umask 077
      install -d -m700 "$state" "$state/home" "$state/config" "$state/state"
      config=$(mktemp "$state/config.XXXXXX")
      trap 'rm -f -- "$config"' EXIT
      jq --arg log /state/engine.log '.log = $log' ${serverConfig} > "$config"
      mv -f -- "$config" "$state/config.json"
      exec ${backends.docker} run --rm --name ${modelId} \
        --device=nvidia.com/gpu=1 \
        --user "$(id -u):$(id -g)" \
        --ipc=host --ulimit memlock=-1 --stop-timeout 120 \
        -e HOME=/state/home \
        -e XDG_CONFIG_HOME=/state/config \
        -e XDG_STATE_HOME=/state/state \
        -e 'STRATA_ALLOWED_HOSTS=*' \
        -v ${dataDir}:/data:ro \
        -v /mnt/ssd/Models/Qwen4:/models:ro \
        -v "$state:/state" \
        -p "127.0.0.1:$1:8080" \
        ${backends.strataQwen4Image} \
        /opt/strata/control/python/bin/python3 /opt/strata/control/serve/server.py \
        --engine strata --config /state/config.json \
        --host 0.0.0.0 --port 8080 --offline --no-api-key
    '';
  };
in
backends.dockerModel {
  name = "Qwen4 35B VL (Strata Q4_K_XL, 512K)";
  backend = "strata";
  placement = "cuda0";
  healthCheckTimeout = 900;
  macros.ctx = "524288";
  cmd = "${launcher}/bin/${modelId}-launch \${PORT}";
  metadata = {
    tags = [
      "text-generation"
      "coding"
      "vision"
      "reasoning"
    ];
    reasoning = reasoning.qwen4Strata;
    maxTokens = 32768;
    streamIdleTimeoutMs = 900000;
  };
}
