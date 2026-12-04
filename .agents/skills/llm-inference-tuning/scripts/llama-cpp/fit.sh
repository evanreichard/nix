#!/usr/bin/env bash
# Estimate placement without loading weights. Budgets use llama.cpp device names, not PCI indices.
# fit.sh --model PATH --ctx N --vram CUDA0=24124,CUDA1=11163 [--host H]
#        [--dev CUDA0,CUDA1] [--ncmoe 20,22,24] [--headroom 600] [-- <fit args>]

source "$(dirname "${BASH_SOURCE[0]}")/../common.sh"

MODEL=""; CTX=""; DEV=""; NCMOE=""; VRAM=""; HEADROOM=600; EXTRA=()
parse_common_args "$@"
set -- "${REST[@]}"
while [ $# -gt 0 ]; do
  case "$1" in
    --model) MODEL="$2"; shift 2 ;;
    --ctx) CTX="$2"; shift 2 ;;
    --dev) DEV="$2"; shift 2 ;;
    --ncmoe) NCMOE="$2"; shift 2 ;;
    --vram) VRAM="$2"; shift 2 ;;
    --headroom) HEADROOM="$2"; shift 2 ;;
    --) shift; EXTRA=("$@"); break ;;
    *) die "unknown arg: $1" ;;
  esac
done

[ -n "$MODEL" ] || die "--model is required"
[[ "$CTX" =~ ^[1-9][0-9]*$ ]] || die "--ctx must be positive"
[[ "$HEADROOM" =~ ^[0-9]+$ ]] || die "--headroom must be nonnegative"
[ -n "$VRAM" ] || die "--vram is required; use budgets from llama-server --list-devices"
declare -A budgets
scalar=""
if [[ "$VRAM" =~ ^[1-9][0-9]*$ ]]; then
  scalar="$VRAM"
else
  IFS=',' read -ra entries <<< "$VRAM"
  for entry in "${entries[@]}"; do
    [[ "$entry" =~ ^([[:alnum:]_]+)=([1-9][0-9]*)$ ]] || die "invalid device budget: $entry"
    budgets["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
  done
fi

echo "# target=$(target_label) model=$(basename "$MODEL") ctx=$CTX budgets=$VRAM MiB headroom=$HEADROOM MiB"
printf '%-8s %-8s %10s %10s %10s %10s  %s\n' ncmoe device model ctx compute total verdict
IFS=',' read -ra candidates <<< "${NCMOE:-none}"
for n in "${candidates[@]}"; do
  args=(-m "$MODEL" -c "$CTX" -ngl all -fit off -fitp on)
  [ -z "$DEV" ] || args+=(-dev "$DEV")
  if [ "$n" != none ]; then
    [[ "$n" =~ ^[0-9]+$ ]] || die "invalid ncmoe: $n"
    args+=(-ncmoe "$n")
  fi
  output=$(rexec "$(quote_args "$LLAMA_FIT_BIN" "${args[@]}" "${EXTRA[@]}")")
  rows=$(printf '%s\n' "$output" | grep -E '^(CUDA|ROCm|Vulkan|SYCL|Metal|Host)[^ ]* [0-9]+ [0-9]+ [0-9]+ *$') || die "no memory estimates returned"
  while read -r dev a b c; do
    total=$((a + b + c))
    verdict=""
    if [ "$dev" != Host ]; then
      budget="${budgets[$dev]:-$scalar}"
      [ -n "$budget" ] || die "missing --vram budget for $dev"
      if [ "$total" -gt "$budget" ]; then
        verdict="OVER by $((total - budget)) MiB"
      elif [ "$total" -gt $((budget - HEADROOM)) ]; then
        verdict="TIGHT ($((budget - total)) MiB free)"
      else
        verdict="fits ($((budget - total)) MiB free)"
      fi
    fi
    printf '%-8s %-8s %10s %10s %10s %10s  %s\n' "$n" "$dev" "$a" "$b" "$c" "$total" "$verdict"
  done <<< "$rows"
done

printf '\n# Estimates may omit draft contexts and runtime workspace, potentially GiB at long context.\n'
printf '# Confirm real allocation and peak workspace; retain >=500 MiB free per used GPU.\n'
