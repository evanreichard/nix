from pathlib import Path
import subprocess
import struct
import sys
import tempfile
import unittest


SCRIPTS = Path(__file__).parent


class HelperTests(unittest.TestCase):
    def test_shell_arguments_keep_json_regex_and_spaces_intact(self):
        arguments = ["model path.gguf", '{"preserve_thinking":true}', '^blk[.](0|1).* =CUDA1', "'quoted'; exit 33"]
        quoted = subprocess.check_output(
            ["bash", "-c", 'source "$1"; shift; quote_args "$@"', "bash", str(SCRIPTS / "common.sh"), *arguments],
            text=True)
        output = subprocess.check_output(["bash", "-c", "set -- " + quoted + '; printf "%s\\0" "$@"'])
        self.assertEqual(output.decode().split("\0")[:-1], arguments)

    def test_gguf_fp4_tensors_are_not_mislabeled_as_ternary(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "header.gguf"
            header = struct.pack("<4sIQQ", b"GGUF", 3, 2, 0)
            for type_id in (39, 40):
                name = f"weight{type_id}".encode()
                header += struct.pack("<Q", len(name)) + name + struct.pack("<IQIQ", 1, 32, type_id, 0)
            path.write_bytes(header)
            output = subprocess.check_output([sys.executable, str(SCRIPTS / "llama-cpp/gguf-types.py"), str(path)], text=True)
            self.assertIn("MXFP4", output)
            self.assertIn("NVFP4", output)
            self.assertNotIn("TQ", output)

    def test_fit_uses_each_device_budget_and_preserves_model_path(self):
        with tempfile.TemporaryDirectory() as directory:
            fitter = Path(directory) / "fake fitter"
            fitter.write_text('#!/usr/bin/env bash\n[[ "$2" = "model path.gguf" ]] || exit 9\nprintf "CUDA0 20000 1000 1000 \\nCUDA1 8000 1000 1000 \\nHost 30000 0 100 \\n"\n')
            fitter.chmod(0o755)
            command = ["bash", str(SCRIPTS / "llama-cpp/fit.sh"), "--model", "model path.gguf",
                       "--ctx", "524288", "--fit-bin", str(fitter)]
            output = subprocess.check_output(command + ["--vram", "CUDA0=24124,CUDA1=11163"], text=True)
            self.assertIn("fits (2124 MiB free)", output)
            self.assertIn("fits (1163 MiB free)", output)
            missing = subprocess.run(command + ["--vram", "CUDA0=24124"], capture_output=True, text=True)
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("missing --vram budget for CUDA1", missing.stderr)


if __name__ == "__main__":
    unittest.main()
