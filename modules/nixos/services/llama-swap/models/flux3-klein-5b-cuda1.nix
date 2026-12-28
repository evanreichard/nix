# FLUX.3 Image Klein on the 1080 Ti. Q6_K diffusion + Qwen3-VL-4B Q8_0 conditioner + FLUX.2 VAE
# fit together on 11 GiB; 768x1024, 8 steps takes ~67 s with --vae-tiling.
{ pkgs, lib, backends, reasoning }:
{
  name = "FLUX.3 Image Klein (Q6_K, 8-step)";
  backend = "stable-diffusion";
  placement = "cuda1";
  checkEndpoint = "/";
  env = [ "CUDA_VISIBLE_DEVICES=1" ];
  cmd = ''
    ${backends.stable-diffusion-cpp}/bin/sd-server \
      --listen-port ''${PORT} \
      --cors-origins https://llm-api.va.reichard.dev \
      --diffusion-fa \
      --vae-tiling \
      --diffusion-model /mnt/ssd/StableDiffusion/Flux3Klein/flux3-image-klein-Q6_K.gguf \
      --vae /mnt/ssd/StableDiffusion/Flux2Klein/flux2_ae.safetensors \
      --llm /mnt/ssd/Models/Qwen3VL/Qwen3VL-4B-Instruct-Q8_0.gguf \
      --cfg-scale 1.0 \
      --steps 8 \
      --sampling-method euler \
      --rng cuda
  '';
  metadata = {
    tags = [
      "image-edit"
      "image-generation"
    ];
  };
}
