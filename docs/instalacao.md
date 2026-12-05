# Instalação e configuração — HPA e VPA (Atividade 5.2)

Infraestrutura da atividade 5.1: VM `vm-k8s-grupo-3` (Ubuntu, 4 vCPUs / 8 GB) na cloud do LSD/UFCG, rodando um cluster **minikube** de nó único (Kubernetes v1.37.0, containerd). As três aplicações ([repositório da 5.1](https://github.com/ViniciusI4n/poi-26_2)) rodam no namespace `poi`:

| App | Tipo | Porta (NodePort) | Requests | Limits |
|---|---|---|---|---|
| cpu-bound (proof-of-work, Spring Boot) | Deployment (2 réplicas) | 30080 | 250m / 256Mi | 1 CPU / 512Mi |
| io-bound (encurtador de URL + Postgres, Spring Boot) | Deployment (2 réplicas) | 30082 | 250m / 384Mi | 1 CPU / 768Mi |
| memory-bound (base de estudantes em memória, C++) | StatefulSet (1 réplica) | 30081 | 250m / 256Mi | 1 CPU / 1Gi |

Como todas as apps já definiam `resources.requests` desde a 5.1, nenhuma alteração nos manifestos originais foi necessária — pré-requisito do HPA por utilização percentual já atendido.

## 1. Metrics Server

O HPA decide escalar consultando a API `metrics.k8s.io`, alimentada pelo metrics-server, que não vem habilitado. Em minikube é um addon:

```bash
minikube addons enable metrics-server
```

Validação (leva ~1 min até o primeiro ciclo de coleta):

```bash
kubectl top nodes
kubectl top pods -n poi
```

## 2. Vertical Pod Autoscaler

O VPA não faz parte do Kubernetes; é instalado do repositório oficial `kubernetes/autoscaler`:

```bash
git clone --depth 1 https://github.com/kubernetes/autoscaler.git
cd autoscaler
git fetch --depth 1 origin tag vertical-pod-autoscaler-1.8.1   # o clone raso não traz as tags que o instalador usa
cd vertical-pod-autoscaler
./hack/vpa-up.sh
```

O script gera os certificados TLS do webhook e cria três componentes no `kube-system`:

- **vpa-recommender** — calcula continuamente quanto cada pod deveria pedir de CPU/memória;
- **vpa-updater** — expulsa pods cujo request está fora da recomendação (modo `Auto`);
- **vpa-admission-controller** — webhook que injeta os requests recomendados quando o pod é recriado.

Validação:

```bash
kubectl get pods -n kube-system | grep vpa      # 3 pods Running
kubectl get crd | grep verticalpodautoscaler    # CRDs criados
```

## 3. Políticas configuradas

- `k8s/<app>-hpa-a.yaml` — política A "agressiva": alvo 50% de CPU, scale-up imediato (até dobrar as réplicas a cada 15s), estabilização de scale-down de 60s.
- `k8s/<app>-hpa-b.yaml` — política B "conservadora": alvo 80% de CPU, scale-up de no máximo +1 réplica/min com janela de 120s, scale-down com janela de 300s.
- `k8s/<app>-vpa-auto.yaml` — VPA `updateMode: Auto` com `minAllowed` 50m/64Mi e `maxAllowed` 1 CPU/1Gi.
- `k8s/<app>-vpa-off.yaml` — VPA `updateMode: Off` (apenas recomendação, sem recriar pods).

Para o `memory-bound`, o `scaleTargetRef`/`targetRef` aponta para `kind: StatefulSet` (as demais usam `kind: Deployment`).

**Regras de uso:** uma política por app por experimento (duas HPAs sobre o mesmo alvo conflitam); HPA de CPU e VPA nunca ativos simultaneamente no mesmo alvo (os dois controlariam o mesmo recurso). Os VPAs em modo `Off` podem ficar aplicados o tempo todo: não interferem e acumulam histórico para o recommender.

## 4. Backup do estado da 5.1

Antes de qualquer mudança, o estado completo do namespace `poi` foi exportado para a pasta `~/backup-5.1` da VM (os arquivos não fazem parte deste repositório). Se for preciso voltar ao estado da atividade 5.1, basta rodar na VM: `kubectl apply -f ~/backup-5.1/poi-completo.yaml`.

## 5. Gerador de carga

k6 instalado na VM a partir do binário oficial (v2.4.0). Scripts de coleta e orquestração em `scripts/`:

- `cpu-bound/load-test/autoscaling.js` — `POST /api/pow` (`{"data": ..., "difficulty": 5}`);
- `io-bound/load-test/autoscaling.js` — 80% `GET /{code}` (resolve + hit no Postgres), 20% `POST /api/links`;
- `memory-bound/load-test/autoscaling.js` — mix de consultas pontuais, histórico, paginação e varreduras (`stats`/`ranking`/`search`);
- `collect.sh` — amostra réplicas prontas, CPU (milicores) e memória (Mi) da app a cada 15s, em CSV;
- `run-test.sh <app> <rótulo> [args k6]` — orquestra um experimento: liga o coletor, roda o k6, mantém a coleta por mais 90s após a carga (para registrar o scale-down) e salva tudo em `results/`.

**Observação operacional:** o SSH da VM derruba sessões sem tráfego; os testes devem ser disparados com `nohup`/`tmux` na própria VM para sobreviverem a quedas de conexão.

**Limitação metodológica:** cluster de nó único — o gerador de carga (k6 na própria VM) e as réplicas disputam os mesmos 4 vCPUs. Sob carga alta o nó satura (ex.: 8 réplicas × ~600m excedem a capacidade), o que limita o ganho real de vazão do scale-out e deve ser considerado na análise.
