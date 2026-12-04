#!/usr/bin/env bash
# Shared helpers for inference benchmark scripts. Source, don't execute.

set -euo pipefail

INFER_HOST="${INFER_HOST:-}"
INFER_PORT="${INFER_PORT:-8082}"
LLAMA_SERVER_BIN="${LLAMA_SERVER_BIN:-llama-server}"
LLAMA_FIT_BIN="${LLAMA_FIT_BIN:-llama-fit-params}"

# Consume --host/--port/--server-bin/--fit-bin from "$@"; leave the rest in REST[].
parse_common_args() {
  REST=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --host) INFER_HOST="$2"; shift 2 ;;
      --port) INFER_PORT="$2"; shift 2 ;;
      --server-bin) LLAMA_SERVER_BIN="$2"; shift 2 ;;
      --fit-bin) LLAMA_FIT_BIN="$2"; shift 2 ;;
      *) REST+=("$1"); shift ;;
    esac
  done
}

quote_args() {
  printf '%q ' "$@"
}

# Run a shell string on the target (remote when --host given, else local).
rexec() {
  if [ -n "$INFER_HOST" ]; then
    ssh -o BatchMode=yes "$INFER_HOST" "$1"
  else
    bash -c "$1"
  fi
}

# Pipe stdin into a file on the target.
rput() {
  if [ -n "$INFER_HOST" ]; then
    ssh -o BatchMode=yes "$INFER_HOST" "cat > $1"
  else
    cat > "$1"
  fi
}

target_label() {
  if [ -n "$INFER_HOST" ]; then echo "$INFER_HOST"; else echo "localhost"; fi
}

die() { echo "error: $*" >&2; exit 1; }
