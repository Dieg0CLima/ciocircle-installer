#!/usr/bin/env bash
# shellcheck shell=bash

# lib/ancora.sh e a ANCORA de confianca e a digitacao do operador (E2): carregada por lib/verify.sh e por lib/preparar.sh.
# So funcoes da ancora; NAO contem git, docker, cosign nem ssh-keygen (o root do preparar nao carrega o verify.sh, M-E2-1).
_ANCORA_AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
[[ $(type -t erro) == function ]] || source "$_ANCORA_AQUI/common.sh"

# ---- ancora de confianca (fora do repositorio): trust.env guardado ou confirmacao DIGITADA ----
# trust_ler ARQUIVO : TRUST_FP e TRUST_PUB_SHA; 1 se ausente/incompleto.
# A ancora de confianca pertence a ROOT (padrao) e tem modo <= 0644; link, outro dono ou modo maior = RECUSA. O dono/modo/tipo sao conferidos no
# MESMO descritor que e lido (sem troca por link entre a checagem e a leitura). Gancho de teste: INSTALADOR_UID_ANCORA, so com INSTALADOR_TESTE=1.
trust_uid_ancora() {
  if [[ ${INSTALADOR_TESTE-} == 1 && ${INSTALADOR_UID_ANCORA-} =~ ^[0-9]+$ ]]; then printf '%s' "$INSTALADOR_UID_ANCORA"; else printf '0'; fi
}
trust_ler() {
  local f=${1-} linha info rc=0
  TRUST_FP=
  TRUST_PUB_SHA=
  TRUST_ESTADO=ausente   # ausente | recusada (existe mas dono/modo/link/conteudo errado) | ok
  [[ -e $f || -L $f ]] || return 1
  TRUST_ESTADO=recusada
  [[ -f $f && ! -L $f ]] || return 1
  exec 6<"$f" || return 1
  info="$(stat -L -c '%u %a' /proc/self/fd/6 2>/dev/null)" || { exec 6<&-; return 1; }
  if [[ ${info%% *} != "$(trust_uid_ancora)" ]] || (( (8#${info#* } & ~8#644) != 0 )); then exec 6<&-; return 1; fi
  while IFS= read -r linha <&6 || [[ -n $linha ]]; do
    case $linha in
      TRUST_SIGNER_FP=*) TRUST_FP=${linha#TRUST_SIGNER_FP=}; [[ $TRUST_FP =~ ^SHA256:[A-Za-z0-9+/]{43}$ ]] || rc=1 ;;
      TRUST_COSIGN_PUB_SHA256=*) TRUST_PUB_SHA=${linha#TRUST_COSIGN_PUB_SHA256=}; [[ $TRUST_PUB_SHA =~ ^[0-9a-f]{64}$ ]] || rc=1 ;;
      ''|\#*) ;;
      *) rc=1 ;;
    esac
    (( rc == 0 )) || break
  done
  exec 6<&-
  (( rc == 0 )) && [[ -n $TRUST_FP && -n $TRUST_PUB_SHA ]] || return 1
  # shellcheck disable=SC2034  # lido por quem chama (trust_conferir, preparar)
  TRUST_ESTADO=ok
}

# trust_abrir_entrada : abre o TERMINAL (leitura no descritor 9, escrita no 8); sem terminal = recusa.
# O prompt e os avisos da confirmacao vao SEMPRE para o terminal (nunca para o stderr, que o install.sh captura e so mostra no fim).
# Os ganchos TRUST_ENTRADA/TRUST_SAIDA so existem para teste e so valem com INSTALADOR_TESTE=1.
trust_abrir_entrada() {
  local fonte=/dev/tty saida=/dev/tty
  if [[ ${INSTALADOR_TESTE-} == 1 && -n ${TRUST_ENTRADA-} ]]; then fonte=$TRUST_ENTRADA; saida=${TRUST_SAIDA:-/dev/null}; fi
  if ! { : <"$fonte"; } 2>/dev/null || ! { : >>"$saida"; } 2>/dev/null; then
    erro 'sem terminal para confirmar a ancora de confianca'
    return 1
  fi
  exec 9<"$fonte" || return 1
  exec 8>>"$saida" || { exec 9<&-; return 1; }
}

# trust_dizer TEXTO... : mensagem para o operador, no terminal (descritor 8)
trust_dizer() { printf '%s\n' "$*" >&8; }

# trust_digitado ROTULO ESPERADO : o operador digita o valor COMPLETO (o valor esperado NUNCA e mostrado); "sim" ou parcial nao passa.
trust_digitado() {
  local digitado
  printf 'Digite o valor COMPLETO de %s (vindo do canal do PO): ' "$1" >&8
  IFS= read -r -u 9 digitado || { erro 'confirmacao ausente'; return 1; }
  [[ $digitado == "$2" ]] || { erro "confirmacao de $1 diferente"; return 1; }
}

# trust_gravar ARQUIVO FP PUB_SHA : grava a ANCORA (trust.env, root 0644, atomico). NAO e chamada pelo verificar (ele nunca grava a ancora);
# e chamada SO pelo 'install.sh preparar' (root, com os valores digitados do PO); coberta tambem por teste direto.
trust_gravar() {
  local arquivo=${1-} dir tmp
  # a ancora e de root, modo 0644: so o 'install.sh preparar' (root) a grava
  [[ "$EUID" == "$(trust_uid_ancora)" ]] || { erro 'gravar a ancora de confianca exige o dono dela (root): rode so este passo como root'; return 1; }
  [[ ! -L $arquivo && ( ! -e $arquivo || -f $arquivo ) ]] || { erro 'destino da ancora e link ou nao e arquivo comum: recusado'; return 1; }
  dir="$(dirname "$arquivo")"
  tmp="$(umask 077; mktemp "$dir/.trust.XXXXXX")" || return 1
  printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\n' "$2" "$3" >"$tmp"
  chmod 644 "$tmp"
  mv -T -n -- "$tmp" "$arquivo"
  # mv -n nao sobrescreve: se o destino surgiu no meio, o temporario continua la; recusa (nunca troca uma ancora que apareceu)
  [[ ! -e $tmp ]] || { rm -f -- "$tmp"; erro 'o destino da ancora surgiu durante a gravacao: nao foi sobrescrito'; return 1; }
}
