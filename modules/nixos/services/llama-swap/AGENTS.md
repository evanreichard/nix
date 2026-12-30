# llama-swap Module — Agent Guide

## Layout

```
config.nix          aggregator: imports models/, derives the matrix, sets globals
lib.nix             helper entrypoint - NOT lib/default.nix, see below
lib/backends.nix    server binaries, docker scaffolding, the one cmd builder
lib/reasoning.nix   reasoning profiles
lib/matrix.nix      concurrency matrix, derived from placement
peers.nix           remote OpenAI-compatible backends, derived from providers/
providers/          shared provider registry and raw `/models` snapshots
scripts/            provider snapshot updater and llama-cpp-bisect-context
setup-qwen38-vllm.sh  one-time preparation of the HyperQwen model directory
```

A model file returns an attrset from `{ pkgs, lib, backends, reasoning }` and adds two
attributes that are ours rather than llama-swap's: `backend` (`llama-cpp`, `ik-llama-cpp`,
`maya`, `vllm-hyperqwen`, `stable-diffusion`, `comfyui`) and `placement`
(`cuda0`, `cuda1`, `dual`). `config.nix` strips both before rendering. `backend` selects the
llama.cpp preset list in `default.nix`; `placement` generates the matrix, so a new model file
joins the concurrency matrix by existing rather than by being added to a table.

The helper entrypoint is `lib.nix`, not `lib/default.nix`: snowfall-lib treats every
`default.nix` under `modules/nixos` as a NixOS module and would call it with module
arguments instead of `{ pkgs }`.

`cmd` stays a literal command line in the model's own file. There is deliberately no
llama.cpp command generator - the flags are the tuning knowledge, and the variance between
entries (`-np 2 -kvu`, `-ncmoe 26`, `-lm none`, `-ot per_layer_token_embd.weight=CPU`) is
the point. `lib/backends.nix` holds only invariants: binaries, the `dockerModel` wrapper
that supplies `cmdStop`/`proxy`/`checkEndpoint`, `hyperQwenCmd`, whose whole command is
environment variables, and the `comfyui*` helpers, where the command is invariant because
ComfyUI takes its configuration from workflows rather than flags.

Any change to model definitions can be proved by rendering the config before and after and
comparing - the module's output is a single JSON document:

```bash
nix eval --raw '/etc/nixos#nixosConfigurations.lin-va-desktop.config.sops.templates."llama-swap.json".content' | jq -S .
```

## Model ID Convention

Use `<family>-<size>[-backend/variant][-context][-vl]-<placement>`. Omit `thinking` from IDs, use `vl` for vision-language models, and keep placement as the final suffix (`cuda0`, `cuda1`, or `dual`). Keep quantization and richer behavior details in the display `name` unless they are needed to distinguish two active configs for the same family/placement.

`comfyui_auto` is the one exemption: llama-swap hardcodes that ID for its `/comfyui`
endpoint, so the file cannot carry a placement suffix.

## Reasoning Metadata

Reasoning-capable models use `metadata.reasoning` profiles from `lib/reasoning.nix` as the client-neutral source of truth. Record only verified native modes, levels, defaults, and request controls; `location = "chat_template_kwargs"` denotes a nested template argument and `location = "request"` a top-level API field. Models with only an on/off switch declare `controls.enabled` without `controls.level`; clients represent that as an off/enabled toggle. Pi-specific level mapping belongs in `modules/home/programs/terminal/pi/lib.nix`.

`config.nix` adds Aethera's `metadata.aethera` discovery envelope to every model, derived from `metadata.tags`, `macros.ctx`, `metadata.maxTokens`, and `metadata.reasoning`; do not hand-write the envelope per model. Tags map to capabilities (`vision` → `image-input`, `image-generation`, `image-edit`), so new capabilities belong in that mapping. Aethera only accepts native levels it can represent: always-on profiles cannot advertise `none`.

Two pi behaviors constrain what a profile must declare. pi forwards an unmapped level verbatim (`thinkingLevelMap[level] ?? level`), so every pi level must resolve to a native one or a strict backend answers 400; pi's `lib.nix` fills the gaps with the nearest native level. Separately, pi's default `openai` thinking format can only disable reasoning via a `thinkingLevelMap.off` string, so a profile whose `enabled` control is a top-level `enable_thinking` field gets `compat.thinkingFormat = "qwen"` instead — otherwise switching thinking off silently changes nothing.

## Inkling 2 Mini (Maya)

These profiles use the original `inkling2` GGUF, not the identically named `inkling2_loop` file
now at Unsloth's repository root. `packages/maya/download-inkling-models.sh` pins and checksums
the verified layout, projector, and drafter; upstream supports other layouts, but their quality
and budgets are not interchangeable measurements. Keep these under `/mnt/ssd/Maya/Inkling-2-Mini`;
generate the tokenizer with the packaged Thinking Machines template, not the embedded template.

