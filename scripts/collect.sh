#!/usr/bin/env bash
app=$1
output_csv=$2
namespace=poi
interval_seconds=15

if [ -z "$app" ] || [ -z "$output_csv" ]; then
  echo "uso: $0 <app> <saida.csv>" >&2
  exit 1
fi

ready_replicas() {
  local kind=deploy
  [ "$app" = "memory-bound" ] && kind=sts
  kubectl get "$kind" "$app" -n "$namespace" -o jsonpath='{.status.readyReplicas}'
}

sum_column() {
  awk -v col="$1" '{gsub(/(m|Mi)/, "", $col); total += $col} END {print total + 0}'
}

echo "timestamp,ready_replicas,cpu_total_milicores,mem_total_Mi" > "$output_csv"
while true; do
  pods_usage=$(kubectl top pods -n "$namespace" -l app="$app" --no-headers 2>/dev/null)
  cpu_milicores=$(echo "$pods_usage" | sum_column 2)
  mem_mebibytes=$(echo "$pods_usage" | sum_column 3)
  echo "$(date +%s),$(ready_replicas || echo 0),$cpu_milicores,$mem_mebibytes" >> "$output_csv"
  sleep "$interval_seconds"
done
