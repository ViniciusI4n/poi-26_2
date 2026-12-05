#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."

app=$1
label=$2
shift 2 2>/dev/null || { echo "uso: $0 <app> <rotulo> [argumentos extras do k6]" >&2; exit 1; }

declare -A node_port=( [cpu-bound]=30080 [memory-bound]=30081 [io-bound]=30082 )
base_url="http://192.168.49.2:${node_port[$app]}"
cooldown_seconds=90
mkdir -p results
output_prefix="results/${app}-${label}"

echo ">> coletor de metricas: ${output_prefix}-metrics.csv"
./scripts/collect.sh "$app" "${output_prefix}-metrics.csv" &
collector_pid=$!
trap 'kill $collector_pid 2>/dev/null' EXIT

echo ">> k6 contra $base_url $*"
k6 run --quiet -e BASE="$base_url" "$@" \
  --summary-export "${output_prefix}-k6.json" \
  "${app}/load-test/autoscaling.js"

echo ">> coletando por mais ${cooldown_seconds}s para registrar o scale-down"
sleep "$cooldown_seconds"
kill "$collector_pid" 2>/dev/null
trap - EXIT
ls -la "${output_prefix}"*
