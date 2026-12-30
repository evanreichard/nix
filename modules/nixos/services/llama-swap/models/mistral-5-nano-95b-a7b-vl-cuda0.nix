# Mistral 5 Nano vision profile. The Unbound artifact includes the Pixtral tower; Mistral only
# accepts a resident tower (3.1 GiB plus image workspace), which still fits with 1M FP8 KV on a
# 3090 when the routed experts stay in host RAM.
{ backends, reasoning }:
{
  name = "Mistral 5 Nano 95B-A7B VL Unbound (MXFP4, 1M)";
  backend = "ninfer";
  placement = "cuda0";
  useModelName = "mistral-5-nano-95b-a7b";
  macros.ctx = "1048576";
  cmd = ''
    ${backends.ninfer}/bin/ninfer-serve \
      /mnt/ssd/NInfer/Mistral-5-Nano-95B-A7B-Unbound-MXFP4-ninferall-v4.ninfer \
      --model-id mistral-5-nano-95b-a7b \
      --host 127.0.0.1 \
      --port ''${PORT} \
      --device 0 \
      --max-concurrency 1 \
      --max-context ''${ctx} \
      --kv-dtype fp8 \
      --expert-residency host \
      --expert-host-mib 31000 \
      --host-cache-mib 4096 \
      --expert-fxs \
      --expert-pal1 \
      --dense-bits mixed \
      --lm-head-q6 \
      --expert-cache-adaptive \
      --structured-output \
      --default-reasoning-effort high \
      --vision \
      --vision-residency resident
  '';
  metadata = {
    tags = [
      "text-generation"
      "vision"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.mistral5Ninfer;
    # The Unbound card's sampling contract runs a 16K answer ceiling.
    maxTokens = 16384;
  };
}
