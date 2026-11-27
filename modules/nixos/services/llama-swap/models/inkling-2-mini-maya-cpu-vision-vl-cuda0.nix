{
  backends,
  reasoning,
  ...
}:
let
  context = 344064;
  data = "/mnt/ssd/Maya/Inkling-2-Mini";
  serverConfig = {
    exe = "${backends.maya-inkling-mini}/bin/maya-ik2";
    args = [
      "--model"
      "${data}/Inkling-2-Mini-UD-Q4_K_XL.gguf"
      "--max-context"
      (toString context)
    ];
    gpu = 1;
    env = {
      IK2_KV = "fp8";
      IK2_REQUIRE_RESIDENT = "1";
      IK2_GATE_TILE = "64";
      IK2_GATE_BF16 = "1";
      IK2_Q8_UNROLL = "1";
      IK2_BATCH_PREFILL = "1";
    };
    tokenizer = "${data}/ik2/tokenizer";
    model_name = "inkling-2-mini";
    reasoning_effort = "high";
    vision = {
      exe = "${backends.maya-inkling-mini}/bin/maya-vision";
      mmproj = "${data}/mmproj-BF16.gguf";
      model = "${data}/Inkling-2-Mini-UD-Q4_K_XL.gguf";
      gpu = false;
      resident = true;
      threads = 6;
    };
  };
in
{
  name = "Inkling 2 Mini VL (Maya, UD-Q4_K_XL, CPU vision, 336K)";
  backend = "maya-inkling-mini";
  placement = "cuda0";
  macros.ctx = toString context;
  cmd = backends.mayaCmd "inkling-2-mini-maya-cpu-vision-vl-cuda0" serverConfig;
  env = [
    "MAYA_SAVINGS_PATH=off"
  ];
  useModelName = "inkling-2-mini";
  checkEndpoint = "/health";
  metadata = {
    tags = [
      "text-generation"
      "coding"
      "vision"
      "reasoning"
    ];
    reasoning = reasoning.inkling2Maya;
    maxTokens = 32768;
    streamIdleTimeoutMs = 900000;
  };
}
