# https://huggingface.co/WaveCut/Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-NInfer-all
# 2.40 bpw Q2_0 artifact of Qwen3.8-Flash-Next (125B MoE, 6B active, 512 experts) plus the
# dedicated IQ4_NL n-gram table; experts stay in pinned host RAM with the busiest cached on GPU.
{ pkgs, lib, backends, reasoning }:
{
  name = "Qwen3.8 Flash Next (NInfer Q2_0, 256K)";
  backend = "ninfer-glimmer";
  placement = "cuda0";
  # The ninfer server rejects the llama-swap model ID, so rewrite the body to its --model-id.
  useModelName = "qwen3.8-flash-next";
  macros.ctx = "262144";
  cmd = ''
    ${backends.ninfer-glimmer}/bin/ninfer-serve \
      /mnt/ssd/NInfer/Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-ninfer-v3.ninfer \
      --ngram-table /mnt/ssd/NInfer/Qwen3.8-Flash-Next-ngram-table-IQ4_NL-ninfer-v3.ninfer \
      --model-id qwen3.8-flash-next \
      --host 127.0.0.1 \
      --port ''${PORT} \
      --device 0 \
      --expert-residency host \
      --max-context ''${ctx} \
      --kv-dtype int8 \
      --vision \
      --structured-output \
      --default-reasoning-effort xhigh
  '';
  metadata = {
    tags = [
      "text-generation"
      "vision"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.qwen38FlashNextNinfer;
    maxTokens = 32768;
    streamIdleTimeoutMs = 900000;
  };
}
