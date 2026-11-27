#!/usr/bin/env bash
set -euo pipefail

data="${1:-/mnt/ssd/Maya/Inkling-2-Mini}"
mkdir -p "$data"

fetch() {
  local file="$1" sha="$2" url="$3"
  if [ -f "$data/$file" ] && printf '%s  %s\n' "$sha" "$data/$file" | sha256sum --check --status; then
    printf 'Verified existing %s\n' "$file"
    return
  fi
  curl --fail --location --retry 5 --retry-delay 3 --connect-timeout 30 \
    --continue-at - --output "$data/$file.partial" "$url"
  printf '%s  %s\n' "$sha" "$data/$file.partial" | sha256sum --check
  mv "$data/$file.partial" "$data/$file"
}

# Original Layout - The repository root switched to inkling2_loop; Maya requires the earlier inkling2 GGUF.
gguf=https://huggingface.co/unsloth/Inkling-2-Mini-GGUF/resolve/bfb41c017f4f78a680505b5d38b5789e886bd31c
fetch Inkling-2-Mini-UD-Q4_K_XL.gguf e62d463c135ffe283df8d94b279a96ca145ac128b52ce854478613045bf4de15 "$gguf/Inkling-2-Mini-UD-Q4_K_XL.gguf"
fetch mmproj-BF16.gguf 2c165c78790e78a3f45a2d1e9e931083e52ee69d45ff2a0dc9c281fdf1a666e7 "$gguf/mmproj-BF16.gguf"
fetch mtp.safetensors 7c3b651317f01f73bcf4e1dceba66ef8b7e1a1eac6bc171e882e690a4b10a1d2 \
  https://huggingface.co/thinkingmachines/Inkling-2-Mini/resolve/c9d028302cd0f035fdf8e7e91f089a4ce94d2195/mtp.safetensors
