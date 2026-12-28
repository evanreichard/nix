# Muse Glimmer 1.5 vision profile. Resident vision does not fit beside 1M KV, so the 1510 MiB
# tower is pinned in host RAM and streamed through a 60 MiB window; 1,030,144 tokens leaves 341 MiB
# free in the memory plan, while 1,032,192 fails on image/drafter workspace.
{ backends, reasoning }:
{
  name = "Muse Glimmer 1.5 30B VL (NVFP4, DFlash2, 1M)";
  backend = "ninfer";
  placement = "cuda0";
  useModelName = "muse-glimmer-1.5-30b";
  macros.ctx = "1030144";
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
      --default-reasoning-effort xhigh \
      --vision \
      --vision-residency overlay
  '';
  metadata = {
    tags = [
      "text-generation"
      "vision"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.museGlimmer15Ninfer;
    maxTokens = 32768;
    streamIdleTimeoutMs = 900000;
  };
}
