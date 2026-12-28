# Viggle Turbo v0.3 on the 1080 Ti: merged Q4_K_M diffusion + Qwen3-VL-8B Q4 conditioner + Q8
# mmproj + VAE fit together. 768x1024, 6 steps took 54.3 s for the same reference-image edit.
{ backends }:
{
  name = "Qwen Image 2.1 Viggle Turbo v0.3 (Q4_K_M, 6-step)";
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
      --diffusion-model /mnt/ssd/StableDiffusion/QwenImage21/GGUF/Qwen-Image-2.1-viggle-turbo-v0.3-6step-Q4_K_M.gguf \
      --vae /mnt/ssd/StableDiffusion/QwenImage21/qwen_image_2.1_vae_bf16.safetensors \
      --llm /mnt/ssd/Models/Qwen3VL/Qwen3VL-8B-Instruct-Q4_K_M.gguf \
      --llm_vision /mnt/ssd/Models/Qwen3VL/mmproj-Qwen3VL-8B-Instruct-Q8_0.gguf \
      --cfg-scale 1.0 \
      --sampling-method euler \
      --steps 6 \
      --sigmas "1.0,0.9375,0.875,0.75,0.5,0.25,0.0" \
      --rng cuda
  '';
  metadata = {
    tags = [
      "image-edit"
      "image-generation"
    ];
  };
}
