#!/usr/bin/env bash
# Fetch the Ember-Glimmer-1.5-30B EXL3 checkpoint and its DFlash-2 assistant.
set -euo pipefail

data="${1:-/mnt/ssd/Ember}"
dir="$data/Ember-Glimmer-1.5-30B"
assistant="$dir/assistant"
mkdir -p "$assistant"

model_rev=e1fe9f495e1bb8ea3aea8eaf1c532c02e396c3d4
assistant_rev=9215c93162615cad34573c56b4492fe22f1e6542
model_base="https://huggingface.co/Kryzern/Ember-Glimmer-1.5-30B/resolve/$model_rev"
assistant_base="https://huggingface.co/Honkware/Muse-Glimmer-1.5-30B-assistant-exl3-2.8bpw/resolve/$assistant_rev"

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

while read -r sha file; do
  fetch "$model_base/$file" "$dir/$file" "$sha"
done <<'EOF'
ea996e9c9830d740c1527fbd51a3dd88ef2633bbfce9a6e969b2d617af5f5be3 chat_template.jinja
ddccd147b55fa1ed5ada3d4265e913009ca80d09f4108a10cf3663253bfc47fd config.json
f2c48811003a312cce6378b2bf1981cd06948cc0560d25069f8bda097d6231f7 ember_mix_plan.json
2d4f50d0d337945659503d0f6398e624cb38b7d43f9efb61272dac9851c6cff9 generation_config.json
6be644fb274774af47c089e6fe196bdfc8d3ed75c80069395c5c146dd34c06fe model-00001-of-00004.safetensors
14e2fdc51e1d6831039dd842fad20e2d0e54f3d3e958c29b689a71cfe9658c1a model-00002-of-00004.safetensors
dd91365e8ff7c6e979b7b44fc6e672b7fa9b096b7ee772cc0c63f8f9310da072 model-00003-of-00004.safetensors
35f636e21b92917c29be00f8d91f4d682ba1d5bc537d8c54287d968e1fe0a6dc model-00004-of-00004.safetensors
89be7a8b0637cc3849c1482c52c95c059c414cf9cfe5016fba88a94f29e22b93 model-vision-exl3.safetensors
35d64115e3c29994f5afd671d31b2c6aad5a0c8bf2356253c4879e00cf0c469f model.safetensors.index.json
c9dbee66967b58f31a7c27f723c3760da3526ccd0427578e8905b0abb0031c4d tokenizer.json
69a5398d64dd4b539c8dda2cd66a36397950241d6846acd3e24c75ef3586137f tokenizer_config.json
EOF

fetch "$assistant_base/model.safetensors" "$assistant/model.safetensors" \
  beea86615163ea7853d44e654dd681f2188049ac89b8ccbc4bf8a5180aa285c9
printf 'Verified %s\n' "$dir"