The native server needs writable configuration-adjacent state. `mayaCmd` copies declarative
JSON into the service's private `StateDirectory` on launch; weights stay read-only under the
service sandbox. `gpu = 0` is the PCI-order RTX 3090 (NVML index 0 since the GPU slot swap, matching
llama.cpp's CUDA0). CPU vision
uses no VRAM; disabling it alone does not buy additional context. Both profiles set the local
`IK2_REQUIRE_RESIDENT=1` guard because upstream silently falls back to host experts when VRAM
is short. The resident path keeps expert/dense compute weights and active KV in VRAM; input
embedding lookup remains host-side. Profiles disable KV streaming and drafting; inactive
conversations can still park KV in RAM and restore it before inference.

Vision needs its own llama.cpp tree: native GLM's ggml patches and the encoder's F32-accumulation
patches are not interchangeable. CPU/GPU encoder outputs on the two color fixtures had cosine
similarity above 0.9999 with the upstream v1.1.94 pin.

Validated v1.1.94 capacity with FP8 KV and 384 generated tokens, all cold prefixes:

| Vision | Configured Context | Actual Prompt | Prefill | Decode | Minimum Sampled Free VRAM |
|---|---:|---:|---:|---:|---:|
| CPU | 344,064 | 330,112 | 274.6 s | 22.7 tok/s | 637 MiB |
| GPU | 262,144 | 250,113 | 183.8 s | 53.8 tok/s | 648 MiB |

Image input worked after both deep probes. The middle-marker checks passed through 64K but
failed at 250K/330K; capacity and speed are validated, long-context quality parity is not.

For text probes with `reasoning_effort = none` and no tools, Maya's chat `/tokenize` result
excludes the answer prefix `<|message_model|><|content_text|>` appended by `Service.prepare`.
Tokenize that prefix separately and add its count before comparing against actual prompt usage.

## Mistral 5 Nano (NInfer-3090)

`mistral-5-nano-95b-a7b-vl-cuda0` serves the Unbound fine-tune of
`mistralai/NemoChonk-Nano-95B-A7B-Preview` (95B total / 7B active, 28 routed MoE layers x 512
experts top-10) on the `packages/ninfer` build of the `schlambos/ninfer-nemochonk-3090` fork.
One pre-converted 57.8 GiB v4 `.ninfer` file lives at `/mnt/ssd/NInfer/`;
`packages/ninfer/download-mistral-5-nano.sh` pins its SHA-256. Weight bits: MXFP4 routed experts,
6-bit dense/shared/latent/attention projections (`--dense-bits mixed`), 6-bit output head
(`--lm-head-q6`) and FP8 KV - about 5.1 bpw average, and FP8 is also the KV format the fork's
host-pinning estimate assumes.

Host RAM, not VRAM, bounds this profile. The fork's validated 32 GB host config pins 26,500 MiB of
experts with `--expert-fxs`, which keeps the VRAM and host expert tiers disjoint, plus a prefix
checkpoint store. This machine pins 31,000 MiB: at 26,500 the plan left 1,174 expert slots
(~2.8 GiB) SSD-only, read from the exFAT artifact and ~5 s slower per cold prefill until the page
cache warmed; 31,000 clears `ssd_only` to 0 (host 10,014 slots pinned, 34 GiB host used, 59 GiB
available). The fork's 48,000 MiB "64 GB host" figure still does not fit beside strata-host's 41
GiB. `--expert-cache-adaptive` requires `--max-concurrency 1` without `--spec mtp` or
`--tensor-parallel`, leaving the profile single-slot with no drafting.

Reasoning is always on: the template accepts `low`, `high` (default) and `max`, and the engine maps
every other requested effort to the nearest accepted one, so `none`/`off` arrives as `low`. A
reasoning block can appear even at `low`. The profile enables `--vision --vision-residency resident`
at the 1,048,576 context maximum. Its
memory plan on this host: weights 3.22 GiB, expert cache 10.9 GiB, pinned host weights 25.9 GiB,
state 5.39 GiB, workspace 4.55 GiB, runtime 20.8 GiB, leaving 473 MiB free. Red/blue 512x512 image
checks passed at low effort (406 prompt tokens, 8.3 s and 9.0 s); startup took 2m14s.

Startup reads the pinned host weights from `/mnt/ssd` (372 MiB/s measured at 26,500 MiB) and
serves ready roughly 2.5 min after launch, inside the 500 s global health-check timeout.

Measured on this host (Ryzen 5 5600X) at the current PCIe 3.0 x8 slot, cold-prefix
(`--no-prefix-reuse`, no `--host-cache-mib`), single slot, `reasoning_effort=low` and zero cached
prefix tokens:

| Prompt tokens | Prefill tok/s | Decode tok/s |
|---:|---:|---:|
| 792 | 256 | 56 |
| 1,557 | 437 | 52 |
| 3,071 | 742 | 48 |
| 6,104 | 1,222-1,293 | 49-56 |
| 48,567 | 2,882 | 53 |

Forced 384-token completions at ~750 prompt tokens decode 52-53 tok/s. The old 2,069/268,
8,205/775-995 and 63,991/2,883 prefill rows reproduce here; the old 67-73 decode row does not
occur cold. With the deployed profile's prefix cache on (4 GiB host cache), a five-turn short
conversation reuses 34-245 prompt tokens per turn (prior prompt only, none of the prior
completion), processes 35-81 new tokens in 0.95-1.33 s, and decodes at 61-70 tok/s, ~2.7-3.3 s per
turn. The 67-73 tok/s figures are the prefix-cached workflow, not cold-prefix decode.

Short-prompt prefill is dominated by a fixed expert-delivery cost, not compute: the 1M VL profile's
10.9 GiB VRAM cache holds 3,556 of 14,336 expert slots and the rest stream from pinned host memory
(~25.5 GiB) each prefill. On an Aethera request (4,165 prompt tokens) and a depth ladder at x8 with
a warm page cache: 1,003 tokens 211 tok/s (4.75 s), 4,165 785-819 (5.1-5.3 s), 7,856 1,375 (5.7 s),
62,680 2,925 (21.4 s); tail compute is ~2.9-3.1K tok/s and ~4.4 s is fixed. The same ladder on the
old x4 placement measured 129 / 427 / 786 / 3,121 tok/s at 7.8 / 9.8 / 10.0 / 20.1 s. Prefill
matches the fork's ~2,900 tok/s at 64K; decode runs below its claimed 96 tok/s because the 3090 is
on PCIe 3.0 x8 instead of the author's PCIe 4.0 x16, and the server logs `expert delivery: batched
copies unavailable; using individual copies`. Cold-prefix scoring requires `--no-prefix-reuse`,
which the engine refuses beside `--host-cache-mib`; the deployed profile keeps prefix reuse on with
the 4 GiB host cache, so `bench.py` needs a `--no-prefix-reuse`, no-`--host-cache-mib` server to
score this model.

Tested no-ops on the 4,165-token request: `--prefill-chunk 4096` (the engine clamps host-expert
prefill rows to 2048), `--prefill-cublas`, `--fast-prefill`, `--expert-rans`, `--expert-pal2`, and
`--expert-dma-share 1` (5.30 s against auto's 5.09 s once the page cache was warm). Further tuning
at x8 on the prefix-cached workflow (baseline 61-70 tok/s decode): `--spec mtp --draft-tokens 3
--draft-min-p 0.5` (must drop `--expert-cache-adaptive`) decodes 45-50 tok/s; `--fp8-fuse-rmsnorm
--fp8-fuse-gated-norm --mlp-a8-decode` is within noise (61-73); `--expert-route-bias 0.1` is
rejected for Mistral 5 ("runs all ten routed experts ... without ... a route bias");
`--expert-lock` is mutually exclusive with `--expert-fxs`; and `--expert-dma-share 0.5
--expert-cpu-threads 12` drops decode to 33-51 tok/s, so leave the measured auto split. Startup is
2m20s with a warm page cache (3m03s cold). Dropping to 524,288 context frees only 266 MiB of expert
cache (11,410 vs 11,144 MiB) and lands at 9.5 s at x4, so the VL profile keeps 1M. Vision must stay
resident: the engine rejects `--vision-residency cpu|overlay` for Mistral 5 with "runs with context
lookup or up to three MTP drafts", and `--lm-head-q4` shrinks the cache to 10.3 GiB against `-q6`.

## Muse Glimmer 1.5 (Upstream NInfer)

Use `packages/ninfer-glimmer`, not the Mistral-3090 fork: that fork lacks the Glimmer backend
and misidentifies its artifact as Qwen3.5. The WaveCut v4 conversion preserves Meta's official
NVFP4 weight codes and includes DFlash2 and vision; `packages/ninfer-glimmer/download-model.sh`
pins revision and SHA-256. Ampere runs these weights as W4A16, not native FP4 arithmetic.
NVFP4 KV is a separate lossy quantization. The text-only `muse-glimmer-1.5-30b-cuda0` keeps
`--vision` off. `muse-glimmer-1.5-30b-vl-cuda0` enables `--vision --vision-residency overlay` and
raises context to 1,030,144. Its memory plan: weights 16.3 GiB, state 3.75 GiB, workspace 2.57 GiB,
runtime 6.33 GiB, 341 MiB free, with the 1510 MiB tower pinned in host RAM and streamed through a
60 MiB window (1.67 GiB host pinned); 1,032,192 fails on image/drafter workspace. Red/blue 512x512
image checks passed (532 prompt tokens, 1.1 s TTFT, 130 tok/s decode, 3/7 DFlash2 accepted);
startup took 35.6 s.

Upstream `7f427ed587b0` on this 3090, 524,288 allocated context, DFlash2 depth 7, lookup off,
low effort, 384 generated tokens and zero reused prefix tokens:

| Actual Prompt | Cold Prefill | Generation | Minimum Sampled Free VRAM |
|---:|---:|---:|---:|
| 63,969 | 1,078 tok/s | 49.9 tok/s | 1,647 MiB |
| 499,951 | 652 tok/s (767 s) | 14.9 tok/s | 1,655 MiB |

The user accepted the deep generation rate below the tuning skill's 20 tok/s floor and the
900-second request budget. A 600-second attempt timed out in prefill around 424K processed
positions; short-depth linear projections substantially underestimate deep latency. Omp consumes
`streamIdleTimeoutMs = 900000`; Pi 1.10 ignores that per-model compat field and instead needs
`httpIdleTimeoutMs = 900000` in its mutable `~/.pi/agent/settings.json` for long silent prefill.
No global Pi timeout was changed by this profile. The repeated database-record
workload's single audit marker was returned at 500K; this is not representative-code or broad
retrieval validation. No matched no-draft baseline or sampling-quality comparison was run.

Benchmarks used `--no-prefix-reuse`. The deployed command keeps a 4 GiB host checkpoint cache
for agent continuations and starts in about 24 s, leaving 1.45 GiB free at startup. That exact
command passed request-level efforts none/low/medium/high/xhigh, a strict tool-call/result
roundtrip, and strict JSON schema. It defaults to Meta's xhigh effort; measured speeds above
used low.

## Qwen4-35B-A3B (llama.cpp, Unsloth)

Both VL profiles share the original UD-Q4_K_XL shards under
`/mnt/ssd/Models/Qwen4/UD-Q4_K_XL/`. Their bytes match the still-resolvable Unsloth revision
`85a51187d937d87d799be9a10fa30732ee31432c` (the original download revision no longer resolves).
Shard SHA-256s: `c70ce391c1a6bb464837e52c5c5648292cb48b7ab38fb01b2238ed0676b97cb8`
and `419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4`.
The second shard is the 11.5 GB IQ4_NL Engram lookup table, not another expert shard;
CPU mmap/lazy placement reads its rows on demand. This is unrelated to speculative ngrams.

The projector is `/mnt/ssd/Models/Qwen4/mmproj-BF16.gguf`, pinned to the same revision,
SHA-256 `db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e`
(902,822,144 bytes; 860.98 MiB model plus encoding workspace). Single GPU uses CPU vision;
dual uses the 1080 Ti for vision to free the 3090 for text. The dual layout keeps active body
experts GPU-resident. Input embeddings and Engram stay host-side.

On b13085, all profiles allocate 524,288 context, use q4_0 K/V, one slot and six threads.
Cold 63,974-token mixed-source-code probes used the same warmup, 2K/8K screens, 384 output
tokens, thinking off, and zero reused prefix tokens. Score is prefill seconds + 2 × generation seconds.

| Profile | Prefill tok/s | Decode tok/s | Score | Minimum Free VRAM Including Quality Checks |
|---|---:|---:|---:|---:|
| Single, CPU-backed experts + 9,000 MiB cache | 924 | 49.8 | 84.6 s | 608 MiB |
| Dual, fast cold requests | 2,409 | 49.6 | 42.1 s | 758 MiB |

External Q8 MTP depth 3 measured 1,019 prefill / 74.6 decode tok/s (score 73.1 s), losing to
the non-MTP dual layout on cold latency; omit it for tool-heavy coding. Its separate full-context
attention/indexer cache and workspace compete with prefill resources. Standalone MTP heads
are not needed; retain the shared main shards unchanged, including their embedded head tensors.
Matched dual MTP-off engine tests were essentially flat between b12973/b13085 (~1,556/1,560 prefill and
42.8/43.0 decode tok/s); do not attribute placement/batch gains to the engine update alone.
On single GPU, larger expert caching beat permanent expert-layer placement; tested MTP layouts
did not beat the best MTP-off cold score. Logical/physical batch alignment mattered: at a 3,072
microbatch limit, increasing logical batch from 3,072 to 4,096 reduced observed prefill from
836 to 624 tok/s through smaller split batches.

Both selected layouts passed neutral 64K retrieval, red/blue image checks through
2048×2048, and a tool roundtrip. These are 64K-depth measurements, not full-512K throughput
or quality validation. Full-depth requests need the tuning skill's budget check. vLLM's
training-format claim is NVFP4 with an FP8 indexer, not llama.cpp q4_0; these flags quantize
the indexer too. Smoke checks establish neither training-format equivalence nor broad quality parity.

The native request-level effort control accepts `none` as an alias for `off`, plus `low`,
`high`, and `xhigh`; all were API-probed. Preserve-thinking stays enabled in the server
command. Publishing only the request effort control lets Pi use its OpenAI dialect and
map off to none, avoiding conflicting template `enable_thinking`/effort arguments.

Pin this host with `-dev CUDA0`: CUDA0 is the 3090 and CUDA1 the 1080 Ti, and after the GPU slot
swap nvidia-smi/NVML indices agree (0 = 3090 at 08:00.0, 1 = 1080 Ti at 09:00.0).
`CUDA_VISIBLE_DEVICES=1` still selects the 1080 Ti.

## Muse Glimmer 1.5 Ember (Kryzern)

`muse-glimmer-1.5-30b-ember-vl-cuda0` is a second Glimmer 1.5 profile on a different engine:
`packages/ember-glimmer` wraps Kryzern's single-model worker (`glimmer_worker`, one nvcc compile)
and its stdlib Python OpenAI server, serving `Kryzern/Ember-Glimmer-1.5-30B` (EXL3 4.06 bpw,
12.85 GiB VRAM + 2.5 GiB pinned host) with the bundled 6-bpw EXL3 vision tower (0 persistent VRAM)
and Honkware's 2.8-bpw DFlash-2 assistant auto-loaded from `<model>/assistant`.
`packages/ember-glimmer/download-model.sh` pins both revisions and SHA-256s. It sits alongside the
NInfer profile rather than replacing it: Ember caps at 262K context (Q4 global KV + FP16 SWA)
against NInfer's 512K, and its 4.06-bpw weights carry 0.0217-0.0265 KL against BF16 (0.002-0.006
on code and math) where Meta's NVFP4 in the NInfer profiles is near-lossless. Reasoning effort maps
off/none/minimal/low to strength 8, medium 32, high 256, xhigh/max 512, default high;
`metadata.maxTokens` 16384 is the serve default ceiling.

Load takes about 6 s warm (12.85 GiB weights in 5.3 s, 3.12 GB/s) and leaves 8.25 GiB free VRAM at
262,144. Measured on the 3090 at the 290 W power limit, greedy, effort low, 384 generated tokens
on the code workload: 1,121 tokens 0.81 s TTFT (1,378 tok/s prefill), 1,909 1.15 s (1,653), 7,826
4.04 s (1,937), 57,403 32.7 s (1,757 prefill, 43.7 decode tok/s), with 151 tok/s decode at 1.9K and
94 at 7.8K; a short code-writing prompt reached 183 tok/s. The GPU is pinned at the 290 W limit
with SM ~1,250 MHz of 2,100 max during decode, so the 295-331 tok/s 3090 figures reported for this
engine likely assume a stock power limit; a higher limit is the obvious next test.

Prefill is 1.6x the NInfer profile at 57K and far better for short prompts (no ~4.5 s expert
delivery floor), while deep decode is slightly below NInfer's 49.9 tok/s. Red/blue 512x512 vision
probes (531 prompt tokens, both colors named at effort none), a tool-call roundtrip and strict
JSON schema passed. `/health` answers only after the worker reports READY, so load sits inside
`healthCheckTimeout`.

## Qwen4 35B Uncensored (llama.cpp, hletrd)

`qwen4-35b-uncensored-vl-cuda0` mirrors the base single-GPU Qwen4 command against
`/mnt/ssd/Models/Qwen4-Uncensored/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf` (35,173,707,424
bytes, SHA-256 `2d14f6d780554dc64201d3877bae037aaff2c7d3e2df7c7563234da37b3b4bcd`,
hletrd/Qwen4-35B-A3B-Uncensored-GGUF revision `d5e6450a35044e1607ffc68a0834ecb3c779cc97`).
It reuses the pinned `/mnt/ssd/Models/Qwen4/mmproj-BF16.gguf`: the rank-3 ablation touched only
embeddings and layers 14-39, so the vision tower is Meta's weights (hletrd's re-upload differs
by 96 bytes). The card's Q4_K_M fidelity is the best of the uncensored builds measured against
Qwen4 BF16 - KL 0.0587 / top-1 90.5%, against 0.0895 (huihui-ai), 0.117 (AtomicChat), 0.131
(OpenUncensored). The shipped MTP drafters were not downloaded; single-GPU MTP layouts did not
beat the MTP-off cold score on the base, so `--spec-type none` is kept.

On b13085, the same 63,974-token mixed-source-code probe, 524,288 allocation, q4_0 K/V, 384
tokens, `reasoning_effort=off`, cold prefix: 947.7 prefill tok/s, 50.4 decode tok/s, score
82.7 s (base single-GPU profile: 924 / 49.8 / 84.6, inside run noise). Screens 2K 447/47.8,
8K 934/51.1, both gates passed at 8K. The server uses 23,263 MiB of the 3090 and sampled
772 MiB free after two image requests. Red/blue 512x512 center-square probes answered
`red`/`blue` through the CPU encoder (`--mmproj-device none`), `/props` reports vision, and
the loaded allocation read 524,288.

## stable-diffusion Configs

`sd-server` holds every component resident at once, so a 24 GiB card is budgeted against weights *plus* one decode graph. `z-image-turbo-cuda1` runs the Q8 model on the 1080 Ti with 6.9 GiB DiT in VRAM and the Qwen TE/VAE in RAM: 1024x1024, 8 steps took 55s on master-1352-400a530. Qwen Image weights already cost ~19.5 GiB (14.4 diffusion Q5_K + 4.8 Qwen2.5-VL TE + 0.24 VAE), and an untiled 1024x1024 `wan_vae` decode asks for 7.6 GiB against the ~5 GiB left — it fails at `decode_first_stage` after sampling has already succeeded, wasting the whole request. Both Qwen entries therefore pass `--vae-tiling`; sd.cpp's auto-fit retry does not rescue this. Chroma Radiance is exempt (pixel-space, no VAE), Z-Image-Turbo has headroom.

FLUX.2 Klein 9B is light on weights (14.1 GiB: 9.5 diffusion Q8_0 + 4.4 Qwen3-8B TE + 0.16 `flux2_ae`) and heavy on decode, so it needs `--vae-tiling` for reach rather than for fit. Measured on the 3090 at 4 steps:

| Resolution | Untiled | Tiled |
|---|---|---|
| 1024x1024 | 11.3 s, 6,658 MB decode buffer, 20.6 GiB peak | 12.5 s, 1,664 MB buffer, 14.9 GiB peak |
| 1536x1536 | fails: `vae decode compute failed while processing a tile` | 19.5 s, 16.2 GiB peak |
| 2048x2048 | same failure | 41.0 s, 18.4 GiB peak |

The decode buffer is flat under tiling, so 1.2 s at 1024x1024 buys every resolution up to klein's 4 MP ceiling. The `/v1/images/edits` path additionally encodes each reference image at ~3.4 GB untiled, which is why edits peak higher than generations at the same size.

Image edit on a vision-capable TE needs `--llm_vision` alongside `--llm`. Without the mmproj, sd.cpp logs `no vision weights detected, vision disabled` and silently drops reference images from LLM conditioning, leaving only the VAE ref latents — edits still run, so the loss shows up as weak prompt grounding rather than an error. FLUX.2 Klein is the exception by design: its TE is text-only Qwen3-8B, no mmproj exists, and reference images reach the model purely as VAE latents.

FLUX.3 Image Klein runs on the 1080 Ti as `flux3-klein-5b-cuda1`: Q6_K diffusion (4.6 GiB), Qwen3-VL-4B-Instruct Q8_0 conditioner (4.1 GiB), and FLUX.2 `flux2_ae.safetensors` (160 MiB) fit together; no mmproj is required for reference-image edits. At 768x1024, 8 steps, `--vae-tiling`, it completed a photo-to-anime edit in 66.8 s. The Q4/Q5/Q6/Q8 FLUX.3 GGUFs and Qwen3-VL-4B Q8_0 are under `/mnt/ssd/StableDiffusion/Flux3Klein/` and `/mnt/ssd/Models/Qwen3VL/`.

Qwen Image 2.1 Turbo and Viggle Turbo v0.3 also fit on the 1080 Ti using merged Q4_K_M GGUFs with the existing Qwen3-VL-8B Q4_K_M conditioner, Q8 mmproj, and `qwen_image_2.1_vae_bf16.safetensors` all on GPU. Same prompt and 768x1024 output: Turbo at 8 steps took 63.1 s (weights 4005 MiB diffusion + 5016 MiB conditioner + 644 MiB VAE); Viggle v0.3 at 6 steps took 54.3 s (4135 MiB diffusion + 5016 MiB conditioner + 644 MiB VAE). The GGUFs are in `/mnt/ssd/StableDiffusion/QwenImage21/GGUF/`; the full-precision cuda0 profiles remain unchanged.

Distilled/Lightning merges are configured as `--cfg-scale 1.0 --steps 4 --sampling-method euler_a --scheduler simple`; sd.cpp has no `beta` scheduler, so upstream `euler_ancestral/beta` advice maps to `simple` or `sgm_uniform`. A GGUF carrying the `__index_timestep_zero__` marker turns `zero_cond_t` on by itself. FLUX.2 Klein 9B is distilled the same way but is a Flow model, so it takes `euler` with sd.cpp's automatic flow shift; the non-distilled sibling is `klein-base-9B` and would need `--cfg-scale 4.0 --steps 20` instead.

Viggle's LoRA targets separate Qwen Image 2.1 `img_mlp.gate_layer` and `img_mlp.proj` weights; sd.cpp's quantized `gate_up` bases leave those adapter tensors unused, so use the original unfused Safetensors shards via their index file. Diffusers' six raw sigma nodes need a trailing `0.0` in sd.cpp's boundary format to retain six denoising calls.
Model flags migrate: `--qwen-image-zero-cond-t` and `--chroma-disable-dit-mask` were replaced by `--model-args qwen_image_zero_cond_t=true` / `--model-args chroma_use_dit_mask=false`, and `--clip-on-cpu`/`--vae-on-cpu` are deprecated in favor of `--backend te=cpu`/`--backend vae=cpu`. Diff `examples/common/common.cpp` against the pinned rev when bumping `packages/stable-diffusion-cpp` — a removed flag is a startup failure, not a warning. Current `sd-server` rejects non-IP `Host` headers unless the origin is allowlisted, so every sd-server model needs `--cors-origins https://llm-api.va.reichard.dev` or internal Aethera requests return 403.

## ComfyUI Config

llama-swap proxies ComfyUI but does not translate for it: `/v1/images/generations` routes on
the body's `model` field and ComfyUI serves no such endpoint. So `comfyui_auto` is one
opaque model ID covering every workflow, driven through `/upstream/comfyui_auto/...`;
`/comfyui/` is the browser door and the only path that may cold-start it.

The queue drain in `comfyuiStop` is load-bearing — see the comment there. Its 200 s ceiling
must stay under both `healthCheckTimeout` (the graceful window during a swap) and
`unloadTimeout` (TTL and manual unloads). A cmdStop that fails does not merely delay the
swap: llama-swap force-kills the `docker run` client, and the container keeps the VRAM.

`placement = "cuda0"` gives exclusive use of the 3090 while still allowing a cuda1 model
beside it. Intra-card use is unbudgetable — the graph's loader nodes decide what is
resident and ComfyUI caches across prompts — so the per-weight arithmetic above has no
ComfyUI equivalent.

This module launches and swaps ComfyUI; it does not configure it. `/mnt/ssd/ComfyUI/storage`
holds the ComfyUI tree, custom_nodes, their pip installs, workflows, and models — nothing in
Nix reconstructs it, so back it up. `/mnt/ssd/StableDiffusion` is mounted read-only so a
workflow can reach the sd.cpp weights; wiring that up (`extra_model_paths.yaml`, plus
ComfyUI-GGUF for GGUF loaders) happens in ComfyUI.

Pull `comfyuiImage` before the first swap-in, and pull it with the same
`${pkgs.docker}/bin/docker` the config calls. An interactive `docker` on this host is
podman-docker on the *rootless* socket, so the wrong one silently stores a second ~11.8 GiB
copy that llama-swap cannot use.

## Qwen4 Strata

The Qwen4 image uses a JSON launcher, unlike the legacy Qwen3.8 image's environment
launcher; retain `:sm86` for the latter. Runtime build provenance is in `strata-qwen4/`.
The prepared data under `/mnt/ssd/Strata/Qwen4-v0.2.29/prepared` was generated with
`qwen4_split_gguf.py`, `iq_pack.py --compat-bf16`, and a 40-layer/256-expert profile
(the helper defaults to 48 layers). Splitting/packing preserves expert bytes but rounds
some dense tensors to BF16; it is not a byte-identical representation of the original GGUF.
The Engram table and projector still come from the original `/mnt/ssd/Models/Qwen4` files.

The native application writes configuration-adjacent state. Its container uses the launcher's
UID/GID and private service state so application writes cannot leave root-owned configuration
that prevents the next launch; both model binds remain read-only. Preparation never runs
at model startup. The provisioned prepared directory must contain its `complete` marker.

An elastic GPU encoder reservation of 2048 MiB crossed the 500 MiB safety floor (458 MiB
free on the first image); 3072 MiB passed red/blue images through 2048×2048 with at least
871 MiB sampled free. Expert capacity restored from 8225 to 9295 after encoder unload,
and all three markers in a cached 128K conversation survived each image and unload.
NoSpec passed 500K retrieval with short answers; full-depth 384-token NoSpec performance
remains unmeasured. Do not describe configured 512K as a full-depth throughput result.

## Qwen3.8 Flash Next (NInfer Q2_0)

`qwen3.8-flash-next-ninfer-q2-cuda0` serves WaveCut's Q2_0 (2.40 bpw) NInfer v3 artifact of
Qwen3.8-Flash-Next on the upstream `packages/ninfer-glimmer` binary (rev 7f427ed, 2026-12-25),
with its separate IQ4_NL n-gram table. `packages/ninfer-glimmer/download-flash-next.sh` pins both
revisions and SHA-256s into `/mnt/ssd/NInfer/` (41.0 GB + 28.9 GB). Q2_0 is below the tuning
skill's Q4-class rule and was accepted by the user for this model.

The artifact carries the BF16 vision tower (0.9 GB) and the DFlash2 drafter; `--vision` is
required (the server otherwise answers 400 `vision_disabled`). Experts stay in pinned host RAM
(34.8 GiB pinned, 6 CPU threads write the misses) with an elastic VRAM expert cache
(18.3 GiB), int8 KV at 262,144 tokens (3.2 GiB pinned host + 396 MiB device, elastic),
dense weights 3.08 GiB and 383 MiB free on the 3090; startup reads the 34.8 GiB weights at
574 MiB/s and is ready in 1m8s. The n-gram table (28.9 GB) is read through the page cache, so
the host needs ~66 GiB RAM free while serving - do not run it beside strata-host's 41 GiB.

Measured on this 3090 (290 W limit, greedy, effort low, code workload, 262,144 allocation):
64,029 tokens 18.5 s prefill (3,462 tok/s) / 130 decode; 127,980 39.7 s (3,227) / 120; 255,882
87.4 s (2,929) / 98. Smaller 64K-context numbers were the same at 64K depth (3,434 prefill,
122-132 decode), so the 256K allocation costs ~92 MiB of expert cache and nothing at short
depth. Published 3090 350 W figures are 0.88 / 2.42 / 17.9 s TTFT, 3,400-3,600 prefill and
173 / 159 / 142 decode; the short-depth gap is the 290 W cap and first expert-cache fill.
This is ~3.5x the Strata IQ3_S profile on prefill and ~2x on decode at 64K. The profile is
`mode = "always"` - the chat template accepts only xhigh (default), medium and low with no off
state, and Aethera rejects `hybrid` without a working Off control. Red/blue 512x512 vision
probes (314 prompt tokens), a `get_weather` tool-call roundtrip and strict JSON schema passed.

## Strata Config (Qwen3.8 Flash Next)

`qwen3.8-flash-next-strata-sm86-cuda0` runs `gitea.va.reichard.io/evan/strata:sm86` with
`MODEL=IQ3_S`, 131,072 context, vision enabled, and `GPU=0`. The container must receive
CDI device 0 (the host RTX 3090), bind `/mnt/ssd/Strata/data` to `/data`, and use an
unlimited memlock ulimit; Strata's GPU index is local to that one exposed device. The first
setup plus engine load took about 12 minutes after the model download, so this profile keeps
a 900-second health timeout.

Strata does not include llama.cpp timing fields in OpenAI responses. Its `/metrics` endpoint
records per-request `prompt_ms`, `decode_ms`, `prompt_read`, and `output_tokens`; use those
fields when interpreting `bench.sh` runs. On this host's IQ3_S 131K profile with
`reasoning_effort=none`, the first/repeated 384-token short probes decoded at 55.6/68.4 tok/s,
and the copy probes at 38.3/54.4 tok/s. The 18K prefill probes took 37.4/0.1 seconds (cold /
cache hit), and the 47K deep probes took 51.1/1.1 seconds (cold / cache hit); the deep cold
probe decoded at about 56.8 tok/s.

## HyperQwen vLLM Configs (Qwen3.8-27B)

The six `qwen3.8-27b-{uncensored-,}vllm-*` entries run one prebuilt image from
[syv-ai/HyperQwen](https://github.com/syv-ai/HyperQwen) (renamed from
`syv-ai/qwen38-27b-rtx3090`; the GHCR package kept the old name, so its later tags are
stale) against prepared
model directories at `/mnt/ssd/vLLM/Models/Qwen3.8-27B-*`, fetched by
`setup-qwen38-vllm.sh`. The image carries patched vLLM 0.28.0, whose DFlash2 block drafter
support is native (the 0.27.1 backport is gone), plus the KVarN KV cache; nothing is built
from nixpkgs. Three context tiers, each in a base and an uncensored body, and every one of
them is a vision profile (`VISION=1`) — the `vl` marker is gone from the IDs because it no
longer distinguishes anything; the `vision` tag carries it instead.

`hyperQwenCmd` in `lib/backends.nix` renders the whole `docker run` from a model ID and a list of
environment variables. Profiles differ only by `CTX`, `MAX_LEN`, `VISION` and `MODEL` — the
container's `single-user/start_qwen.sh` derives attention backend, KV dtype, pinned pool
bytes, slot count and max-model-len from those, so serving flags do not belong in the model
file.

Pools below are what this 3090 resolved at boot, not upstream's published figures (they
agree except `CTX=fast`, where prefix caching costs a state page). The pinned image
(`sha-6a15595`, 2026-09-17) reproduces `CTX=fast` byte-for-byte — 68,605 tokens at
`65,536` max-model-len, `draft_logits=True`, k=7 — with the launcher's argv still carrying
`--kv-cache-memory=` and `--sse-keep-alive-interval 30`.

