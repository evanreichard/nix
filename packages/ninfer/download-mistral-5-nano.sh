#!/usr/bin/env bash
set -euo pipefail

dir="${1:-/mnt/ssd/NInfer}"
mkdir -p "$dir"

# The NInfer v4 artifact is the file the fork's launch profile and benchmarks were measured on:
# pre-converted, so no mistral5_mxfp4 conversion run is needed. 57.8 GiB.
file=Mistral-5-Nano-95B-A7B-Unbound-MXFP4-ninferall-v4.ninfer
sha=921f87e31f72d734dd719bda947467079b28edc9813cd43c98148ccc1908db03
url=https://huggingface.co/schlambo/Mistral-5-Nano-95B-A7B-Unbound-NInfer/resolve/main/$file

if [ -f "$dir/$file" ] && printf '%s  %s\n' "$sha" "$dir/$file" | sha256sum --check --status; then
  printf 'Verified existing %s\n' "$file"
  exit 0
fi

curl --fail --location --retry 5 --retry-delay 3 --connect-timeout 30 \
  --continue-at - --output "$dir/$file.partial" "$url"
printf '%s  %s\n' "$sha" "$dir/$file.partial" | sha256sum --check
mv "$dir/$file.partial" "$dir/$file"

curl --fail --location --output "$dir/LICENSE.md" \
  https://huggingface.co/schlambo/Mistral-5-Nano-95B-A7B-Unbound-NInfer/resolve/main/LICENSE.md
curl --fail --location --output "$dir/NOTICE" \
  https://huggingface.co/schlambo/Mistral-5-Nano-95B-A7B-Unbound-NInfer/resolve/main/NOTICE
