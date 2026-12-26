#!/usr/bin/env bash
set -euo pipefail

data="${1:-/mnt/ssd/NInfer}"
mkdir -p "$data"
file=Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer
revision=a777cced6ecaf8f33b2eed3ed2811c94d564b5f0
base="https://huggingface.co/WaveCut/Muse-Glimmer-1.5-30B-NVFP4-NInfer-all/resolve/$revision"
sha=8233f24ad7c3e6c3572f78cb4946a2f8f8c2b12426ab5721e39ef08fc0de86da
verify() { printf '%s  %s\n' "$sha" "$1" | sha256sum --check --status; }
if ! { [ -f "$data/$file" ] && verify "$data/$file"; }; then
  partial="$data/$file.$revision.partial"
  curl --fail --location --continue-at - --output "$partial" "$base/$file"
  verify "$partial"
  mv "$partial" "$data/$file"
fi
mkdir -p "$data/glimmer15-license"
for doc in LICENSE USAGE_POLICY.md; do
  curl --fail --location --output "$data/glimmer15-license/$doc" "$base/$doc"
done
printf 'Verified %s\n' "$data/$file"
