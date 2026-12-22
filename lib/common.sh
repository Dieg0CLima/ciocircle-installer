# shellcheck shell=bash
# Funcoes comuns do instalador. Sem eval, sem xtrace, sem rede, sem segredo na saida.
# Ninguem aqui imprime o ambiente nem valor de segredo: so NOMES de campo e resultados.
export LC_ALL=C

erro() { printf 'erro: %s\n' "$*" >&2; }
aviso() { printf 'aviso: %s\n' "$*" >&2; }

# Raiz do instalador (pasta que contem lib/, bin/, trust/).
raiz_do_instalador() {
  local aqui
  aqui="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  printf '%s\n' "$aqui"
}
