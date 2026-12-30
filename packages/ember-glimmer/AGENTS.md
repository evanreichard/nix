# Ember Glimmer Package

Builds Kryzern's Ember engine at tag v2.3.0 (rev `e3cf75e7b6a3bf1eef8e5bba9d07553e837ca3ce`) for
the RTX 3090. `src/glimmer/glimmer_worker.cu` is the whole engine; the upstream `build_glimmer.sh`
only wraps one nvcc call, so `default.nix` repeats it with `sm_86` and the merged cudart headers.
The binary links no dynamic CUDA runtime, so no CUDA path is needed at runtime beyond the driver
runpath.

`bin/ember-glimmer-serve` wraps the stdlib `ember_glimmer_serve.py` in a python with pillow and
numpy for the zero-VRAM vision path. The worker is installed beside the script in
`libexec/ember-glimmer/`, which is where the script's default `--worker` lookup finds it.

`download-model.sh` pins `Kryzern/Ember-Glimmer-1.5-30B` (four EXL3 shards, the vision file, the
tokenizer and configs) and `Honkware/Muse-Glimmer-1.5-30B-assistant-exl3-2.8bpw` into
`/mnt/ssd/Ember/Ember-Glimmer-1.5-30B`, with the DFlash-2 assistant at
`<model>/assistant/model.safetensors` where the worker auto-detects it. Context is capped at
262,144 by the hybrid Q4/FP16 KV cache (all VRAM on the 3090).
