import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request


package = Path(sys.argv[1])
expected = set(sys.argv[2:])
for executable in ("maya-ik2", "maya", "maya-vision"):
    path = package / "bin" / executable
    assert path.exists() == (executable in expected), f"Wrong component selection: {executable}"
    if executable in expected:
        result = subprocess.run([path], capture_output=True, text=True, timeout=10)
        assert result.returncode in (1, 2), result
        usage = "maya generate" if executable == "maya" else "usage"
        assert usage in (result.stdout + result.stderr).lower(), result

with tempfile.TemporaryDirectory() as directory:
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    config = Path(directory) / "config.json"
    config.write_text("{}")
    with tempfile.TemporaryFile(mode="w+") as log:
        process = subprocess.Popen(
            [
                package / "bin" / "maya-server",
                "--engine", "mock",
                "--config", str(config),
                "--host", "127.0.0.1",
                "--port", str(port),
                "--script", "Package smoke test passed.",
            ],
            cwd=directory,
            env={**os.environ, "HOME": directory, "MAYA_SAVINGS_PATH": "off"},
            stdout=log,
            stderr=subprocess.STDOUT,
        )
        base = f"http://127.0.0.1:{port}"

        def request(path, data=None):
            body = None if data is None else json.dumps(data).encode()
            req = urllib.request.Request(
                base + path, data=body, headers={"Content-Type": "application/json"}
            )
            with urllib.request.urlopen(req, timeout=10) as response:
                return response.read()

        try:
            deadline = time.monotonic() + 30
            while True:
                assert process.poll() is None, "Server exited before readiness"
                try:
                    health = json.loads(request("/health"))
                    break
                except (urllib.error.URLError, ConnectionError):
                    if time.monotonic() >= deadline:
                        raise TimeoutError("Server did not become ready")
                    time.sleep(0.1)
            assert health["status"] == "ok", health
            models = json.loads(request("/v1/models"))
            model = models["data"][0]["id"]
            response = json.loads(request("/v1/chat/completions", {
                "model": model,
                "messages": [{"role": "user", "content": "Hello"}],
                "max_tokens": 64,
                "reasoning_effort": "none",
            }))
            assert response["choices"][0]["message"]["content"] == "Package smoke test passed.", response
            assert b"<html" in request("/").lower()
        except BaseException:
            log.seek(0)
            print(log.read(), file=sys.stderr)
            raise
        finally:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()

print("Installed binaries, HTTP API, and web UI smoke tests passed.")
