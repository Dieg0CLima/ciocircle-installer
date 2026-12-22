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

# recusa_xtrace : o rastro (xtrace) imprimiria os valores dos segredos. "set +x" interno nao basta (o rastro ja ligado imprime as linhas
# anteriores e BASH_XTRACEFD/SHELLOPTS o redirecionam), entao RECUSA: $- com x, SHELLOPTS com xtrace ou BASH_XTRACEFD definida (mesmo vazia).
recusa_xtrace() {
  if [[ $- == *x* || ${SHELLOPTS-} == *xtrace* || -n ${BASH_XTRACEFD+x} ]]; then
    erro 'rastro (xtrace) ligado: recusado, ele imprimiria valores de segredos (tire bash -x, SHELLOPTS=xtrace e BASH_XTRACEFD)'
    return 2
  fi
  return 0
}

# aviso_teste_servidor : preflight e segredos avisam EM VOZ ALTA quando INSTALADOR_TESTE existe no ambiente (com =1 os ganchos de teste relaxam a
# conferencia de dono, modo e diretorios pais; num servidor real isso nunca deve existir)
aviso_teste_servidor() {
  [[ -n ${INSTALADOR_TESTE+x} ]] || return 0
  {
    printf '\n##################################################\n'
    printf '# ATENCAO: variavel de TESTE (INSTALADOR_TESTE) definida no ambiente\n'
    printf '# com valor 1 os ganchos de teste RELAXAM a conferencia de dono, modo e diretorios pais; NAO deveria existir em um servidor real\n'
    printf '##################################################\n'
  } >&2
}
