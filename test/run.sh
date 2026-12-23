#!/usr/bin/env bash
# Roda os testes (bash puro, sem rede) e soma. Uso: test/run.sh [--mutantes]
# Sem argumento: todos MENOS os mutantes. Com --mutantes: SO os 63 mutantes (mutantes_test.sh).
set -uo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
total=0 falhas=0 asserts=0
for t in "$AQUI"/*_test.sh; do
  if [[ ${1-} == --mutantes ]]; then [[ $t == */mutantes_test.sh || $t == */mutantes_e_test.sh || $t == */mutantes_e2_test.sh ]] || continue; else [[ $t != */mutantes_test.sh && $t != */mutantes_e_test.sh && $t != */mutantes_e2_test.sh ]] || continue; fi
  saida="$(bash "$t" 2>&1)"; rc=$?
  total=$((total + 1))
  printf '%s\n' "$saida"
  if [[ $saida =~ ([0-9]+)\ asserções ]]; then asserts=$((asserts + BASH_REMATCH[1])); fi
  if (( rc != 0 )); then falhas=$((falhas + 1)); fi
done
printf 'TOTAL: %d arquivos de teste, %d asserções, %d arquivos com falha\n' "$total" "$asserts" "$falhas"
(( falhas == 0 ))
