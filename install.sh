#!/usr/bin/env bash
# Instalador do CIOCIRCLE Hub. Nesta fatia: SO o subcomando "verificar" (verifica a release; nao instala nada).
# POSIX (nao use eval, nao ha curl|sh): as 4 linhas abaixo rodam em qualquer sh e recusam tudo que nao for bash.
if [ -z "${BASH_VERSION:-}" ]; then
  echo 'erro: este instalador exige o bash: rode "bash install.sh verificar ..." (nao use sh)' >&2
  exit 2
fi
# Rastro ligado imprimiria segredos: recusa ANTES de qualquer leitura (o "set +x" interno nao basta). Repetido na entrada de segredos/preflight.
if [[ $- == *x* || ${SHELLOPTS-} == *xtrace* || -n ${BASH_XTRACEFD+x} ]]; then
  echo 'erro: rastro (xtrace) ligado: recusado, ele imprimiria valores de segredos (tire bash -x, SHELLOPTS=xtrace e BASH_XTRACEFD)' >&2
  exit 2
fi
set -euo pipefail
umask 077

# Acha lib/ e bin/ pelo PROPRIO caminho do script (nunca pelo PATH). Lido por pipe ou fora do clone = recusa.
ORIGEM="${BASH_SOURCE[0]:-}"
if [[ -z $ORIGEM || ! -f $ORIGEM ]]; then
  echo 'erro: rode o install.sh a partir do clone do repositorio (nao por pipe)' >&2
  exit 2
fi
AQUI="$(cd "$(dirname "$ORIGEM")" && pwd -P)"
if [[ ! -f $AQUI/lib/verify.sh || ! -x $AQUI/bin/verificar-release ]]; then
  echo 'erro: lib/ ou bin/ nao encontrados ao lado do install.sh' >&2
  exit 2
fi
# shellcheck source=lib/verify.sh
source "$AQUI/lib/verify.sh"

uso() {
  cat <<'USO'
uso: bash install.sh preflight [--perfil hml|prod] [--usuario-app NOME] [--segredos-dir DIR]
     bash install.sh segredos  [--perfil hml|prod] [--usuario-app NOME] [--segredos-dir DIR]
     bash install.sh verificar --tag vN.N.N --perfil hml|prod --namespace NS --docker-config DIR --saida DIR
                               [--repo DIR] [--trust-env ARQ]
  preflight  confere o servidor (SO leitura: usuario, sistema, ferramentas, portas, diretorio de segredos); nao escreve nada
  segredos   cria os arquivos de segredo que FALTAM (nunca sobrescreve) como o usuario da aplicacao; 0600 em diretorio 0700
  verificar  confere a tag assinada, os digests e as assinaturas das imagens; grava verificado.env em --saida (diretorio NOVO, 0700)
  ajuda      mostra esta mensagem
Clone o repositorio NA TAG de release e rode a partir dele (git fetch --tags antes; clone raso nao vale).
USO
}

SUBCOMANDO="${1-}"
case $SUBCOMANDO in
  ajuda|--ajuda) uso; exit 0 ;;
  verificar) shift ;;
  preflight|segredos)
    shift
    # shellcheck source=lib/preflight.sh
    source "$AQUI/lib/preflight.sh"
    # shellcheck source=lib/segredos.sh
    source "$AQUI/lib/segredos.sh"
    if [[ $SUBCOMANDO == preflight ]]; then servidor_preflight "$@"; else servidor_segredos "$@"; fi
    exit $?
    ;;
  *) erro "subcomando desconhecido ou ausente (use: verificar | ajuda)"; uso >&2; exit 2 ;;
esac

