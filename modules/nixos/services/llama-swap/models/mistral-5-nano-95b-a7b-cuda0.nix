# https://huggingface.co/schlambo/Mistral-5-Nano-95B-A7B-Unbound-NInfer
#
# Mistral 5 Nano (95B total / 7B active, 28 routed MoE layers x 512 experts top-10) served by the
# NInfer-3090 fork. Weight bits: MXFP4 routed experts, 6-bit dense/shared/latent/attention
# projections (--dense-bits mixed), 6-bit output head (--lm-head-q6), FP8 KV - about 5.1 bpw
# average, and FP8 is also the KV format the engine's host-pinning estimate assumes.
#
# Host RAM, not VRAM, is the tight resource here. The fork sizes its pinned expert tier for a
# 32 GB host: 26,500 MiB of experts plus --host-cache-mib, where --expert-fxs keeps the VRAM and
# host tiers disjoint so no expert is SSD-only at startup. Do not raise --expert-host-mib toward
# the fork's 48,000 MiB "64 GB host" figure while strata-host holds its 41 GiB on this machine:
# 94 GiB total, ~52 GiB available, and 48 GiB of pinned experts plus an 8 GiB cache would not
# fit. --expert-cache-adaptive requires --max-concurrency 1 without --spec mtp or
# --tensor-parallel.
{ pkgs, lib, backends, reasoning }:
{
  name = "Mistral 5 Nano 95B-A7B Unbound (MXFP4, 512K)";
  backend = "ninfer";
  placement = "cuda0";
  useModelName = "mistral-5-nano-95b-a7b";
  macros.ctx = "524288";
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
      --expert-host-mib 26500 \
      --host-cache-mib 4096 \
      --expert-fxs \
      --expert-pal1 \
      --dense-bits mixed \
      --lm-head-q6 \
      --expert-cache-adaptive \
      --structured-output \
      --default-reasoning-effort high
  '';
  metadata = {
    tags = [
      "text-generation"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.mistral5Ninfer;
    # The Unbound card's sampling contract runs a 16K answer ceiling.
    maxTokens = 16384;
  };
}
