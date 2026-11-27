# Maya Inkling Mini

Native Inkling 2 Mini inference for the RTX 3090 (`sm_86`), with the Python OpenAI/Anthropic-compatible server and a CPU/CUDA vision encoder. Weights are not included.

```sh
nix build .#packages.x86_64-linux.maya-inkling-mini --cores 2
```

Provides `maya-ik2`, `maya-vision`, `maya-inkling-server`, and `maya-inkling-tokenizer`. The server wrapper selects the real engine by default; `--engine mock` is only for testing.

## Model preparation

Download the revision-pinned weights (about 18.9 GB total), with SHA-256 verification and resumable transfers:

```sh
bash packages/maya-inkling-mini/download-models.sh /mnt/ssd/Maya/Inkling-2-Mini
```

**Use the original `inkling2` layout.** Unsloth replaced the root GGUF with `inkling2_loop` on November 23; both the Maya engine and its pinned vision encoder reject that layout. The helper pins the original files, now also available under `Old_Support`, and keeps them separate from the existing llama.cpp profile's weights. The upstream quick-start's unpinned download command is stale.

With those files in the model directory:

```sh
package=$(readlink -f result)
data=/mnt/ssd/Maya/Inkling-2-Mini
share=$package/share/maya-inkling-mini

"$package/bin/maya-inkling-tokenizer" \
  --gguf "$data/Inkling-2-Mini-UD-Q4_K_XL.gguf" \
  --out "$data/ik2" --chat-template "$share/tools/ik2/chat_template.jinja" --check

jq --arg package "$package" --arg data "$data" '
  .exe = ($package + "/bin/maya-ik2") |
  .args[1] = ($data + "/Inkling-2-Mini-UD-Q4_K_XL.gguf") |
  .tokenizer = ($data + "/ik2/tokenizer") |
  .vision.exe = ($package + "/bin/maya-vision") |
  .vision.model = .args[1] |
  .vision.mmproj = ($data + "/mmproj-BF16.gguf")
' "$share/docs/inkling2-mini/ik2-mini-long.json" > "$data/config.json"

"$package/bin/maya-inkling-server" --config "$data/config.json" --host 127.0.0.1 --port 18000
```

Keep the config in writable storage: the server persists settings and history beside it. Use absolute input paths; the config directory is not their base. Manage engine settings by editing this JSON and restarting; upstream's Models dashboard expects a different config naming/layout and does not manage this Inkling configuration. The chat UI and HTTP API remain available. Inkling supports text and images, not video; a local patch corrects upstream's advertised capabilities.

The two llama-swap profiles keep every language-model weight and the active FP8 KV cache in VRAM, without a drafter:

| Profile | Vision placement | Context |
|---|---|---:|
| `inkling-2-mini-maya-cpu-vision-vl-cuda0` | CPU / RAM | 344,064 |
| `inkling-2-mini-maya-gpu-vision-vl-cuda0` | RTX 3090 VRAM | 262,144 |

The CPU-vision profile passed a 330K-token text-and-image probe. GPU vision uses the same encoder with `vision.gpu = true` and `vision.resident = true`. Both profiles set the locally added `IK2_REQUIRE_RESIDENT=1`: startup fails rather than falling back to host experts or managed-memory KV. Inactive conversations may still be parked in RAM and restored to VRAM before inference.

The example above uses CPU vision. The downloaded DSpark drafter is optional and trades context capacity for speculative decoding; neither profile enables it.

The build runs upstream Inkling tokenizer/frontend tests, capability-metadata regression tests, and an installed-package smoke test covering executable loading, mock HTTP chat, health, model listing, and the chat UI. It does not run GPU inference or download model weights.
