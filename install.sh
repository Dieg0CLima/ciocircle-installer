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

# >>> ambiente do preparar (funcao PURA: R-9). Monta a lista BRANCA do processo reexecutado: UID REAL, valor de INSTALADOR_TESTE, TERM de entrada e,
# depois, os ganchos declarados (so valem com INSTALADOR_TESTE=1 e uid real diferente de 0). Imprime uma NAME=VALUE por linha.
preparar_lista_branca() {
  local uid=${1-} teste=${2-} term=${3-} h
  shift 3
  printf '%s\n' 'PATH=/usr/sbin:/usr/bin:/sbin:/bin' 'LANG=C' 'LC_ALL=C' 'HOME=/root'
  if [[ $term =~ ^[A-Za-z0-9._+-]{1,40}$ ]]; then printf 'TERM=%s\n' "$term"; else printf '%s\n' 'TERM=dumb'; fi
  if [[ $teste == 1 && $uid != 0 ]]; then for h in "$@"; do if [[ $h == INSTALADOR_* ]]; then printf '%s\n' "$h"; fi; done; fi
  return 0
}
# preparar_ganchos : as variaveis INSTALADOR_* do ambiente atual (NOME=VALOR), menos a marca; so builtins
preparar_ganchos() {
  local n
  local -a nomes
  PREP_HOOKS=()
  mapfile -t nomes < <(compgen -A export)
  for n in "${nomes[@]}"; do
    [[ $n == INSTALADOR_* && $n != INSTALADOR_REEXEC ]] || continue
    local -n ref=$n
    PREP_HOOKS+=("$n=$ref")
    unset -n ref
  done
}
# preparar_confere_clone AQUI : M-E2P-1. Roda ANTES de qualquer source (o root nunca carrega codigo que outro usuario pode ter alterado): SO builtins e
# /usr/bin/stat absoluto. (a) AQUI resolvido (cd -P / pwd -P) nao pode estar sob /srv/ciocircle; (b) install.sh, lib/common.sh, lib/ancora.sh,
# lib/preparar.sh e TODAS as pastas pais ate / com dono 0 e sem escrita de grupo/outros; falha do stat = recusa. A conferencia completa (todos os lib/*.sh)
# continua em prep_clone_ok, depois. Ganchos de teste so com INSTALADOR_TESTE=1 e uid real != 0 (cada um na mesma linha da guarda).
preparar_confere_clone() {
  local raiz f d info uid modo ate=/ raizuid=0 srv=/srv/ciocircle ok=0
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && ${INSTALADOR_UID_RAIZ-} =~ ^[0-9]+$ ]] && raizuid=$INSTALADOR_UID_RAIZ
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PAIS_ATE-} ]] && ate=$INSTALADOR_PAIS_ATE
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_SRV-} ]] && srv=$INSTALADOR_PREFIXO_SRV
  raiz="$(builtin cd -P -- "${1-}" 2>/dev/null && builtin pwd -P)" || { builtin printf '%s\n' 'erro: clone: diretorio do install.sh ilegivel' >&2; return 1; }
  PREPARAR_RAIZ=$raiz  # S-E2P-5: o ramo carrega e usa SO este caminho RESOLVIDO (nao o $AQUI com componentes de link): sem janela entre a conferencia e o source
  if [[ $raiz == "$srv" || $raiz == "$srv"/* ]]; then
    builtin printf '%s\n' "erro: o preparar nao roda de dentro de $srv: o root nunca executa codigo de uma pasta que o usuario da aplicacao pode alterar (use o clone do root)" >&2
    return 1
  fi
  for f in "$raiz/install.sh" "$raiz/lib/common.sh" "$raiz/lib/ancora.sh" "$raiz/lib/preparar.sh"; do
    if [[ -L $f ]]; then builtin printf '%s\n' "erro: clone: $f e um link: recusado (o root so carrega arquivos comuns do proprio clone)" >&2; ok=1; continue; fi
    info="$(/usr/bin/stat -c '%u %a' -- "$f" 2>/dev/null)" || { builtin printf '%s\n' "erro: clone: $f ilegivel" >&2; ok=1; continue; }
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$raizuid" ]] || (( (8#$modo & 8#022) != 0 )); then builtin printf '%s\n' "erro: clone: $f precisa ser do root e nao gravavel por grupo/outros" >&2; ok=1; fi
  done
  d=$raiz/lib
  info="$(/usr/bin/stat -c '%u %a' -- "$d" 2>/dev/null)" || { builtin printf '%s\n' "erro: clone: $d ilegivel" >&2; ok=1; }
  if [[ -n $info ]]; then
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$raizuid" ]] || (( (8#$modo & 8#022) != 0 )); then builtin printf '%s\n' "erro: clone: o diretorio $d precisa ser do root e nao gravavel por grupo/outros" >&2; ok=1; fi
  fi
  d=$raiz
  while :; do
    info="$(/usr/bin/stat -c '%u %a' -- "$d" 2>/dev/null)" || { builtin printf '%s\n' "erro: clone: $d ilegivel" >&2; ok=1; break; }
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$raizuid" ]] || (( (8#$modo & 8#022) != 0 )); then builtin printf '%s\n' "erro: clone: o diretorio $d precisa ser do root e nao gravavel por grupo/outros" >&2; ok=1; fi
    [[ $d == "$ate" || $d == / ]] && break
    d="${d%/*}"; [[ -n $d ]] || d=/
  done
  return "$ok"
}
# <<< ambiente do preparar

[[ ${1-} == base ]] && set -- preparar base "${@:2}"   # base e o preparar em modo base: mesma conferencia do clone, mesma trava, mesmo ambiente em lista branca
if [[ ${1-} == preparar ]]; then
  [[ $- == *p* ]] || { builtin printf '%s\n' 'erro: o preparar so roda no modo privilegiado do bash e pelo caminho ABSOLUTO: env -i /bin/bash -p /caminho/install.sh preparar (ver README)' >&2; builtin exit 2; }
  PATH=/usr/sbin:/usr/bin:/sbin:/bin
  if [[ ${INSTALADOR_REEXEC-} != 1 || ${2-} != --reexecutado ]]; then
    [[ ${BASH_SOURCE[0]} == /* ]] || { builtin printf '%s\n' 'erro: rode o preparar pelo caminho ABSOLUTO do install.sh (ver README)' >&2; builtin exit 2; }
    shift
    [[ ${1-} != --reexecutado ]] || shift
    preparar_ganchos
    mapfile -t PREP_LISTA < <(preparar_lista_branca "$UID" "${INSTALADOR_TESTE-}" "${TERM-}" "${PREP_HOOKS[@]}")
    builtin exec /usr/bin/env -i "${PREP_LISTA[@]}" INSTALADOR_REEXEC=1 /bin/bash -p "${BASH_SOURCE[0]}" preparar --reexecutado "$@"
  fi
  # 2a passada: o ambiente tem de ser EXATAMENTE a lista branca (nomes e VALORES) e nao pode haver funcao exportada; so as variaveis que o proprio
  # bash cria (PWD, SHLVL, OLDPWD, _) sao toleradas.
  preparar_ganchos
  PREP_ESPERADO="$(preparar_lista_branca "$UID" "${INSTALADOR_TESTE-}" "${TERM-}" "${PREP_HOOKS[@]}"; builtin printf '%s\n' INSTALADOR_REEXEC=1)"
  PREP_ATUAL="$(/usr/bin/env | /usr/bin/grep -Ev '^(PWD|SHLVL|OLDPWD|_)=')"
  if [[ -n $(declare -Fx) || "$(builtin printf '%s\n' "$PREP_ESPERADO" | /usr/bin/sort)" != "$(builtin printf '%s\n' "$PREP_ATUAL" | /usr/bin/sort)" ]]; then
    builtin printf '%s\n' 'erro: ambiente do preparar fora da lista branca ou funcao exportada presente: abra um shell limpo e use env -i /bin/bash -p /caminho/install.sh preparar (ver README)' >&2
    builtin exit 2
  fi
  set -euo pipefail
  umask 077
  AQUI="${BASH_SOURCE[0]%/*}"
  preparar_confere_clone "$AQUI" || builtin exit 1
  # shellcheck source=lib/preparar.sh
  source "$PREPARAR_RAIZ/lib/preparar.sh"
  shift 2
  servidor_preparar "$PREPARAR_RAIZ" "$@"
  builtin exit $?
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
     bash install.sh certificado emitir --host H [--perfil hml|prod] [--acme-teste=pebble|staging]   |   certificado renovar   (como ciocircle, grupo docker)
     bash install.sh preparar   (como root, UMA vez; ver README: env -i /bin/bash -p /caminho/install.sh preparar)
     bash install.sh verificar --tag vN.N.N --perfil hml|prod --namespace NS --docker-config DIR --saida DIR
                               [--repo DIR] [--trust-env ARQ]
     bash install.sh entradas  --tag vN.N.N --perfil hml|prod --namespace NS --conta CONTA --saida DIR   (so confere; nao grava nada)
     bash install.sh janela    --tag vN.N.N --perfil hml|prod --namespace NS --conta CONTA --saida DIR   (como ciocircle, num terminal)
  preflight  confere o servidor (SO leitura: usuario, sistema, ferramentas, portas, diretorio de segredos); nao escreve nada
  preparar   cria o usuario ciocircle, as pastas e a ancora de confianca (root, uma vez, digitando os valores do PO)
  certificado emite o certificado TLS (certbot standalone na 80, --dry-run antes, conta sem e-mail) e renova por webroot com deploy-hook; --acme-teste so em hml
  segredos   cria os arquivos de segredo que FALTAM (nunca sobrescreve) como o usuario da aplicacao; 0600 em diretorio 0700
  verificar  confere a tag assinada, os digests e as assinaturas das imagens; grava verificado.env em --saida (diretorio NOVO, 0700)
  entradas   confere as entradas da instalacao (tag, perfil, namespace, conta, saida); nao le o token e nao escreve
  janela     abre a janela de credencial: login (token digitado), verificacao da release, download por digest e logout; apaga a credencial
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
  certificado)
    shift
    # shellcheck source=lib/certificado.sh
    source "$AQUI/lib/certificado.sh"
    servidor_certificado "$@"
    exit $?
    ;;
  entradas|janela)
    shift
    # shellcheck source=lib/janela.sh
    source "$AQUI/lib/janela.sh"
    if [[ $SUBCOMANDO == entradas ]]; then ENT_AQUI=$AQUI servidor_entradas "$@"; else servidor_janela "$@"; fi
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
  if [[ $1 == --* ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi
  case $1 in
    --tag) tag=${2-}; shift 2 ;;
    --perfil) perfil=${2-}; shift 2 ;;
    --repo) repo=${2-}; shift 2 ;;
    --namespace) ns=${2-}; shift 2 ;;
    --docker-config) cfg=${2-}; shift 2 ;;
    --saida) saida=${2-}; shift 2 ;;
    --trust-env) trustenv=${2-}; shift 2 ;;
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
