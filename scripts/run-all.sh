#!/usr/bin/env bash
cd "$(dirname "$0")/.."
namespace=poi
settle_seconds=120
updater_wait_seconds=180
mkdir -p results
exec >> results/run-all.log 2>&1

log() { echo "[$(date '+%F %T')] $*"; }

declare -A workload_kind=( [cpu-bound]=deploy [io-bound]=deploy [memory-bound]=sts )
declare -A original_replicas=( [cpu-bound]=2 [io-bound]=2 [memory-bound]=1 )
apps="cpu-bound io-bound memory-bound"

restore_workload() {
  local app=$1
  kubectl scale "${workload_kind[$app]}" "$app" -n "$namespace" --replicas="${original_replicas[$app]}"
}

run_hpa_experiment() {
  local app=$1 policy=$2
  log "HPA politica $policy em $app"
  kubectl apply -f "k8s/${app}-hpa-${policy}.yaml"
  ./scripts/run-test.sh "$app" "hpa-$policy"
  kubectl delete hpa "${app}-hpa-${policy}" -n "$namespace"
  restore_workload "$app"
  log "estabilizando por ${settle_seconds}s"
  sleep "$settle_seconds"
}

run_vpa_off_experiment() {
  local app=$1
  log "VPA Off em $app (somente recomendacao)"
  ./scripts/vpa-collect.sh "$app" "results/${app}-vpa-off-vpa.csv" &
  local vpa_collector_pid=$!
  ./scripts/run-test.sh "$app" "vpa-off"
  kill "$vpa_collector_pid" 2>/dev/null
  sleep 60
}

run_vpa_auto_experiment() {
  local app=$1
  log "VPA Auto em $app"
  log "removendo o VPA Off do mesmo alvo: dois VPAs sobre o mesmo workload conflitam"
  kubectl delete vpa "${app}-vpa-off" -n "$namespace"
  if [ "$app" = "memory-bound" ]; then
    log "subindo memory-bound para 2 replicas: o updater nao expulsa o unico pod de um workload"
    kubectl scale sts memory-bound -n "$namespace" --replicas=2
    sleep 45
  fi
  kubectl apply -f "k8s/${app}-vpa-auto.yaml"
  sleep 60
  ./scripts/vpa-collect.sh "$app" "results/${app}-vpa-auto-vpa.csv" &
  local vpa_collector_pid=$!
  ./scripts/run-test.sh "$app" "vpa-auto"
  log "aguardando ${updater_wait_seconds}s para o updater agir apos a carga"
  sleep "$updater_wait_seconds"
  kill "$vpa_collector_pid" 2>/dev/null
  log "restaurando $app: VPA Off de volta, rollout para voltar aos requests originais"
  kubectl delete vpa "${app}-vpa-auto" -n "$namespace"
  kubectl apply -f "k8s/${app}-vpa-off.yaml"
  kubectl rollout restart "${workload_kind[$app]}/$app" -n "$namespace"
  [ "$app" = "memory-bound" ] && kubectl scale sts memory-bound -n "$namespace" --replicas=1
  log "estabilizando por ${settle_seconds}s"
  sleep "$settle_seconds"
}

log "========== INICIO DA MATRIZ DE EXPERIMENTOS =========="
for app in $apps; do
  run_hpa_experiment "$app" a
  run_hpa_experiment "$app" b
done
for app in $apps; do
  run_vpa_off_experiment "$app"
  run_vpa_auto_experiment "$app"
done
log "========== FIM DA MATRIZ =========="
