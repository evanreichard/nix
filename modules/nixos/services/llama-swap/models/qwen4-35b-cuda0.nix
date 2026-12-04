# https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF
{ pkgs, lib, backends, reasoning }:
{
  name = "Qwen4 35B (UD-Q4_K_XL)";
  backend = "llama-cpp";
  placement = "cuda0";
  macros.ctx = "262144";
  cmd = ''
    ${backends.llama-cpp}/bin/llama-server \
      --port ''${PORT} \
      -m /mnt/ssd/Models/Qwen4/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf \
      -c ''${ctx} \
      -np 1 \
      -ngl all \
      -dev CUDA0 \
      -ncmoe 40 \
      --moe-cache-mib 14000 \
      -fit off \
      -fa on \
      -ctk q8_0 \
      -ctv q8_0 \
      -t 6 \
      --load-mode mmap \
      --lazy-mode on \
      -ot per_layer_token_embd=CPU \
      --spec-type draft-mtp \
      --spec-draft-n-max 1 \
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
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.qwen4LlamaCpp;
  };
}
