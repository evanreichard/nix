---
name: llm-inference-tuning
description: "Measure and tune local llama.cpp or vLLM inference: GPU/CPU placement, expert caching, KV/context, quantization and speculative decoding, with cold-prefix latency comparisons."
---

# LLM Inference Tuning

Choose the workload and objective before tuning. Measure the bottleneck, change one variable,
and compare complete candidate configurations—not an untuned single-GPU baseline against a
separately tuned dual-GPU profile.

## Target Host

Run inference on `10.0.20.100` (`lin-va-desktop`) over `ssh -o BatchMode=yes`; scripts take
`--host`. One process owns each GPU, and idle llama-swap retains its last model. Check
`nvidia-smi` before launching a probe; stop only the isolated probe afterward.

- nvidia-smi/CDI: GPU 0 = GTX 1080 Ti, GPU 1 = RTX 3090. llama.cpp CUDA order is reversed:
  `CUDA0` = 3090, `CUDA1` = 1080 Ti. Verify with `llama-server --list-devices`.
  `CUDA_VISIBLE_DEVICES` uses CUDA enumeration, not necessarily PCI/nvidia-smi order.
- Root actions need the user: rebuilds, stopping llama-swap, and reading rendered secrets.
- ASUS ROG STRIX B450-F GAMING: the upper two full-length slots run PCIe 3.0 ×8/×4 with both GPUs installed,
  not ×8/×8. Root-port caps measured 2026-12-04: RTX 3090 on ×4, GTX 1080 Ti on ×8. Swapping slots can
  prioritize the 3090; a riser changes placement, not lane count. Idle link-generation readings downclock.
- GGUFs: `/mnt/ssd/Models/`. vLLM checkpoints: `/mnt/ssd/vLLM/Models/`.
- Definitions: `modules/nixos/services/llama-swap/models/`. Read that module's `AGENTS.md`
  before changing profiles; it owns measured model geometry and deployment constraints.

## Comparison Contract

1. Require **Q4-class weights or better**, verified from the actual GGUF/checkpoint recipe.
   IQ4 and dynamic Q4 count as Q4-class, not a promise that every tensor is ≥4 bits. Fix
   quant, allocated context, actual input/output tokens, sampling/thinking mode,
   concurrency, and workload text. A 64K probe may screen a 512K allocation; it does not
   validate full-depth speed or quality. Use representative files for performance claims;
   repeated synthetic text can overstate speculative ngram gains.
2. Screen at **2K → 8K → comparison depth** (usually 32K/64K), keeping the intended context
   allocation fixed. Expand promising candidates rather than filling every candidate to
   maximum context. The helper automatically screens prefixes of the chosen workload.
3. Feasibility gates are **≥500 cold-prefill tok/s**, checked at **8K+ prompt depth**, and
   **≥20 generation tok/s**. A 2K screen diagnoses gross issues; it does not reject a near-floor
   prefill result. Tiny probes have no ranking score. Small-depth success does not prove
   full-depth speed or quality.
   Before expanding, project the **next actual request in the ladder**, not the whole
   allocation or a distant final stage. A cheap 8K screen can still refine a pessimistic
   2K estimate. Consult if the next request projects beyond **600 seconds wall time**, a measured gate fails,
   or the hard timeout fires. Full-context projections remain informational: a 512K allocation
   alone is not a request to fill 512K. Linear projections are estimates, not proof.
   Ask whether to try a specific alternative, relax a constraint, reduce context, or stop;
   no automatic long retry.
   On timeout, verify cancellation and stop the isolated probe if it remains active;
   disconnecting the client alone does not prove the GPU request ended.
4. Score feasible **cold prefixes only**: `prefill_seconds + 2 * generation_seconds`, lower wins.
   Keep raw timings/rates. `--generation-weight` changes the explicit objective, not units.
   Cold means no reused prompt KV; model loading and OS page-cache flushing are excluded.
5. Use one identical, unrelated tiny warmup per fresh candidate server. Keep expert-cache
   and host-page-cache history consistent. Default to one measured request; any repeats
   also process the whole prefix. Cached-prefix results are outside this ranking.