The pinned pool is *not* independent of `MAX_LEN`: raising `CTX=huge` from 245,760 to
262,144 changes the resolved mamba page padding and with it the token count, from 268,169
to 272,781 on the same 4.90 GiB pin — which is what makes the full 262,144 fit at 1.04x.
Both figures were read off a boot on 2026-09-16; do not carry one profile's pool over to
another.

| Model ID | Env | KV | Pool | Slots | `macros.ctx` |
|---|---|---|---|---|---|
| `qwen3.8-27b-vllm-64k-cuda0` | `CTX=fast VISION=1` | bf16 (FLASH_ATTN) | 68,605 tok / 5.2 GiB | 8 | 65536 |
| `qwen3.8-27b-vllm-128k-cuda0` | `CTX=long VISION=1` | int8 per-token-head (TRITON_ATTN) | 136,429 tok / 5.2 GiB | 4 | 131072 |
| `qwen3.8-27b-vllm-256k-cuda0` | `CTX=huge MAX_LEN=262144 VISION=1 MAX_SEQS=1` | KVarN 4/2-bit | 272,781 tok / 4.90 GiB | 1 (pin) | 262144 |

Each has a `qwen3.8-27b-uncensored-vllm-<tier>-cuda0` twin that adds only that tier's env
plus `MODEL=/app/models/Qwen3.8-27B-Uncensored-W4A16-AutoRound`; the geometry is identical
because the body is the same recipe at the same shapes.

