# https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF
{ pkgs, lib, backends, reasoning }:
{
  name = "Qwen4 35B VL (UD-Q4_K_XL, 512K, Dual)";
  backend = "llama-cpp";
  placement = "dual";
  macros.ctx = "524288";
  cmd = ''
    ${backends.llama-cpp}/bin/llama-server \
      --port ''${PORT} \
      -m /mnt/ssd/Models/Qwen4/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf \
      --mmproj /mnt/ssd/Models/Qwen4/mmproj-BF16.gguf \
      --mmproj-device CUDA1 \
      -c ''${ctx} \
      -np 1 \
      -b 3072 \
      -ub 768 \
      -ngl all \
      -dev CUDA0,CUDA1 \
      -sm layer \
      -ts 75,25 \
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
    ];
    reasoning = reasoning.qwen4LlamaCpp;
  };
}
