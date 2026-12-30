#!/usr/bin/env bash
# Fetch the WaveCut Qwen3.8-Flash-Next Q2_0 artifact and its IQ4_NL n-gram table for NInfer.
set -euo pipefail

data="${1:-/mnt/ssd/NInfer}"
mkdir -p "$data"

model_rev=481c582edf4b06fc4d830514d4e3a1d1b1bc99ed
table_rev=8a0c517be5b2cdcee1327a247c860668cf14cf46
model_base="https://huggingface.co/WaveCut/Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-NInfer-all/resolve/$model_rev"
table_base="https://huggingface.co/WaveCut/Qwen3.8-Flash-Next-ngram-table-NInfer-all/resolve/$table_rev"

fetch() {
  local url=$1 path=$2 sha=$3
  verify() { printf '%s  %s\n' "$sha" "$1" | sha256sum --check --status; }
  if [ -f "$path" ] && verify "$path"; then return 0; fi
  local partial="$path.partial"
  curl --fail --location --retry 5 --retry-delay 5 --connect-timeout 30 --continue-at - \
    --output "$partial" "$url"
  verify "$partial"
  mv "$partial" "$path"
}

fetch "$model_base/Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-ninfer-v3.ninfer" \
  "$data/Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-ninfer-v3.ninfer" \
  c2251eee66074c81a6cc516364a9a7ca6d3a2e98bc92c1b28b8cc7b53b0a4fec
fetch "$table_base/Qwen3.8-Flash-Next-ngram-table-IQ4_NL-ninfer-v3.ninfer" \
  "$data/Qwen3.8-Flash-Next-ngram-table-IQ4_NL-ninfer-v3.ninfer" \
  81006fbee3f30934f653a635eac6c0415aa0fd6d1aa28b660cd6fa73e8f1bd4e
printf 'Verified %s\n' "$data"
