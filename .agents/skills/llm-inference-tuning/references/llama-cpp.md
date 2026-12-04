# llama.cpp (llama-server)

Reusable tuning principles, checked against b12973 (`59b716523f1ba73be12a9f0f51eb4c072b7fa523`).
Source, GGUF metadata/tensor types,
and loaded-server logs are authoritative for capabilities; confirm flags with the target's
`llama-server --help`. Keep measurements, hardware mappings, and model-specific launch
recipes in `modules/nixos/services/llama-swap/AGENTS.md`.

CUDA enumeration need not match `nvidia-smi`/CDI or PCI order. `CUDA_VISIBLE_DEVICES`
uses CUDA's pre-mask indices (or UUIDs), then renumbers visible devices; check
`llama-server --list-devices` under the same environment before setting `-dev`/`-ts`.

## Workflow

1. **Identify the shape** (below). It decides which levers exist at all — a single-GPU run
   has no `-ts` worth tuning and a CPU-offload run has no GPU bandwidth to chase.
2. **Measure the bottleneck** — `scripts/llama-cpp/profile.sh`, then the matching row of
   [Bottleneck guide](#bottleneck-guide). Change only flags that row names.
3. **Size candidates** — `scripts/llama-cpp/fit.sh` sweeps placement without loading
   weights. Estimators run low and cannot fully model MTP's extra context, buffers, and
   runtime workspace; confirm on the loaded server with `nvidia-smi`.
4. **Benchmark** — `scripts/bench.sh` (shared with vLLM). Start an isolated server first if
   none is running: `scripts/llama-cpp/serve.sh start --model PATH -- <flags>`. One variable
   at a time, and see [Benchmark comparisons](#benchmark-comparisons) for what makes two runs
   comparable.
5. **Verify** — load the selected settings, keep ≥500 MiB free, and exercise the context
   depth users actually reach. If weight quants changed, validate quality before committing.

## Deployment shapes

Three shapes, each with a different binding constraint. Identify the shape first; it
determines which levers exist.

### A. Weights fit on one GPU

Binding constraint: **VRAM bandwidth** during decode. The GPU streams every active weight
per token.

Levers, in order:

1. `-ngl all -dev CUDA0`. No `-ncmoe`, no `-ts`, no `-sm` — every extra placement flag only
   adds ways to be wrong.
2. Spend leftover VRAM on context, then on a better quant. Quantize KV (`-ctk q8_0 -ctv q8_0`)
   before dropping weight precision; KV quantization costs far less quality per MiB than
   weight quantization.
3. **Sweep speculation.** Bandwidth-bound decode can amortize weight reads across draft
   verification, but acceptance, verification compute, and extra memory decide the result.
   Compare none / MTP / n-gram / combined where supported; see below.
4. `-ub` / `-b` upward for prefill throughput if prompts are long; costs a larger compute
   buffer.
5. `-np N -kvu` for concurrent-request throughput. Raises aggregate tok/s, not single-stream
   latency.

### B. Weights fit across multiple GPUs

Binding constraint: **aggregate VRAM bandwidth plus pipeline serialization**. With `-sm layer`
a token traverses GPU0's layers, then GPU1's; per-token latency is additive across cards.

Levers, in order:

1. `-sm layer` (default) and tune `-ts` to the ratio that keeps both cards inside their VRAM
   budget. `-sm row` splits individual tensors and adds interconnect traffic each layer — try
   it only when one card is severely underused.
2. Size `-ts` by VRAM, then verify with `nvidia-smi`. The estimator's split does not account
   for the compute buffer landing on one card.
3. **Tune the one-GPU baseline first**, including prefill `-b`/`-ub`, workspace, and residency.
   Then compare both placements at the same allocated context and workload. A second card
   can help by freeing prefill workspace or moving CPU experts, not just adding bandwidth;
   a slower card can also add more hop latency than capacity.
4. Watch per-GPU utilization. If both sit low, the CPU or the hops between devices dominate,
   not the GPUs.
5. In b12973, `-mg` selects the model GPU with `-sm none`; the CLI's row-mode KV wording
   is stale relative to device-selection code. Verify runtime behavior instead of treating
   it as an independent KV-placement flag. Layer ownership places KV/state, whereas `-ot`
   overrides stored weights; moving attention weights alone does not move their KV.

### C. GPUs plus CPU offload (MoE)

Binding constraint: **CPU compute/RAM bandwidth when experts actually execute on CPU**.
Host-resident weights do not by themselves prove CPU execution: operation offload and the
GPU expert cache can change the execution path. Measure prefill and decode separately.

Levers, in order:

1. Compare mmap with `-lm none` when host weights matter. mmap uses the OS page cache;
   resident pages are RAM reads, not per-token SSD streaming. Faults, RAM pressure, NUMA,
   and backend buffer/repacking choices can change performance. `-lm none` is not always faster;
   use I/O wait/page faults and loaded residency to diagnose. `--mlock` requires enough RAM.
2. Use `-ot` for gather-indexed tables that can live in RAM (Engram/PLE-like embeddings).
   Sparse row reads can save VRAM cheaply, but CPU gathers/transfers still cost time.
   Overrides are **first match wins**: place specific `-ot 'REGEX=BUFFER'` rules before
   overlapping broad rules or `-ncmoe N`, which appends expert overrides.
3. `-ncmoe N` to trade layers for VRAM. Sweep with `fit.sh`, then confirm against `nvidia-smi`.
4. **Choose the quant by measured CPU decode cost and actual tensor types**, not filename.
   IQ versus K-quant tradeoffs depend on ISA, kernels, repacking, and bytes moved.
5. KV quantization (`-ctk q8_0 -ctv q8_0`) buys VRAM that converts directly into GPU-resident
   layers.
6. Start threads at physical cores; measure SMT rather than assuming it helps.
7. `--moe-cache-mib N` caches host experts on GPU (default disabled);
   `--moe-cache-cpu-share F` controls the CPU-computed share of misses once full.
   In b12973, cache lookup bypasses microbatches **over 32 tokens**, and can also bypass
   when selected experts cannot fit. Thus decode-cache gains need not improve prefill;
   bypass uses the normal host-expert graph, whose execution also depends on op offload.
8. **Speculation is build- and head-dependent.** Verification touches the union of experts
   across the draft and may amplify CPU work. Sweep draft length and placement, budget the
   extra context/workspace, and rank the full cold-prefix workload, not decode tok/s alone.

## Bottleneck guide

Measure decode throughput with `scripts/llama-cpp/profile.sh`, then follow the row matching
the observed saturation:

| Observation                                      | Bottleneck                        | Useful flags                                 |
| ------------------------------------------------ | --------------------------------- | -------------------------------------------- |
| GPU utilization above 80%                        | GPU compute                       | Smaller weight quant, `-fa`, batch size      |
| GPU low, CPU busy, RAM traffic below its ceiling | CPU compute                       | Cheaper CPU-resident quant, fewer CPU layers |
| GPU low, CPU busy, RAM traffic near its ceiling  | RAM bandwidth                     | Smaller quant, fewer CPU layers              |
| I/O wait / major faults with host weights         | Paging or storage pressure        | Check RAM residency; compare `-lm none`, `--mlock` |
| Multiple GPUs underused                          | Device hops or synchronization    | Fewer devices, different `-ts`, `-sm layer`  |
| No resource saturated                            | Batch or synchronization overhead | Larger batch, fewer device boundaries        |

For CPU-resident weights, estimate memory traffic as:

```
bytes/token ~= active_params * (cpu_layers / total_layers) * bytes_per_weight
achieved     = bytes/token * decode_tok_s
```

Compare `achieved` with measured RAM bandwidth. Near the ceiling means bandwidth-bound; well
below it with busy CPU cores means compute-bound.

### Benchmark comparisons

Default gates: **Q4-class or better**, **cold prefill ≥500 tok/s at 8K+ prompt depth**, and
**decode ≥20 tok/s**. Start with 2K/8K screening prefixes, then compare at 32K/64K; full-depth
validation belongs to finalists. Preserve the target allocation throughout, but project only
the actual requested workload for the **600-second per-request wall-time guard**. A hypothetical
full-allocation fill does not veto a smaller request. Stop and consult before an over-budget
request or after a timeout/failed gate; a fast small probe is not proof of full-depth speed.

Rank feasible **cold-prefix only** workloads, lower is better:
`score = prefill_seconds + 2 * generation_seconds`, at fixed measured input/output counts.
Report both timings and the score; decode tok/s alone is not the objective.

The shared `scripts/bench.sh` requires `--context N` and caller-verified `--quant-class Q4`
(or better). `--backend llama-cpp|vllm` selects metadata/tokenization, `--depth N` targets
total rendered chat tokens, `--tokens N` defaults to 384, `--repeat N` defaults to 1, and
`--generation-weight W` defaults to 2. It automatically screens 2K/8K prefixes first;
JSONL labels those separately without ranking scores. `--min-prefill-tps 500` applies once
`--prefill-sample-tokens 8000` is reached; smaller workloads remain diagnostics, not rankings.
`--min-generation-tps 20` and `--budget-seconds 600` set the decode floor and actual-request
timeout. Exit 2 requires user consultation, not an automatic larger timeout.

- Every repeat is cold with respect to prefix/KV reuse, even after kernel warmup; cold prefix
  does not mean dropping OS weight pages. Abort on cached-prefix reuse, insufficient output,
  or errors rather than ranking an easier request.
- Keep **allocated server context fixed**, including when testing 64K content depth within
  a larger allocation. Depth is occupied prompt content, not a reason to shrink `-c`.
- Size deep prompts with the backend tokenization endpoint, not character heuristics;
  final response usage is authoritative. Allow chat-template/special-token and output space.
- Use identical real mixed prose/code prompts, output counts, sampling, and harness across
  candidates. Repetitive synthetic/copy prompts can strongly bias n-gram acceptance.
- Change one variable per sweep; compare server with server, not `llama-bench` results.
- Keep ≥500 MiB VRAM free per used GPU after loading and check representative deep requests
  for workspace peaks. Estimator fit is not runtime proof.
- For vLLM comparisons, TTFT and subsequent-token timings are latency proxies (including
  scheduling/transport), not llama.cpp's direct prompt/decode evaluation timings; label them.

## Knobs

### Placement

| Flag                           | Effect                                 | When to turn it                                                                        |
| ------------------------------ | -------------------------------------- | -------------------------------------------------------------------------------------- |
| `-ngl all`                     | Offload every layer                    | Default for any GPU deployment                                                         |
| `-dev CUDA0,CUDA1`             | Restrict/order devices                 | Pin a model to specific cards                                                          |
| `CUDA_VISIBLE_DEVICES=1` (env) | Mask devices before the process starts | Service configs pinning a card; the visible card becomes `CUDA0`, so pass `-dev CUDA0` |
| `-sm layer\|row\|none`         | Multi-GPU split strategy               | `layer` default; `row` only to rescue a badly underused card                           |
| `-ts A,B`                      | Split ratio across devices             | Tune so both cards land inside VRAM                                                    |
| `-mg N`                        | Model GPU with `none`                  | Other modes: verify implementation; not an independent KV-device flag                 |
| `-ncmoe N`                     | MoE experts of first N layers to CPU   | The primary VRAM/speed dial for MoE offload                                            |
| `-ot REGEX=CPU`                | Per-tensor placement                   | Pin gather-indexed or oversized tensors to RAM                                         |
| `-fit on/off`, `-fitp on`      | Auto-fit placement / print estimate    | Keep `off` for reproducibility; `-fitp on` to size without loading                     |

### Memory

| Flag                                       | Effect                                | When to turn it                                                                                 |
| ------------------------------------------ | ------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `-lm none`                                 | Non-mmap weight loading                | Compare host-buffer behavior/residency; not universally faster                                  |
| `--mlock`                                  | Lock model pages in RAM                | Prevent eviction when RAM and lock limits permit; not a remedy for insufficient RAM              |
| `-c N`                                     | Context length                        | Costs KV; every MiB competes with weights                                                       |
| `-ctk`, `-ctv`                             | KV cache dtype                        | `q8_0` is the usual free win; verify per architecture                                           |
| `-kvu`                                     | Unified KV across slots               | With `-np N`, avoids per-slot reservation                                                       |
| `-np N`                                    | Parallel slots                        | Throughput for concurrent clients                                                               |
| `-nkvo`                                    | Keep KV off GPU                       | Last resort to fit context                                                                      |
| `--mmproj PATH`                            | Load a vision projector               | Adds image input                                                                                |
| `--mmproj-device none`                     | Keep projector on CPU                  | Saves projector VRAM; measure image-processing latency                                           |
| `--image-min-tokens`, `--image-max-tokens` | Per-image token budget                | 1024 is upstream's floor for Qwen-VL; image tokens consume context                              |

### Compute

| Flag                                             | Effect                                  | When to turn it                                         |
| ------------------------------------------------ | --------------------------------------- | ------------------------------------------------------- |
| `-fa on/off/auto`                                | Flash attention                         | Usually on; verify on pre-Volta and new architectures   |
| `-t N`, `-tb N`                                  | Decode / batch threads                  | Physical cores; SMT rarely helps decode                 |
| `-b`, `-ub`                                      | Logical / physical batch                | Raise for prefill throughput at the cost of buffer size |
| `--poll`, `--cpu-mask`, `--cpu-strict`, `--prio` | Thread scheduling                       | Only after confirming a scheduling problem              |
| `--no-op-offload`                                | Stop shipping CPU-tensor matmuls to GPU | When PCIe transfer costs more than local compute        |

### Speculative decoding

These are three different mechanisms:

- **MTP** uses trained next-token prediction head(s) and a draft context; requires compatible
  architecture, GGUF tensors, and backend support. A model name alone is not evidence.
- **Speculative n-gram** proposes continuations from token-history matches, without a trained
  draft model. The target verifies proposals; benefit depends on repetition and acceptance.
- **Engram/PLE** denotes architectural lookup/hash embeddings inside the target forward pass
  (b12973's `src/models/qwen4exp.cpp` implements PLE n-gram hash embeddings). These are
  model weights/features, not speculative token proposals; enabling `ngram-*` does not enable PLE.

| Flag | Effect |
| ---- | ------ |
| `--spec-type none` | Baseline without speculation |
| `--spec-type draft-mtp` | Compatible MTP head/context |
| `--spec-type ngram-simple` | History-match drafter; other variants have different controls |
| `--spec-type draft-mtp,ngram-simple` | Enable both, with fixed implementation priority below |
| `--spec-draft-n-max N`, `--spec-draft-n-min N` | Draft-model length controls |
| `--spec-draft-n-ubatch N` | Independent draft physical batch limit; reduce draft workspace while retaining a larger target `-ub` |
| `--spec-ngram-simple-size-m N` | Simple n-gram draft length |
| `--spec-ngram-simple-size-n N`, `--spec-ngram-simple-min-hits N` | Simple lookup length/confidence gate |
| `--spec-ngram-mod-n-min N`, `--spec-ngram-mod-n-max N`, `--spec-ngram-mod-n-match N` | `ngram-mod` controls; not the `size-m` syntax |
| `-md PATH`, `-ngld N` | External draft model / GPU layers when required |

b12973 accepts a **comma-separated list** in `--spec-type`; command-line list order does
not set priority. `common/speculative.cpp::common_speculative_init` orders enabled n-grams
first (simple → map-k → map-k4v → mod → cache), then draft-model implementations including
MTP (only if its draft context exists). `common_speculative_draft` tries implementations in
that order per sequence: the first **nonempty proposal** wins; an empty proposal falls
through. Rejection during target verification does not retry MTP for that same proposal.
This is fallback selection, not concatenated drafts or two simultaneous speedups. Both
implementations still have state/process overhead.

Sweep none / MTP / a suitable n-gram / combined where supported, using the same workload.
Tune each drafter's own launch length flags and verify effective lengths/acceptance in logs.
When increasing target `-ub`, cap `--spec-draft-n-ubatch` separately if the draft context's
prefill buffers no longer fit; it otherwise inherits the target microbatch size.
In b12973, request-level speculative parameter registration is disabled (`#if 0` in
`tools/server/server-schema.cpp`); do not rely on `speculative.n_max` to tune either drafter.
The shared draft loop can still truncate to available context/output space. The parser
(`common/arg.cpp`), type conversion
(`common_speculative_types_from_names`), initialization, and draft loop are the source
basis for combined-mode syntax and semantics; recheck them after upgrades.

### Quant selection

Treat quant format as a performance knob wherever weights live on the CPU.

| Family                           | GPU decode | CPU decode                                | Use                                                                                |
| -------------------------------- | ---------- | ----------------------------------------- | ---------------------------------------------------------------------------------- |
| IQ (`IQ4_XS`, `IQ4_NL`, `IQ2_*`) | fine       | higher decode cost per byte than k-quants | Best quality per byte; useful when the smaller file moves more layers onto the GPU |
| K (`Q4_K`, `Q5_K`, `Q6_K`)       | fine       | cheap                                     | Default whenever layers land on CPU                                                |
| Legacy (`Q4_0`, `Q8_0`)          | fine       | cheapest, repack-friendly                 | Maximum CPU throughput; lower quality per byte                                     |

Bigger files are acceptable, and often faster, when bandwidth is spare and CPU cycles are not
— but the crossover depends on the build's ISA, and the family in a filename is not the family
in the tensors. Dump the GGUF tensor types (`scripts/llama-cpp/gguf-types.py`) before trusting
either.

### Context as a lever

Under MoE offload, KV, workspace, expert cache, and resident layers compete for VRAM.
Choose the deployed allocation for real context needs rather than the model maximum.
Treat changing that allocation as a separate capacity decision: performance sweeps hold it
fixed while varying measured content depth. Record capacity/placement measurements and
chosen model-specific flags in the module `AGENTS.md`, not here.
