#!/usr/bin/env bash
set -euo pipefail

if (( $# != 1 )); then
  printf 'Usage: %s WORKSPACE\n' "$0" >&2
  exit 1
fi
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
workspace=$(realpath -m -- "$1")
docker=${DOCKER:-docker}
image=gitea.va.reichard.io/evan/strata:qwen4-v0.2.29-engine0.1.77
release=https://github.com/Niko1221/Strata/releases/download/v0.2.29

if "$docker" --version | grep -qi podman; then
  printf 'Use the real Docker CLI, not podman-docker; set DOCKER or run through nix shell nixpkgs#docker.\n' >&2
  exit 1
fi
mkdir -p "$workspace/downloads"
exec 9> "$workspace/build.lock"
flock -n 9 || { printf 'Workspace already in use.\n' >&2; exit 1; }

fetch() {
  local name=$1 hash=$2 url=$3
  local dest="$workspace/downloads/$name"
  if ! test -f "$dest"; then
    curl -fL --connect-timeout 20 --max-time 600 "$url" -o "$dest.partial"
    printf '%s  %s\n' "$hash" "$dest.partial" | sha256sum -c -
    mv -- "$dest.partial" "$dest"
  fi
  printf '%s  %s\n' "$hash" "$dest" | sha256sum -c -
}

engine=strata-q4-lite-0.1.77-linux-x86_64-cuda-cuda13.tar.gz
control=strata-control-0.1.77-linux-x86_64.tar.gz
fetch "$engine" d158125045a892f4e403f633b00c272c32ff5de99dbc5c36f4581b9a098c7c41 "$release/$engine"
fetch "$control" 211d41214fe31399e2e84acf320ce56c974bf5eb5c000853a5e55165f6c9bc82 "$release/$control"
fetch make_profile.py 01b05a405e6791f7590bb20f9d660bb59cd55cd3ba25190eb377f424b10dce93 \
  https://raw.githubusercontent.com/Niko1221/Strata/3f72fa282604d2405e00a73c928c5076bc0c0df0/terminal/tools/make_profile.py

context=$(mktemp -d "$workspace/context.XXXXXX")
trap 'rm -rf -- "$context"' EXIT
mkdir "$context/runtime" "$context/control"
tar -xzf "$workspace/downloads/$engine" -C "$context/runtime"
tar -xzf "$workspace/downloads/$control" -C "$context/control"
cp -- "$workspace/downloads/make_profile.py" "$context/make_profile.py"
"$docker" build --load --platform linux/amd64 --file "$here/Dockerfile" --tag "$image" "$context"
printf '\nBuilt %s locally; nothing pushed.\n' "$image"
