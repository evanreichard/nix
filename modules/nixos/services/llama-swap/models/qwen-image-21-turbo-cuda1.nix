# Qwen Image 2.1 Turbo on the 1080 Ti: Q4_K_M diffusion + Qwen3-VL-8B Q4 conditioner + Q8 mmproj
# + VAE peak under 11 GiB. 768x1024, 8 steps took 63.1 s for a reference-image edit.
{ backends }:
{
  name = "Qwen Image 2.1 Turbo (Q4_K_M, 8-step)";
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
      --diffusion-model /mnt/ssd/StableDiffusion/QwenImage21/GGUF/qwen-image-2.1-turbo-Q4_K_M.gguf \
      --vae /mnt/ssd/StableDiffusion/QwenImage21/qwen_image_2.1_vae_bf16.safetensors \
      --llm /mnt/ssd/Models/Qwen3VL/Qwen3VL-8B-Instruct-Q4_K_M.gguf \
      --llm_vision /mnt/ssd/Models/Qwen3VL/mmproj-Qwen3VL-8B-Instruct-Q8_0.gguf \
      --cfg-scale 1.0 \
      --sampling-method euler \
      --steps 8 \
      --sigmas "1.0,0.978453,0.95418,0.926626,0.89508,0.845148,0.704534,0.414568,0.0" \
      --rng cuda
  '';
  metadata = {
    tags = [
      "image-edit"
      "image-generation"
    ];
  };
}
