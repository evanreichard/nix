# Use Unsloth's Mainline_Support weights; the root GGUF uses a different tensor layout.
{ backends, reasoning, ... }:
{
  name = "Inkling 2 Mini VL (UD-Q4_K_XL)";
  backend = "llama-cpp";
  placement = "cuda0";
  macros.ctx = "262144";
  cmd = ''
    ${backends.llama-cpp}/bin/llama-server \
      --port ''${PORT} \
      -m /mnt/ssd/Models/Inkling-2-Mini/Inkling-2-Mini-UD-Q4_K_XL.gguf \
      --mmproj /mnt/ssd/Models/Inkling-2-Mini/mmproj-F16.gguf \
      -c ''${ctx} \
      --parallel 1 \
      --jinja \
      -dev CUDA0 \
      -ngl all \
      -fit off \
      -fa on \
      -ctk q8_0 \
      -ctv q8_0 \
      -ub 32 \
      --temp 1.0 \
      --top-p 1.0 \
      --top-k 0 \
      --min-p 0.0
  '';
  metadata = {
    tags = [
      "text-generation"
      "coding"
      "vision"
      "reasoning"
    ];
    reasoning = reasoning.inkling2LlamaCpp;
  };
}
