# Maya

Upstream Maya CUDA inference for the RTX 3090 (`sm_86`), with an OpenAI/Anthropic-compatible server and optional CPU/CUDA vision encoder. Inkling is enabled by default; GLM is optional. Weights and model runtime settings are separate.

```sh
nix build .#packages.x86_64-linux.maya --max-jobs 0
```

Provides `maya-server`, `maya-tokenizer`, `maya-ik2` and, by default, `maya-vision`. The server selects the real engine; `--engine mock` is only for testing. The configured builder publishes successful builds to Attic.

Select components through the package override:

```nix
pkgs.reichard.maya.override {
  engines = [ "inkling" "glm" ]; # Default: [ "inkling" ].
  visionSupport = true;         # Default: true.
}
```

The GLM engine adds `maya` and `maya-glm-pack`, including its pinned GGUF preparation dependencies. `visionSupport = false` omits the encoder. The upstream setup/download manager and other model engines are not included. GLM CPU calibration defaults to writable XDG state; `MAYA_GLM_CPU_CAL` overrides it.

## Model preparation

Download the revision-pinned weights (about 18.9 GB total), with SHA-256 verification and resumable transfers:

```sh
bash packages/maya/download-inkling-models.sh /mnt/ssd/Maya/Inkling-2-Mini
```

The helper pins the original `inkling2` files for reproducibility; Unsloth replaced its repository-root GGUF with `inkling2_loop`. Upstream Maya also supports fixed-loop variants, but these profiles retain the verified original weights, separately from llama.cpp's files.

With those files in the model directory:

```sh
package=$(readlink -f result)
data=/mnt/ssd/Maya/Inkling-2-Mini
share=$package/share/maya

"$package/bin/maya-tokenizer" \
  --gguf "$data/Inkling-2-Mini-UD-Q4_K_XL.gguf" \
  --out "$data/ik2" --chat-template "$share/tools/ik2/chat_template.jinja" --check

jq -n --arg package "$package" --arg data "$data" '{
  exe: ($package + "/bin/maya-ik2"),
  args: ["--model", ($data + "/Inkling-2-Mini-UD-Q4_K_XL.gguf"),
         "--max-context", "344064", "--kv-streaming", "off", "--drafting", "off"],
  gpu: 1,
  env: {IK2_KV: "fp8", IK2_REQUIRE_RESIDENT: "1", IK2_BATCH_PREFILL: "1"},
  tokenizer: ($data + "/ik2/tokenizer"),
  model_name: "inkling-2-mini", reasoning_effort: "high", model_management: false,
  vision: {exe: ($package + "/bin/maya-vision"),
           mmproj: ($data + "/mmproj-BF16.gguf"),
           gpu: false, resident: true, threads: 6}
}' > "$data/config.json"

"$package/bin/maya-server" --config "$data/config.json" --host 127.0.0.1 --port 18000
```

Keep the config in writable storage: the server persists settings and history beside it. Use absolute input paths; the config directory is not their base. Manage engine settings by editing this JSON and restarting; upstream's Models dashboard expects a different config naming/layout and does not manage this Inkling configuration. The chat UI and HTTP API remain available. Inkling supports text and images, not video; a local patch corrects upstream's advertised capabilities.

The two llama-swap profiles keep expert/dense compute weights and the active FP8 KV cache in VRAM, without a drafter. Maya's input-embedding lookup remains host-side:

| Profile | Vision placement | Context |
|---|---|---:|
| `inkling-2-mini-maya-cpu-vision-vl-cuda0` | CPU / RAM | 344,064 |
| `inkling-2-mini-maya-gpu-vision-vl-cuda0` | RTX 3090 VRAM | 262,144 |

Both profiles passed upstream capacity/performance checks on the RTX 3090: 330K/250K cold text tokens, then image input. Their middle-marker checks passed through 64K but failed at the deepest probes; this does not establish long-context quality parity. GPU vision uses `vision.gpu = true` and `vision.resident = true`. Both profiles set the local `IK2_REQUIRE_RESIDENT=1` guard against host expert offload and active KV streaming. Inactive conversations may still be parked in RAM and restored to VRAM before inference.

The example above uses CPU vision. The downloaded DSpark drafter is optional and trades context capacity for speculative decoding; neither profile enables it.

The build runs selected engines' upstream Python tests, capability/vision-device regression tests, and an installed-package smoke test covering component selection, executable loading, mock HTTP chat, health, model listing, and the chat UI. It does not run GPU inference or download model weights.