TRUST_PADRAO=/etc/ciocircle/trust.env
trustenv=$TRUST_PADRAO
ERRF="$(mktemp)"
declare -A VISTAS=()
bloco_atencao() { # TITULO LINHA...
  printf '\n##################################################\n' >&2
  printf '# ATENCAO: %s\n' "$1" >&2
  shift
  local l
  for l in "$@"; do printf '#   %s\n' "$l" >&2; done
  printf '##################################################\n' >&2
}
aviso_teste() {
  if [[ -n ${INSTALADOR_TESTE+x} ]]; then
    bloco_atencao 'variavel de TESTE definida no ambiente' 'ela e ignorada nesta execucao, mas NAO deveria existir em um servidor real'
  fi
}
# finalizar roda por 'trap ... EXIT' (chamada indireta): o shellcheck a ve como inalcancavel
# shellcheck disable=SC2317
finalizar() {
  local linha nome
  local -a nomes=()
  if [[ -f $ERRF ]]; then
    while IFS= read -r linha || [[ -n $linha ]]; do
      if [[ $linha =~ ^aviso:\ TAG-IGNORADA\ ([^[:space:]]+)$ ]]; then
        nome=${BASH_REMATCH[1]}
        verify_tag_regex "$nome" 2>/dev/null || continue
        [[ -z ${VISTAS[$nome]+x} ]] || continue
        VISTAS[$nome]=1
        nomes+=("$nome")
      fi
    done <"$ERRF"
  fi
  if (( ${#nomes[@]} > 0 )); then bloco_atencao 'tag(s) IGNORADA(S) por nao verificarem (confira o clone: git fetch --tags)' "${nomes[@]}"; fi
  aviso_teste
  aviso_trust
  rm -f -- "$ERRF"
}

aviso_trust() {
  if [[ ${trustenv-} != "$TRUST_PADRAO" ]]; then
    bloco_atencao 'o arquivo de confianca (--trust-env) DIFERE do padrao' 'a ancora de confianca nao e a do servidor: so use isto se o PO mandou'
  fi
}
trap finalizar EXIT
aviso_teste

tag='' perfil='' repo=$AQUI ns='' cfg='' saida=''
while (( $# > 0 )); do
  # opcao com valor e o valor ausente: mensagem clara (nao "unbound variable")
  if [[ $1 == --* && $1 != --gravar-trust ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi
  case $1 in
    --tag) tag=${2-}; shift 2 ;;
    --perfil) perfil=${2-}; shift 2 ;;
    --repo) repo=${2-}; shift 2 ;;
    --namespace) ns=${2-}; shift 2 ;;
    --docker-config) cfg=${2-}; shift 2 ;;
    --saida) saida=${2-}; shift 2 ;;
    --trust-env) trustenv=${2-}; shift 2 ;;
    --gravar-trust) erro 'a ancora e gravada pelo root com o fingerprint e o sha256 do cosign.pub fornecidos pelo PO (install.sh preparar); o verificar nunca grava a ancora'; exit 2 ;;
    *) erro "argumento desconhecido: $1"; exit 2 ;;
  esac
done

# aviso do arquivo de confianca (so diferente do padrao), ANTES das validacoes e de novo no fim
aviso_trust

# --- ENTRADAS: tudo validado ANTES de git, cosign ou qualquer arquivo (o valor recusado nunca e ecoado) ---
rc=0
verify_tag_regex "$tag" || rc=$?
(( rc == 0 )) || exit "$rc"
case $perfil in hml|prod) ;; *) erro 'perfil invalido (use hml ou prod)'; exit 2 ;; esac
input_nome_ghcr "$ns" NAMESPACE || exit 2
input_caminho "$cfg" DOCKER_CONFIG || exit 2
input_caminho "$saida" SAIDA || exit 2
input_caminho "$repo" REPO || exit 2
input_caminho "$trustenv" TRUST_ENV || exit 2

# O nucleo roda SEM as variaveis de teste (mesmo que estejam definidas, vazias ou "0").
rc=0
args=(--repo "$repo" --tag "$tag" --perfil "$perfil" --namespace "$ns" --docker-config "$cfg" --saida "$saida" --trust-env "$trustenv")
env -u INSTALADOR_TESTE -u TRUST_ENTRADA "$AQUI/bin/verificar-release" "${args[@]}" 2>"$ERRF" || rc=$?
cat "$ERRF" >&2
exit "$rc"
