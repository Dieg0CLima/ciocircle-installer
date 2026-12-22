# shellcheck shell=bash
# Validadores FECHADOS de entrada. Valor recusado = mensagem so com o NOME do campo, nunca o valor.
# Tudo com [[ =~ ]] sobre o valor INTEIRO (nunca grep por linha) e em LC_ALL=C.
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Lista de TLDs reservados: a MESMA de tlds-reservados.txt (teste de igualdade e de sha256) e do web.
TLDS_RESERVADOS=(localhost local internal lan invalid)

input_recusa() { erro "entrada invalida: $1"; return 1; }

# HUB_HOST: DNS com ponto, rotulos de 1..63 [a-z0-9-] sem hifen nas pontas, TLD so de letras (>= 2) e nao reservado.
input_hub_host() {
  local h=${1-} rotulo tld reservado
  local -a rotulos
  [[ -n $h ]] || { input_recusa HUB_HOST; return 1; }
  (( ${#h} <= 253 )) || { input_recusa HUB_HOST; return 1; }
  [[ $h =~ ^[a-z0-9.-]+$ ]] || { input_recusa HUB_HOST; return 1; }
  [[ $h != .* && $h != *. && $h != *..* ]] || { input_recusa HUB_HOST; return 1; }
  IFS=. read -r -a rotulos <<<"$h"
  (( ${#rotulos[@]} >= 2 )) || { input_recusa HUB_HOST; return 1; }
  for rotulo in "${rotulos[@]}"; do
    [[ $rotulo =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || { input_recusa HUB_HOST; return 1; }
  done
  tld=${rotulos[${#rotulos[@]}-1]}
  [[ $tld =~ ^[a-z]{2,}$ ]] || { input_recusa HUB_HOST; return 1; }
  for reservado in "${TLDS_RESERVADOS[@]}"; do
    [[ $tld != "$reservado" ]] || { input_recusa HUB_HOST; return 1; }
  done
  return 0
}

# NAMESPACE do GHCR e usuario da conta de maquina.
input_nome_ghcr() {
  [[ ${1-} =~ ^[a-z0-9][a-z0-9-]{0,38}$ ]] || { input_recusa "${2:-NOME}"; return 1; }
}

input_digest() {
  [[ ${1-} =~ ^sha256:[0-9a-f]{64}$ ]] || { input_recusa "${2:-DIGEST}"; return 1; }
}

input_sha40() {
  [[ ${1-} =~ ^[0-9a-f]{40}$ ]] || { input_recusa "${2:-SHA}"; return 1; }
}

# Valor de anotacao do cosign (tag): sem espaco, aspas, barra, ponto e virgula, controle ou nao-ASCII.
input_anotacao() {
  [[ ${1-} =~ ^[A-Za-z0-9._-]{1,64}$ ]] || { input_recusa "${2:-ANOTACAO}"; return 1; }
}

# Caminho absoluto simples (sem espaco, sem "..", sem caractere de controle).
input_caminho() {
  local c=${1-}
  [[ $c =~ ^/[A-Za-z0-9._/-]+$ ]] || { input_recusa "${2:-CAMINHO}"; return 1; }
  [[ $c != *..* ]] || { input_recusa "${2:-CAMINHO}"; return 1; }
}

# Le UM valor de uma linha de arquivo: recusa NUL, CR, BOM, mais de uma linha e vazio. Resultado em INPUT_VALOR.
input_arquivo_valor() {
  local f=${1-} primeiro
  INPUT_VALOR=
  [[ -f $f ]] || { input_recusa "${2:-ARQUIVO}"; return 1; }
  # le o MESMO arquivo duas vezes, so para leitura (nenhuma escrita): SC2094 e falso positivo aqui
  # shellcheck disable=SC2094
  tr -d '\000' <"$f" | cmp -s - "$f" || { input_recusa "${2:-ARQUIVO}"; return 1; }
  if grep -q $'\r' "$f"; then input_recusa "${2:-ARQUIVO}"; return 1; fi
  primeiro="$(head -c3 "$f" | od -An -tx1 | tr -d ' \n')"
  [[ $primeiro != efbbbf ]] || { input_recusa "${2:-ARQUIVO}"; return 1; }
  [[ $(grep -c "" "$f") -le 1 ]] || { input_recusa "${2:-ARQUIVO}"; return 1; }
  IFS= read -r INPUT_VALOR <"$f" || [[ -n $INPUT_VALOR ]] || { input_recusa "${2:-ARQUIVO}"; return 1; }
  [[ -n $INPUT_VALOR ]] || { input_recusa "${2:-ARQUIVO}"; return 1; }
}

# Variaveis HERDADAS do ambiente passam pelo MESMO padrao (nao pulam a validacao).
input_validar_ambiente() {
  input_hub_host "${HUB_HOST:-}" || return 1
  input_nome_ghcr "${GHCR_NAMESPACE:-}" NAMESPACE || return 1
  input_nome_ghcr "${GHCR_USUARIO:-}" USUARIO || return 1
}
