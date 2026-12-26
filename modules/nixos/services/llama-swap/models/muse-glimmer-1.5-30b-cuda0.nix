{ backends, reasoning }:
{
  name = "Muse Glimmer 1.5 30B (NVFP4, DFlash2, 512K)";
  backend = "ninfer";
  placement = "cuda0";
  useModelName = "muse-glimmer-1.5-30b";
  macros.ctx = "524288";
  cmd = ''
    ${backends.ninfer-glimmer}/bin/ninfer-serve \
      /mnt/ssd/NInfer/Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer \
      --model-id muse-glimmer-1.5-30b \
      --host 127.0.0.1 \
      --port ''${PORT} \
      --device 0 \
      --max-context ''${ctx} \
      --max-concurrency 1 \
      --kv-dtype nvfp4 \
      --spec dflash2 \
      --draft-tokens 7 \
      --lookup-ngram 0 \
      --host-cache-mib 4096 \
      --structured-output \
      --default-reasoning-effort xhigh
  '';
  metadata = {
    tags = [
      "text-generation"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.museGlimmer15Ninfer;
    maxTokens = 32768;
    streamIdleTimeoutMs = 900000;
  };
}
