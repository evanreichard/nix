#!/usr/bin/env bash
set -euo pipefail

runner="$(dirname "${BASH_SOURCE[0]}")/bench.py"
if command -v python3 >/dev/null 2>&1; then
  exec python3 -B "$runner" "$@"
fi
exec nix run nixpkgs#python3 -- -B "$runner" "$@"
