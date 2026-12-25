import contextlib
import copy
import io
import json
from pathlib import Path
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import bench


def response(prompt=512, output=384):
    return {
        "usage": {"prompt_tokens": prompt, "completion_tokens": output,
                  "prompt_tokens_details": {"cached_tokens": 0}},
        "timings": {"cache_n": 0, "prompt_n": prompt, "predicted_n": output,
                    "prompt_ms": 1000, "predicted_ms": 2000},
        "metrics": {"time_to_first_token_ms": 1000, "tokens_per_second": 192},
        "choices": [{"message": {"content": "measured output"}}],
    }


class MeasurementTests(unittest.TestCase):
    def test_score_is_weighted_seconds_and_preserves_vllm_proxy_label(self):
        for backend in ("llama-cpp", "ninfer", "vllm"):
            result = bench.measure(response(), backend, 512, 384, 2)
            self.assertEqual(result["score_seconds"], 5)
            self.assertEqual(result["prefill_tokens_per_second"], 512)
            self.assertEqual(result["generation_tokens_per_second"], 192)
            self.assertEqual("estimate" in result["timing_basis"], backend == "vllm")

    def test_unverifiable_runs_are_not_scored(self):
        alterations = [
            ("cached prefix", lambda r: r["usage"]["prompt_tokens_details"].update(cached_tokens=12)),
            ("short output", lambda r: r["usage"].update(completion_tokens=128)),
            ("different prompt", lambda r: r["usage"].update(prompt_tokens=511)),
            ("partial prefill", lambda r: r["timings"].update(prompt_n=500)),
            ("missing timing", lambda r: r["timings"].pop("predicted_ms")),
            ("invalid timing", lambda r: r["timings"].update(prompt_ms=float("nan"))),
        ]
        for name, alter in alterations:
            with self.subTest(name=name):
                body = response()
                alter(body)
                with self.assertRaises(bench.BenchmarkError):
                    bench.measure(body, "llama-cpp", 512, 384, 2)

    def test_extra_json_cannot_change_cache_or_workload(self):
        for key in ("cache_prompt", "cache_salt", "max_tokens", "max_completion_tokens", "messages"):
            with self.subTest(key=key), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    bench.arguments(["--context", "2048", "--quant-class", "Q4", "--extra-json", json.dumps({key: False})])


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.requests = []
        self.corrupt = None
        self.context = 2048
        self.allocated = None
        self.props_allocated = None
        self.slots = 1
        test = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                if self.path == "/models/sse":
                    event = {"event": "status_change", "data": {"status": "loaded",
                             "memory": {"n_ctx": test.allocated or test.context}}}
                    if test.corrupt == "missing_allocation":
                        event["data"].pop("memory")
                    self.send(event, sse=True)
                elif self.path == "/props":
                    self.send({"default_generation_settings": {"n_ctx": test.props_allocated or test.context}, "total_slots": test.slots})
                else:
                    self.send({"data": [{"id": "bench", "max_model_len": test.context}]})

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                test.requests.append((self.path, body))
                if self.path == "/apply-template":
                    self.send({"prompt": body["messages"][0]["content"]})
                elif self.path == "/tokenize":
                    content = body.get("content", body.get("messages", [{}])[0].get("content", ""))
                    count = len(content.split()) + 3
                    self.send({"tokens": [0] * count, "count": count})
                else:
                    if test.corrupt == "http" and body["max_tokens"] >= 384:
                        self.send({"error": "backend failure"}, status=500)
                        return
                    count = len(body["messages"][0]["content"].split()) + 3
                    result = response(count, body["max_tokens"])
                    if test.corrupt == "cached":
                        result["usage"]["prompt_tokens_details"]["cached_tokens"] = 12
                    if body["max_tokens"] >= 384:
                        if test.corrupt == "timeout":
                            time.sleep(0.3)
                        elif test.corrupt == "slow_decode":
                            result["timings"]["predicted_ms"] = 30000
                        elif test.corrupt == "slow_prefill":
                            result["timings"]["prompt_ms"] = 601000
                        elif test.corrupt == "borderline_prefill":
                            result["timings"]["prompt_ms"] = count / 477 * 1000
                    self.send(result)

            def send(self, body, status=200, sse=False):
                raw = json.dumps(body).encode()
                if sse:
                    raw = b"data: " + raw + b"\n\n"
                self.send_response(status)
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                try:
                    self.wfile.write(raw)
                except BrokenPipeError:
                    pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.temp = tempfile.TemporaryDirectory()
        self.output = Path(self.temp.name) / "result"
        self.argv = ["--port", str(self.server.server_port), "--context", "2048",
                     "--quant-class", "Q4", "--depth", "600", "--repeat", "2",
                     "--prefill-sample-tokens", "256", "--output-dir", str(self.output)]

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def test_llama_cli_counts_tokens_disables_cache_and_saves_raw_results(self):
        self.check_runner("llama-cpp")
        scored = [body for path, body in self.requests if path.endswith("completions") and body["max_tokens"] == 384]
        self.assertTrue(all(body["cache_prompt"] is False and body["ignore_eos"] for body in scored))

    def test_vllm_cli_uses_unique_cache_salts_and_fixed_output_length(self):
        self.check_runner("vllm")
        scored = [body for path, body in self.requests if path.endswith("completions") and body["max_tokens"] == 384]
        self.assertEqual(len({body["cache_salt"] for body in scored}), 2)
        self.assertTrue(all(body["min_tokens"] == 384 for body in scored))

    def test_ninfer_cli_counts_tokens_disables_cache_and_trusts_props_capacity(self):
        # NInfer serves no llama.cpp-router load event, so its allocation fact is /props alone;
        # the missing SSE memory field that fails llama-cpp must not fail this backend.
        self.corrupt = "missing_allocation"
        self.check_runner("ninfer")
        scored = [body for path, body in self.requests if path.endswith("completions") and body["max_tokens"] == 384]
        self.assertTrue(all(body["cache_prompt"] is False and body["ignore_eos"] for body in scored))
        evidence = json.loads((self.output / "server.json").read_text())["allocation_evidence"]
        self.assertEqual(evidence["default_generation_settings"]["n_ctx"], self.context)

    def check_runner(self, backend):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(bench.main(self.argv + ["--backend", backend]), 0)
        results = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual(len(results), 2)
        for result in results:
            self.assertEqual(result["score_seconds"], 5)
            self.assertLessEqual(abs(result["prompt_tokens"] - 600), 32)
            self.assertEqual(result["cached_tokens"], 0)
        self.assertEqual(results[0]["prompt_sha256"], results[1]["prompt_sha256"])
        self.assertEqual(len(list(self.output.glob("*.response.json"))), 2)
        self.assertEqual(len((self.output / "results.jsonl").read_text().splitlines()), 2)

    def test_http_error_or_cached_run_produces_no_score(self):
        for corruption in ("http", "cached"):
            with self.subTest(corruption=corruption):
                self.output = Path(self.temp.name) / corruption
                self.corrupt = corruption
                argv = self.argv[:-1] + [str(self.output)]
                with self.assertRaises(bench.BenchmarkError), contextlib.redirect_stdout(io.StringIO()):
                    bench.main(argv)
                self.assertFalse((self.output / "results.jsonl").exists())

    def test_screening_broadens_depth_but_only_final_workload_is_scored(self):
        self.context = 16384
        argv = self.argv.copy()
        argv[argv.index("2048")] = "16384"
        argv[argv.index("600")] = "12000"
        with contextlib.redirect_stdout(io.StringIO()) as output:
            bench.main(argv)
        rows = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual([row["phase"] for row in rows], ["screen", "screen", "measurement", "measurement"])
        self.assertNotIn("score_seconds", rows[0])
        self.assertNotIn("score_seconds", rows[1])
        self.assertLess(rows[0]["prompt_tokens"], rows[1]["prompt_tokens"])
        self.assertLess(rows[1]["prompt_tokens"], rows[2]["prompt_tokens"])
        self.assertEqual(rows[2]["score_seconds"], 5)

    def test_full_allocation_projection_does_not_veto_small_actual_request(self):
        self.context = 2097152
        argv = self.argv.copy()
        argv[argv.index("2048")] = str(self.context)
        with contextlib.redirect_stdout(io.StringIO()) as output:
            bench.main(argv)
        rows = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertGreater(rows[0]["projected_full_prefill_seconds"], 600)
        self.assertEqual(rows[0]["status"], "ok")
        self.assertEqual(rows[0]["score_seconds"], 5)

    def test_prefill_floor_waits_for_sufficient_depth(self):
        self.context = 16384
        self.corrupt = "borderline_prefill"
        argv = self.argv.copy()
        argv[argv.index("2048")] = str(self.context)
        argv[argv.index("600")] = "12000"
        argv[argv.index("256")] = "8000"
        with self.assertRaises(bench.ConsultRequired), contextlib.redirect_stdout(io.StringIO()) as output:
            bench.main(argv)
        rows = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual(len(rows), 2)
        self.assertFalse(rows[0]["prefill_gate_checked"])
        self.assertEqual(rows[0]["status"], "ok")
        self.assertTrue(rows[1]["prefill_gate_checked"])
        self.assertEqual(rows[1]["status"], "consult_user")
        self.assertNotIn("score_seconds", rows[1])

    def test_tiny_diagnostic_has_no_ranking_score(self):
        argv = self.argv.copy()
        argv[argv.index("256")] = "8000"
        with contextlib.redirect_stdout(io.StringIO()) as output:
            bench.main(argv)
        row = json.loads(output.getvalue().splitlines()[0])
        self.assertFalse(row["prefill_gate_checked"])
        self.assertNotIn("score_seconds", row)

    def test_cheap_next_stage_runs_even_if_distant_target_projects_over_budget(self):
        self.context = 65536
        argv = self.argv.copy()
        argv[argv.index("2048")] = str(self.context)
        argv[argv.index("600")] = "50000"
        with self.assertRaises(bench.ConsultRequired), contextlib.redirect_stdout(io.StringIO()) as output:
            bench.main(argv + ["--budget-seconds", "8"])
        rows = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual(len(rows), 2)
        self.assertGreater(rows[0]["projected_target_seconds"], 8)
        self.assertLess(rows[0]["projected_next_request_seconds"], 8)
        self.assertEqual(rows[0]["status"], "ok")
        self.assertEqual(rows[1]["status"], "consult_user")

    def test_bad_projection_stops_before_expensive_request(self):
        self.context = 16384
        argv = self.argv.copy()
        argv[argv.index("2048")] = "16384"
        argv[argv.index("600")] = "12000"
        with self.assertRaises(bench.ConsultRequired), contextlib.redirect_stdout(io.StringIO()):
            bench.main(argv + ["--budget-seconds", "3"])
        measured = [body for path, body in self.requests if path.endswith("completions") and body["max_tokens"] == 384]
        self.assertEqual(len(measured), 1)
        rows = [json.loads(line) for line in (self.output / "results.jsonl").read_text().splitlines()]
        self.assertEqual(rows[0]["status"], "consult_user")
        self.assertNotIn("score_seconds", rows[0])

    def test_runtime_and_measured_performance_limits_require_consultation(self):
        for corruption in ("timeout", "slow_decode", "slow_prefill"):
            with self.subTest(corruption=corruption):
                self.corrupt = corruption
                directory = Path(self.temp.name) / corruption
                argv = self.argv[:-1] + [str(directory)]
                if corruption == "timeout":
                    argv += ["--budget-seconds", "0.05"]
                with self.assertRaises(bench.ConsultRequired), contextlib.redirect_stdout(io.StringIO()):
                    bench.main(argv)
                if corruption != "timeout":
                    result = json.loads((directory / "results.jsonl").read_text())
                    self.assertEqual(result["status"], "consult_user")
                    self.assertNotIn("score_seconds", result)

    def test_capped_or_unverifiable_allocation_and_multiple_slots_are_rejected(self):
        for failure in ("capped", "missing_allocation", "multiple_slots"):
            with self.subTest(failure=failure):
                self.allocated = 4096 if failure == "capped" else None
                self.slots = 2 if failure == "multiple_slots" else 1
                self.corrupt = failure
                argv = self.argv[:-1] + [str(Path(self.temp.name) / failure)]
                with self.assertRaises(bench.BenchmarkError):
                    bench.main(argv)
        self.assertFalse(any(path.endswith("completions") for path, _ in self.requests))

    def test_ninfer_rejects_capped_allocation_and_multiple_slots(self):
        for failure in ("capped", "multiple_slots"):
            with self.subTest(failure=failure):
                self.props_allocated = 4096 if failure == "capped" else None
                self.slots = 2 if failure == "multiple_slots" else 1
                argv = self.argv[:-1] + [str(Path(self.temp.name) / f"ninfer-{failure}")]
                with self.assertRaises(bench.BenchmarkError):
                    bench.main(argv + ["--backend", "ninfer"])
        self.assertFalse(any(path.endswith("completions") for path, _ in self.requests))

    def test_allocation_mismatch_fails_before_generation(self):
        argv = copy.copy(self.argv)
        argv[argv.index("2048")] = "4096"
        with self.assertRaises(bench.BenchmarkError):
            bench.main(argv)
        self.assertFalse(any(path.endswith("completions") for path, _ in self.requests))


if __name__ == "__main__":
    unittest.main()
