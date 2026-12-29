# https://huggingface.co/hletrd/Qwen4-35B-A3B-Uncensored-GGUF
{ pkgs, lib, backends, reasoning }:
{
  name = "Qwen4 35B Uncensored VL (Q4_K_M, 512K)";
  backend = "llama-cpp";
  placement = "cuda0";
  macros.ctx = "524288";
  cmd = ''
    ${backends.llama-cpp}/bin/llama-server \
      --port ''${PORT} \
      -m /mnt/ssd/Models/Qwen4-Uncensored/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf \
      --mmproj /mnt/ssd/Models/Qwen4/mmproj-BF16.gguf \
      --mmproj-device none \
      -c ''${ctx} \
      -np 1 \
      -b 4096 \
      -ub 4096 \
      -ngl all \
      -dev CUDA0 \
      -ncmoe 40 \
      --moe-cache-mib 9000 \
      --moe-cache-cpu-share 0.5 \
      -fit off \
      -fa on \
      -ctk q4_0 \
      -ctv q4_0 \
      -t 6 \
      --load-mode mmap \
      --lazy-mode on \
      -ot per_layer_token_embd=CPU \
      --spec-type none \
      --temp 1.0 \
      --top-p 0.95 \
      --top-k 20 \
      --min-p 0.0 \
      --presence-penalty 0.0 \
      --chat-template-kwargs "{\"preserve_thinking\": true}"
  '';
  metadata = {
    tags = [
      "text-generation"
      "vision"
      "coding"
      "reasoning"
      "uncensored"
    ];
    reasoning = reasoning.qwen4LlamaCpp;
  };
}