Throughput on that same image, one greedy request per probe with thinking off — a regression
baseline, not a capacity plan, since single requests move ±25%:

| Profile | 384-tok decode | copy-shaped probe, 210 tok | decode at depth |
|---|---|---|---|
| `CTX=fast` | 129 tok/s (itl 7.6 ms) | 300 tok/s | 129 @ 15.6k |
| `CTX=long` | 121 (8.1 ms) | 229 | 90 @ 33.8k (cold prefill 744 tok/s) |
| `CTX=huge` | 113 | 204 | 61 @ 39k |

All six set `SPEC=dflash2 PREFIX_CACHE=1 VISION=1`. DFlash2 is a one-stream mode: a resident request
reserves k+1 recurrent-state slots (~0.88 GiB) before it holds a token of context, so
`MAX_SEQS` is an admission limit and decode halves at two concurrent streams. The 256k tier
pins `MAX_SEQS=1` (launcher default is 2): with two resident streams deep on the 1.04x pool,
KVarN's decode path OOM-killed the engine mid-generation — a 174k-token continuation at 91%
KV usage died allocating a 2 MiB dequant tile with 1 MiB free (2026-09-17). With the pin, a
second request queues; probe-verified: pool resolves identically at 272,781 tokens, `CG`
shrinks 16 → 8, scheduler never shows `Running: 2`. `macros.ctx`
is not cosmetic — `modules/home/programs/terminal/pi/lib.nix` publishes it as pi's
`contextWindow`, so it must equal the launcher's `MAX_LEN` for the profile.

