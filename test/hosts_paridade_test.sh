#!/usr/bin/env bash
# Paridade de HUB_HOST com o web (S-4, L-C-4): a MESMA tabela de hosts bons/ruins (test/fixtures/hosts.tsv) e usada nos dois lados.
# Regra do web: base https://<rotulos>.<tld>/api/v1 com rotulo [a-z0-9]([a-z0-9-]{0,61}[a-z0-9])? e TLD [a-z]{2,} nao reservado.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
# shellcheck source=lib/input.sh
source "$RAIZ/lib/input.sh"

while IFS=$'\t' read -r host esperado; do
  [[ $host == host ]] && continue
  if input_hub_host "$host" 2>/dev/null; then real=ok; else real=no; fi
  assert_eq "$esperado" "$real" "paridade para '$host'"
done <"$RAIZ/test/fixtures/hosts.tsv"

rotulo63="$(printf 'a%.0s' $(seq 63))"; rotulo64="${rotulo63}a"
input_hub_host "$rotulo63.exemplo.com" 2>/dev/null; assert_eq 0 $? "rotulo de 63 caracteres passa"
input_hub_host "$rotulo64.exemplo.com" 2>/dev/null; assert_eq 1 $? "rotulo de 64 caracteres recusa"
h253="$(printf 'a.%.0s' $(seq 125))com"
assert_eq 253 "${#h253}" "host de controle com 253 caracteres"
input_hub_host "$h253" 2>/dev/null; assert_eq 0 $? "253 caracteres passa"
input_hub_host "${h253}m" 2>/dev/null; assert_eq 1 $? "254 caracteres recusa"

resumo
