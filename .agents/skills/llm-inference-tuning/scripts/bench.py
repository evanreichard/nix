#!/usr/bin/env python3
"""Cold-prefix inference measurements; backend timings are retained, never inferred from wall time."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import shlex
import subprocess
import sys
import time
import uuid

# Backends that speak llama.cpp's server protocol: exact `timings`, a `cache_prompt` switch, and
# `/apply-template` + `/tokenize` for token counting. NInfer serves all three, but has no
# llama.cpp-router `/models/sse` allocation event, so only its capacity fact comes from `/props`.
LLAMA_CPP_API_BACKENDS = ("llama-cpp", "ninfer")


class BenchmarkError(Exception):
    pass


class ConsultRequired(BenchmarkError):
    pass


class Endpoint:
    def __init__(self, host, port, timeout):
        self.host, self.port, self.timeout = host, port, timeout

    def request(self, path, body=None):
        url = f"http://127.0.0.1:{self.port}{path}"
        data = json.dumps(body).encode() if body is not None else None
        command = ["curl", "--silent", "--show-error", "--fail-with-body",
                   "--max-time", str(self.timeout)]
        if data is not None:
            command += ["-H", "Content-Type: application/json", "--data-binary", "@-"]
        command.append(url)
        if self.host:
            command = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "--",
                       self.host, shlex.join(command)]
        try:
            result = subprocess.run(command, input=data, capture_output=True,
                                    timeout=self.timeout, check=True)
            result = json.loads(result.stdout)
        except subprocess.TimeoutExpired as error:
            raise ConsultRequired(f"{path}: request exceeded {self.timeout:g}s; consult user before retrying") from error
        except subprocess.CalledProcessError as error:
            message = (error.stderr + error.stdout).decode(errors="replace")
            if error.returncode == 28:
                raise ConsultRequired(f"{path}: request timed out; consult user before retrying: {message}") from error
            raise BenchmarkError(f"{path}: {message}") from error
        except (OSError, ValueError) as error:
            raise BenchmarkError(f"{path}: {error}") from error
        if not isinstance(result, dict) or result.get("error"):
            raise BenchmarkError(f"{path}: invalid/error response: {result}")
        return result


def loaded_context(endpoint):
    # Runtime Allocation - /props reports capped slot capacity, not the target context's allocation.
    command = (f"curl --silent --show-error --no-buffer --max-time 2 "
               f"http://127.0.0.1:{endpoint.port}/models/sse | head -c 65537")
    if endpoint.host:
        argv = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", "--", endpoint.host, command]
    else:
        argv = ["bash", "-c", command]
    try:
        result = subprocess.run(argv, capture_output=True, timeout=min(endpoint.timeout, 10))
    except (OSError, subprocess.SubprocessError) as error:
        raise BenchmarkError(f"Cannot verify context from loaded SSE event: {error}") from error
    if len(result.stdout) > 65536:
        raise BenchmarkError("Loaded SSE event exceeds 64 KiB; allocation unverifiable")
    for frame in result.stdout.decode().split("\n\n"):
        data = "\n".join(line[6:] for line in frame.splitlines() if line.startswith("data: "))
        if not data:
            continue
        try:
            event = json.loads(data)
        except ValueError:
            continue
        detail = event.get("data") or {}
        if event.get("event") == "status_change" and detail.get("status") == "loaded":
            return event, number((detail.get("memory") or {}).get("n_ctx"), "loaded target context", 1)
    raise BenchmarkError("No standalone loaded SSE event with memory.n_ctx; allocation unverifiable")


def number(value, name, minimum=0):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value) or value < minimum:
        raise BenchmarkError(f"Missing or invalid {name}: {value!r}")
    return value


def measure(response, backend, expected_prompt, output_tokens, weight):
    usage = response.get("usage") or {}
    prompt = number(usage.get("prompt_tokens"), "usage.prompt_tokens", 1)
    output = number(usage.get("completion_tokens"), "usage.completion_tokens", 1)
    if prompt != expected_prompt:
        raise BenchmarkError(f"Prompt token count changed: tokenizer={expected_prompt}, usage={prompt}")
    if output != output_tokens:
        raise BenchmarkError(f"Incomplete output: requested {output_tokens}, received {output}; not scored")
    timings = response.get("timings") or {}
    details = usage.get("prompt_tokens_details") or {}
    cached = details.get("cached_tokens", timings.get("cache_n"))
    if number(cached, "cached prompt tokens") != 0:
        raise BenchmarkError(f"Cold-prefix run reused {cached} tokens; not scored")
    if backend in LLAMA_CPP_API_BACKENDS:
        if number(timings.get("prompt_n"), "timings.prompt_n", 1) != prompt:
            raise BenchmarkError("Not all prompt tokens were freshly processed; not scored")
        if number(timings.get("predicted_n"), "timings.predicted_n", 1) != output:
            raise BenchmarkError("Generation timing token count differs from usage; not scored")
        prefill = number(timings.get("prompt_ms"), "timings.prompt_ms", 0.001) / 1000
        generation = number(timings.get("predicted_ms"), "timings.predicted_ms", 0.001) / 1000
        basis = "backend prompt_ms/predicted_ms"
    else:
        metrics = response.get("metrics", {})
        prefill = number(metrics.get("time_to_first_token_ms"), "metrics.time_to_first_token_ms", 0.001) / 1000
        generation = output / number(metrics.get("tokens_per_second"), "metrics.tokens_per_second", 0.001)
        basis = "estimate: TTFT (includes first token/queue) and reported generation throughput"
    return {
        "prompt_tokens": prompt, "output_tokens": output, "cached_tokens": cached,
        "prefill_seconds": prefill, "generation_seconds": generation,
        "prefill_tokens_per_second": prompt / prefill,
        "generation_tokens_per_second": output / generation,
        "generation_weight": weight, "score_seconds": prefill + weight * generation,
        "timing_basis": basis,
    }


PROTECTED = {"model", "messages", "prompt", "stream", "cache_prompt", "cache_salt",
             "max_tokens", "max_completion_tokens", "n_predict", "min_tokens", "ignore_eos", "n"}


def payload(args, content, tokens):
    body = {"model": args.model, "messages": [{"role": "user", "content": content}],
            "max_tokens": tokens, "temperature": 0, "top_p": 0.95, "top_k": 20, "min_p": 0.0,
            "stream": False, "ignore_eos": True, **args.extra_json}
    if args.backend in LLAMA_CPP_API_BACKENDS:
        body["cache_prompt"] = False
    else:
        body.update(cache_salt=uuid.uuid4().hex, min_tokens=tokens)
    return body


def token_count(endpoint, args, content):
    body = payload(args, content, args.tokens)
    if args.backend in LLAMA_CPP_API_BACKENDS:
        rendered = endpoint.request("/apply-template", body)
        result = endpoint.request("/tokenize", {"content": rendered["prompt"], "add_special": True})
    else:
        result = endpoint.request("/tokenize", {
            "model": args.model, "messages": body["messages"], "add_generation_prompt": True,
            "chat_template_kwargs": body.get("chat_template_kwargs", {}),
        })
    if isinstance(result.get("tokens"), list):
        return number(len(result["tokens"]), "tokenizer count", 1)
    return number(result.get("count"), "tokenizer count", 1)


def archive(lines):
    topics = [
        "WAL records reach stable storage before dirty data pages; recovery replays durable commits.",
        "A checkpoint records recovery progress, while older journal segments remain until safe to recycle.",
        "A checksum detects torn pages; recovery must distinguish committed changes from unfinished work.",
        "An index range scan visits ordered leaves and checks visibility against the transaction snapshot.",
        "A replica acknowledges only after its configured durability boundary has been reached.",
    ]
    records = [f"Record {i:06d}, transaction {(i * 7919) % 1000003}: {topics[i % len(topics)]}\n"
               for i in range(lines)]
    records.insert(lines // 3, "Audit reference: TOPAZ-HERON-7391.\n")
    return "".join(records) + (
        "\nReport the audit reference, then write a detailed technical explanation of database recovery, "
        "checkpoints, durability, and their failure modes. Write at least 1000 words.")


def prompt_for(endpoint, args, case):
    if args.prompt_file:
        content = args.prompt_file.read_text()
    elif case == "short":
        content = "Write at least 1000 words explaining B-trees, range scans, and disk I/O. Be technical."
    elif case == "copy":
        content = "\n".join(f"func item{i}() int {{ return {i}; }}" for i in range(80))
        content += "\nReproduce all functions verbatim, changing item to entry. Output only code."
    else:
        target = args.depth if case == "deep" else min(args.depth, 10000)
        lines = max(1, target // 30)
        for _ in range(8):
            content = archive(lines)
            count = token_count(endpoint, args, content)
            if abs(count - target) <= max(32, target * 0.005) and count + args.tokens <= args.context:
                return content, count
            revised = max(1, round(lines * target / count))
            if revised == lines:
                revised = lines - 1
            if revised < 1:
                break
            lines = revised
        raise BenchmarkError(f"Could not size {case} to target {target} tokens; last count={count}")
    return content, token_count(endpoint, args, content)


def screens(endpoint, args, content, count):
    for target in (2048, 8192):
        if target >= count:
            continue
        length = max(1, round(len(content) * target / count))
        for _ in range(8):
            prefix = content[:length]
            actual = token_count(endpoint, args, prefix)
            if abs(actual - target) <= max(32, target * 0.005):
                yield prefix, actual
                break
            length = max(1, round(length * target / actual))
        else:
            raise BenchmarkError(f"Could not size {target}-token screening prefix")


def projected_seconds(measurement, target_tokens):
    return (measurement["prefill_seconds"] * target_tokens / measurement["prompt_tokens"]
            + measurement["generation_seconds"])


def verify_context(endpoint, args):
    if args.backend in LLAMA_CPP_API_BACKENDS:
        metadata = endpoint.request("/props")
        if number(metadata.get("total_slots"), "server slot count", 1) != 1:
            raise BenchmarkError("Benchmark requires a standalone, single-slot server")
        capacity = number(metadata.get("default_generation_settings", {}).get("n_ctx"), "slot capacity", 1)
        if capacity != args.context:
            raise BenchmarkError(f"Slot capacity {capacity} differs from intended context {args.context}")
        if args.backend == "llama-cpp":
            event, actual = loaded_context(endpoint)
            metadata["allocation_evidence"] = event
        else:
            # NInfer reports the allocation as the slot capacity it will serve; it publishes no
            # router load event to cross-check against.
            metadata["allocation_evidence"] = {"default_generation_settings": metadata["default_generation_settings"]}
            actual = capacity
    else:
        metadata = endpoint.request("/v1/models")
        model = next((item for item in metadata.get("data", []) if item.get("id") == args.model), {})
        actual = model.get("max_model_len")
    if number(actual, "server context", 1) != args.context:
        raise BenchmarkError(f"Server context {actual} differs from requested allocation {args.context}")
    return metadata


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", choices=["llama-cpp", "ninfer", "vllm"], default="llama-cpp")
    parser.add_argument("--host", default=os.environ.get("INFER_HOST", ""), help="SSH host; requests run against its loopback endpoint")
    parser.add_argument("--port", type=int, default=int(os.environ.get("INFER_PORT", "8082")))
    parser.add_argument("--model", default="bench")
    parser.add_argument("--context", type=int, required=True, help="Expected server context allocation, not prompt depth")
    parser.add_argument("--quant-class", required=True, choices=["Q4", "Q5", "Q6", "Q7", "Q8", "F16", "BF16", "F32"],
                        help="Caller-verified weight class; IQ4/dynamic Q4/W4A16 belong to Q4")
    parser.add_argument("--depth", type=int, default=64000, help="Target total chat prompt tokens for deep case (within 0.5%% or 32 tokens)")
    parser.add_argument("--tokens", type=int, default=384)
    parser.add_argument("--repeat", type=int, default=1, help="Each repetition must process a fresh prefix")
    parser.add_argument("--cases", default="deep", help="Comma-separated short,copy,prefill,deep; scored separately")
    parser.add_argument("--prompt-file", type=Path, help="Local UTF-8 workload instead of generated deep prompt")
    parser.add_argument("--generation-weight", type=float, default=2)
    parser.add_argument("--extra-json", default="{}", help="Model-specific thinking controls or sampling settings")
    parser.add_argument("--label", default="probe")
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--min-prefill-tps", type=float, default=500, help="Minimum measured cold-prefill rate at sufficient sample depth")
    parser.add_argument("--prefill-sample-tokens", type=int, default=8000, help="Minimum prompt size for the prefill gate and ranking")
    parser.add_argument("--min-generation-tps", type=float, default=20, help="Minimum measured decode rate; small-depth success does not prove full-depth speed")
    parser.add_argument("--budget-seconds", type=float, default=600, help="Whole-request wall-time ceiling; consult before a projected over-budget request")
    parser.add_argument("--timeout", type=float, help="Optional shorter transport timeout")
    args = parser.parse_args(argv)
    if args.context <= args.tokens or args.depth < 1 or args.tokens < 384 or args.repeat < 1:
        parser.error("context must exceed output tokens; depth/repeat positive; tokens at least 384")
    for name in ("min_prefill_tps", "min_generation_tps", "budget_seconds"):
        if not math.isfinite(getattr(args, name)) or getattr(args, name) <= 0:
            parser.error(f"{name.replace('_', '-')} must be finite and positive")
    if args.prefill_sample_tokens < 1:
        parser.error("prefill-sample-tokens must be positive")
    if args.timeout is not None and (not math.isfinite(args.timeout) or args.timeout <= 0):
        parser.error("timeout must be finite and positive")
    args.timeout = min(args.timeout or args.budget_seconds, args.budget_seconds)
    if not 1 <= args.port <= 65535 or args.host.startswith("-"):
        parser.error("invalid port or SSH host")
    if not math.isfinite(args.generation_weight) or args.generation_weight < 0:
        parser.error("generation-weight must be finite and nonnegative")
    try:
        args.extra_json = json.loads(args.extra_json)
    except ValueError as error:
        parser.error(f"invalid extra-json: {error}")
    if not isinstance(args.extra_json, dict) or PROTECTED.intersection(args.extra_json):
        parser.error("extra-json must be an object and cannot override workload, cache, or output-length controls")
    args.cases = args.cases.split(",")
    if not args.cases or any(case not in {"short", "copy", "prefill", "deep"} for case in args.cases):
        parser.error("unknown benchmark case")
    if args.prompt_file and args.cases != ["deep"]:
        parser.error("prompt-file is one workload; use the default deep case")
    return args


def main(argv=None):
    args = arguments(argv)
    directory = args.output_dir or Path("_scratch/inference-bench") / f"{time.time_ns()}-{uuid.uuid4().hex[:8]}"
    directory.mkdir(parents=True, exist_ok=False)
    endpoint = Endpoint(args.host, args.port, args.timeout)
    metadata = verify_context(endpoint, args)
    (directory / "server.json").write_text(json.dumps(metadata, indent=2) + "\n")
    # Warm Kernels - The same unrelated tiny request precedes every candidate; no scored prefix is reused.
    endpoint.request("/v1/chat/completions", payload(args, "Say hello.", 32))
    for case in args.cases:
        content, count = prompt_for(endpoint, args, case)
        if count + args.tokens > args.context:
            raise BenchmarkError(f"{count} prompt + {args.tokens} output tokens exceed context {args.context}")
        workloads = [("screen", prefix, size) for prefix, size in screens(endpoint, args, content, count)]
        workloads.append(("measurement", content, count))
        for stage, (phase, text, size) in enumerate(workloads):
            repetitions = args.repeat if phase == "measurement" else 1
            for run in range(1, repetitions + 1):
                body = payload(args, text, args.tokens)
                stem = directory / f"{case}-{phase}-{size}-{run}"
                stem.with_suffix(".request.json").write_text(json.dumps(body, indent=2) + "\n")
                started = time.monotonic()
                try:
                    response = endpoint.request("/v1/chat/completions", body)
                except BenchmarkError as error:
                    stem.with_suffix(".error.json").write_text(json.dumps({
                        "error": str(error), "wall_seconds": time.monotonic() - started,
                        "budget_seconds": args.budget_seconds,
                    }, indent=2) + "\n")
                    raise type(error)(f"{error}. Diagnostics: {directory}") from error
                wall = time.monotonic() - started
                stem.with_suffix(".response.json").write_text(json.dumps(response, indent=2) + "\n")
                result = {"label": args.label, "backend": args.backend, "case": case, "run": run,
                          "phase": phase, "context": args.context, "quant_class": args.quant_class,
                          "prompt_sha256": hashlib.sha256(text.encode()).hexdigest(),
                          "budget_seconds": args.budget_seconds,
                          "min_prefill_tps": args.min_prefill_tps,
                          "prefill_gate_checked": size >= args.prefill_sample_tokens,
                          "min_generation_tps": args.min_generation_tps,
                          "wall_seconds": wall, "artifacts": str(directory),
                          **measure(response, args.backend, size, args.tokens, args.generation_weight)}
                result["projected_target_seconds"] = projected_seconds(result, count)
                result["projected_full_prefill_seconds"] = (
                    result["prefill_seconds"] * (args.context - args.tokens) / size)
                next_size = workloads[stage + 1][2] if phase == "screen" else (size if run < repetitions else None)
                result["projected_next_request_seconds"] = projected_seconds(result, next_size) if next_size else None
                reasons = []
                if result["prefill_gate_checked"] and result["prefill_tokens_per_second"] < args.min_prefill_tps:
                    reasons.append("measured prefill is below the minimum rate")
                if result["generation_tokens_per_second"] < args.min_generation_tps:
                    reasons.append("measured generation is below the minimum rate")
                if next_size and result["projected_next_request_seconds"] > args.budget_seconds:
                    reasons.append("next request projection exceeds the wall-time budget")
                result["status"] = "consult_user" if reasons else "ok"
                if phase == "screen" or reasons or not result["prefill_gate_checked"]:
                    result.pop("score_seconds")
                line = json.dumps(result)
                with (directory / "results.jsonl").open("a") as output:
                    output.write(line + "\n")
                print(line, flush=True)
                if reasons:
                    raise ConsultRequired(
                        "; ".join(reasons) + f". Diagnostics: {directory}. "
                        "Consult user before changing limits or continuing. "
                        "Projections assume linear prefill scaling; actual deep cost can differ.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ConsultRequired as error:
        print(f"consult user: {error}", file=sys.stderr)
        sys.exit(2)
    except (BenchmarkError, OSError, KeyError, TypeError) as error:
        print(f"benchmark failed: {error}", file=sys.stderr)
        sys.exit(1)
