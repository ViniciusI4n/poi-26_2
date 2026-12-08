# Resultados dos experimentos

Rodamos 12 experimentos em 05/12/2026: cada uma das três aplicações passou pelo mesmo perfil de carga de 10 minutos (rampa de subida, carga baixa, média, alta e rampa de descida) sob quatro configurações diferentes de provisionamento: HPA com a política A (alvo de 50% de CPU, escala rápido), HPA com a política B (alvo de 80%, escala no máximo 1 réplica por minuto), VPA em modo Off (só recomenda) e VPA em modo Auto (recria os pods com os requests recomendados).

Sobre os arquivos desta pasta:

- `*-metrics.csv`: réplicas prontas, CPU total (milicores) e memória total (Mi) da aplicação, amostradas a cada 15s durante o teste;
- `*-k6.json`: resumo exportado pelo k6 (vazão, percentis de latência, falhas);
- `*-vpa-*.csv`: nos testes de VPA, os requests reais de cada pod e a recomendação corrente, a cada 30s;
- `graficos/`: os quatro gráficos gerados por `scripts/graficos.py` a partir desses dados.

## Números principais

| Experimento | Vazão (req/s) | p95 (ms) | Falhas | Réplicas máx. |
|---|---|---|---|---|
| cpu-bound HPA A | 5,6 | 10.298 | 0,03% | 8 |
| cpu-bound HPA B | 5,5 | 10.544 | 0% | 8 |
| cpu-bound VPA Off | 2,6 | 24.404 | 0% | 2 |
| cpu-bound VPA Auto | 4,7 | 17.310 | 0% | 2 |
| io-bound HPA A | 314,3 | 454 | 0% | 8 |
| io-bound HPA B | 251,4 | 546 | 0% | 4 |
| io-bound VPA Off | 221,5 | 595 | 0% | 2 |
| io-bound VPA Auto | 220,8 | 639 | 0% | 2 |
| memory-bound HPA A | 8.904,5 | 11 | 0% | 7 |
| memory-bound HPA B | 8.894,9 | 7 | 0% | 5 |
| memory-bound VPA Off | 6.566,6 | 2 | 0,11% | 1 |
| memory-bound VPA Auto | 8.884,7 | 3 | 0% | 2 |

## O que observamos

No HPA, a diferença entre as duas políticas apareceu exatamente onde esperávamos: velocidade. A política A dobrou as réplicas a cada 15 segundos e chegou ao teto em menos de um minuto de carga; a B subiu degrau por degrau e levou uns 6 a 7 minutos para alcançar capacidade parecida. No io-bound isso valeu 25% a mais de vazão para a A. O preço da agressividade também apareceu: no memory-bound a política A ficou oscilando entre 6 e 7 réplicas durante o platô de carga, enquanto a B, com janelas de estabilização longas, ficou parada. Na descida, a A devolveu réplicas depois de 60 segundos e a B segurou as réplicas ociosas por 5 minutos. O HPA funcionou no StatefulSet do memory-bound do mesmo jeito que nos Deployments, só mudando o kind do scaleTargetRef.

No VPA, o recommender percebeu o perfil de cada aplicação: terminou recomendando 1000m de CPU para a cpu-bound (bateu no teto que configuramos), 350m para a io-bound e 587m para a memory-bound, sendo que as três estavam configuradas com 250m. No modo Auto deu para ver o mecanismo inteiro em ação: o updater expulsou um pod da cpu-bound no meio da carga e ele voltou com request de 977m. A atualização é gradual (um pod por vez), então nem todo pod termina o teste com o valor novo. O custo disso é o reinício: dá para ver no gráfico de memória do io-bound o vale no início do teste Auto, que é o pod sendo recriado. Como havia 2 réplicas, nenhuma requisição falhou.

Comparando os dois mecanismos, o HPA levou a melhor nas duas aplicações em que o trabalho se divide entre requisições: na cpu-bound a vazão dobrou e o p95 caiu pela metade em relação ao VPA, e na io-bound mais réplicas significaram mais conexões atacando o banco, coisa que CPU extra não resolve. Já o memory-bound contou outra história: com 2 réplicas ele já atendia tudo que o gerador mandava, e com 5 a 7 réplicas a latência piorou, porque as réplicas extras só disputavam a CPU do nó (que é único e ainda roda o k6). Ou seja, escalar além do necessário custou desempenho.

Vale registrar as limitações: o cluster tem um nó só, então o gerador de carga compete por CPU com as próprias aplicações, e cada cenário rodou uma única vez, sem repetições para média.