6. Generate at least 384 tokens. A short/EOS-truncated response, API failure, missing timing,
   cache hit, changed tokenizer count, or mismatched context gets no score.
7. Tune both arms for the same score before attributing improvement to hardware. Sweep
   prefill batch/workspace and expert residency alongside decode optimizations. MTP can
   cost prefill time and VRAM even when it speeds generation.
8. Test supported speculation modes independently: none, MTP, speculative ngram, and a
   combined MTP/ngram mode. Confirm selection/fallback semantics and flags in the pinned
   runtime; combining modes is not automatically additive. Engram/PLE is a model lookup
   table, not speculative ngram decoding.
9. Confirm loaded VRAM, including compute workspace, with `nvidia-smi`; keep at least 500 MiB
   free per GPU. Fit estimates are screening tools and may omit draft-context costs.
   Exercise the finalist at intended depth before declaring capacity validated.

## Tools

Run from the repository root; relative paths below are under this skill directory.

- `scripts/bench.sh`: cold-prefix benchmark. Requires `--context N` and a caller-verified
  `--quant-class` (Q4 or better); this declaration does not inspect the weights. Defaults to a roughly
  64K-token `deep` prompt, 384 output tokens, one run and generation weight 2. It tokenizes
  the rendered chat before inference and verifies final usage. `--prompt-file PATH` uses
  a local UTF-8 workload unchanged instead; its measured size replaces `--depth`.
- Defaults: `--min-prefill-tps 500`, `--prefill-sample-tokens 8000`,
  `--min-generation-tps 20`, `--budget-seconds 600`. The budget covers one actual request's
  prefill **and** generation; it is independent of the weighted score. Exit **2** means
  consult the user. Screening/undersized/failed-gate records have diagnostics but no ranking
  score. Change limits only with approval; full-depth finalists require consultation before
  any projected over-budget request.
- `--backend llama-cpp` requires a fresh standalone single-slot server. It verifies actual
  allocation via the loaded `/models/sse` event plus usable slot capacity from `/props`,
  uses exact backend timings, and disables prompt caching per request. Slot capacity alone
  is not allocation proof. `--backend vllm` uses unique cache salts and requires cached-token
  usage details plus per-request metrics. Its TTFT/throughput score is explicitly an
  **estimate**, not exact prefill timing; compare like measurement bases.
- JSONL results go to stdout; raw requests, responses, server metadata and results go to a
  unique `_scratch/inference-bench/` directory (`--output-dir` overrides it). Each workload
  is scored separately. Retain the server launch command beside the artifacts.
- Python 3 standard library runs locally; the shell entrypoint uses `nix run nixpkgs#python3`
  when needed. Remote hosts need SSH access and curl, not Python.
- `scripts/llama-cpp/serve.sh`, `fit.sh`, `profile.sh`: isolated server lifecycle, placement
  estimates, and resource diagnosis. `fit.sh` needs explicit per-device VRAM budgets.

```bash
bash .agents/skills/llm-inference-tuning/scripts/bench.sh \
  --host 10.0.20.100 --quant-class Q4 --context 524288 --depth 64000 --tokens 384 \
  --extra-json '{"reasoning_effort":"off"}' --label candidate
```

Choose thinking controls from the model's verified metadata; the example is for a backend
accepting request-level `reasoning_effort`. Model quality and tool/image correctness need
separate checks; throughput and a synthetic needle do not establish them.

## References

| Doc | Contents |
| --- | --- |
| `references/llama-cpp.md` | Placement shapes, expert cache, KV/workspace, speculative decoding and diagnosis |
| `references/vllm.md` | Generic vLLM levers, resolved geometry, metrics and diagnosis |
| `references/hyperqwen.md` | This repo's container launcher, profile validation and image-bump procedure |

A performance claim carries its hardware, runtime, workload, context allocation/depth and
measurement. Keep model-specific measured constants in the module `AGENTS.md`, reusable
workflow here, and untested hypotheses in the conversation.