The uncensored twins point at an abliterated body —
`MODEL=/app/models/Qwen3.8-27B-Uncensored-W4A16-AutoRound` (leminkozey, syv-ai issue #45),
already AutoRound W4A16 plus this repo's own head requant, so no prepare steps and every
tier's pinned pool stays valid. `MODEL=` is required because the launcher prefers the base
model's `-fast` dir when `MODEL` is unset, which would silently serve the base checkpoint;
the DFlash2 drafter is a separate dir shared with the base profiles. Abliteration quality is
unmeasured on this stack (issue #45 reports ~100 tok/s warm, a 45k needle retrieved,
coherent output, no refusals). The author skipped `quant_mtp.py`/`build_draft_vocab.py`, so
`SPEC=mtp` on this checkpoint is slower (int8 lm_head path) — the profiles use `SPEC=dflash2`
regardless, as the base ones do.

The uncensored dir is the *base* variant, not the base profiles' `-fast` one: model loading
reads **15.62 GiB against 15.02 GiB**, the delta being the int8 lm_head that `-fast` ships as
int4-GPTQ. The KV pool resolves identically (272,781 tokens at 256k) because it is pinned, so
that 0.6 GiB comes out of the transient margin — `qwen3.8-27b-uncensored-vllm-256k-cuda0` is
the profile that runs closest to the VRAM floor. One engine death was seen on its first boot
(HTTP 500 four seconds into a 200k request, container gone) and did not reproduce on two
fresh boots of the same marker-then-200k sequence, so it is read as the 0.28.0 silent-death /
stall class tracked upstream in syv-ai issues #107 and #94 rather than as a profile defect.

### Constraints

- **`useModelName = "qwen3.8-27b"`.** The launcher hardcodes `--served-model-name`, so
  llama-swap rewrites the request body instead of the server being told the alias.
- **`PREPARE=0`.** The image's entrypoint otherwise downloads and requantizes 19.5 GiB
  inside a model swap. `VERIFY` stays on: it fails in seconds on a missing or unpatched
  model directory. Run `setup-qwen38-vllm.sh` before the first switch and after any bump that
  touches the image's `prepare/`: its state check skips the requisition work, its template steps
  do not.
- **`healthCheckTimeout = 900`** per model, against the global 500. Measured here: 81 s for a
  warm `CTX=fast` re-boot, 188-289 s for every profile's first boot after an image bump — a
  new vLLM version invalidates torch.compile, CUDA graph capture and FlashInfer JIT together —
  and 360 s from a genuinely empty `/mnt/ssd/vLLM/Cache/hyperqwen`.
- **One CDI device, not `CUDA_VISIBLE_DEVICES`.** vLLM reads compute capability through
  NVML, which enumerates in PCI order and ignores `CUDA_VISIBLE_DEVICES`, so `--device=
  nvidia.com/gpu=all -e CUDA_VISIBLE_DEVICES=0` makes it see the 1080 Ti and refuse with
  "quantization method compressed-tensors is not supported for the current GPU".
  `--device=nvidia.com/gpu=0` is the 3090 (PCI order index 0 since the GPU slot swap) and leaves
  NVML and torch agreeing.
- **`VISION=1` costs no VRAM on either tier.** `VISION_OFFLOAD` (on by default) holds the
  tower's 0.858 GiB in pinned host RAM and copies each module to the GPU for its own forward,
  so a `-vl` profile resolves the same pool as its text sibling (136,429 tokens at 128k,
  272,781 at 256k) and an image costs ~333 ms of encode instead of the ~1.1 GiB transient
  margin the captured split-KV verify buffer needs. Measured in one request per tier: the
  int8 tier returned a 33k-depth marker sentence, a 67k-depth needle and an image marker from
  a 100k prompt at a 248 s TTFT (4.4 s on a cached-prefix repeat, byte-identical); the KVarN
  tier returned a 100k-depth needle and an image marker from a 200,369-token prompt at 294 s.
  The cap is one image and 2048 image tokens per prompt.
- **`/mnt/ssd` is exFAT, which has no hardlinks.** `prepare/fetch_fast_variant.py` shares
  the six unchanged shards by `os.link` and dies with `EPERM`, so `setup-qwen38-vllm.sh`
  runs `prepare` twice: once with `FAST_VARIANT=0`, then again after placing those shards
  itself (link where possible, copy otherwise — ~19 GiB of duplication here).
- **The image tag is pinned to a commit** (`sha-<7>`), in `lib/backends.nix` (`hyperQwenImage`) and
  in `setup-qwen38-vllm.sh` (`IMAGE`). Both move together. The model directory only needs
  re-preparing when the bump moves the launcher's `KV_MEM` bytes or touches `prepare/`, which is
  two lines of a `compare/<old>...main` diff: the 453104e → bae2023 bump (vLLM 0.27.1 → 0.28.0)
  changed neither and the prepared artifacts verified clean in the new image. bae2023 → 6a15595
  also left `KV_MEM` and every requant step alone; what moved was `prepare/`, whose two template
  rewrites (tool-call array hardening, effort-vocabulary translation) run unconditionally, so
  that bump cost one `prepare` run over the existing dirs and no re-download. Pass `-e MODEL=`
  for a checkpoint prepared outside the script, or its template is skipped.
- **`draft_sample_method` is not optional on 0.28.** The 0.28 DFlash2 speculator inherits the
  upstream base class, which allocates its draft-logits buffer only when the config asks for it;
  unset, the rejection test loses its denominator and acceptance gets strictly stricter (upstream
  measures 101 against 122 tok/s at k=15). The launcher sets `probabilistic`, and the boot log
  prints `draft_logits=True` when it took effect — check that line after a bump.
- **Streaming is keep-alive-patched.** The launcher's `SSE_KEEP_ALIVE` default of 30 s inserts
  SSE comment lines into a streaming response so a proxy idle timeout cannot cut a long prefill.
  The flag exists only in trees carrying `patches/sse-keep-alive.patch`, which this image does.
- **`CTX=huge` is lossy** (GSM8K 95.2% against 96.5% for bf16). Take it for requests that
  would not otherwise fit, not for speed.
