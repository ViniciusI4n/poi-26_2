#!/usr/bin/env bash
app=$1
output_csv=$2
namespace=poi
interval_seconds=30

if [ -z "$app" ] || [ -z "$output_csv" ]; then
  echo "uso: $0 <app> <saida.csv>" >&2
  exit 1
fi

vpa_target_for_app() {
  kubectl get vpa -n "$namespace" -o jsonpath="{range .items[?(@.spec.targetRef.name=='$app')]}{.status.recommendation.containerRecommendations[0].target.cpu},{.status.recommendation.containerRecommendations[0].target.memory}{end}" 2>/dev/null
}

pods_with_requests() {
  kubectl get pods -n "$namespace" -l app="$app" -o jsonpath='{range .items[*]}{.metadata.name},{.spec.containers[0].resources.requests.cpu},{.spec.containers[0].resources.requests.memory}{"\n"}{end}' 2>/dev/null
}

echo "timestamp,pod,cpu_request,mem_request,vpa_target_cpu,vpa_target_mem" > "$output_csv"
while true; do
  timestamp=$(date +%s)
  target=$(vpa_target_for_app)
  pods_with_requests | while IFS= read -r pod_line; do
    [ -n "$pod_line" ] && echo "$timestamp,$pod_line,${target:-,}" >> "$output_csv"
  done
  sleep "$interval_seconds"
done
