# Reference Index

Consulted from `SKILL.md`; not loaded unless the workflow needs them. One doc per backend,
plus one for this repo's own deployment.

| Doc | Contents |
| --- | --- |
| `llama-cpp.md` | The whole llama.cpp workflow: deployment shapes, flag reference, bottleneck guide, benchmark rules |
| `vllm.md` | vLLM generically: the levers in order of effect, what the boot log resolves, endpoints and measurement, diagnosis |
| `hyperqwen.md` | This repo's vLLM image under llama-swap — what is ours to change, booting and verifying a profile, the image-bump procedure, quirks. Assumes `vllm.md` |

## Helper Validation

Run from the repository root:

```bash
PYTHONDONTWRITEBYTECODE=1 nix run nixpkgs#python3 -- -m unittest discover \
  -s .agents/skills/llm-inference-tuning/scripts -p 'test_*.py' -v
```

These contract/transport fixtures do not prove live backend behavior; smoke-test changed
API assumptions on an isolated small-context server before a tuning sweep.

## Style

- Defer to the target's `--help` over anything written here; flag names change between builds.
- Every performance claim carries the measurement that produced it, with the hardware it came from. Unmeasured advice is marked as such.
- Add a row to an existing table before creating a new doc. A new doc earns its place only when a topic needs more than a table — and a backend-specific doc must be readable without the others, except where it says otherwise (`hyperqwen.md` assumes `vllm.md`).
