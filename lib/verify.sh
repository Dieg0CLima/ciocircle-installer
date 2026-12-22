# shellcheck shell=bash
# Nucleo de verificacao da release (fatia C). Cadeia: tag assinada -> .digests da TAG -> imagens assinadas por digest.
# Falhou qualquer elo = recusa (falha fechada). Nada aqui faz login, pull, rede ou escreve credencial.
# shellcheck source=lib/input.sh
source "$(dirname "${BASH_SOURCE[0]}")/input.sh"

# Tag de release: vN.N.N, sem zero a esquerda, ate 9 digitos por campo. A serie de ensaio NUNCA casa.
VERIFY_TAG_RE='^v(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$'
VERIFY_ENSAIO_RE='^v0\.0\.0-ensaio'
# cosign v2.4.1 por digest (o mesmo dos workflows).
# Unico principal aceito em allowed_signers (a ancora de verdade e o fingerprint do trust.env; o principal e coerencia).
PRINCIPAL_ESPERADO=ciocircle-release
COSIGN_IMAGEM_PADRAO='ghcr.io/sigstore/cosign/cosign@sha256:b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31'

# verify_tag_regex TAG : 0 = release; 1 = fora do padrao; 2 = tag de ensaio (mensagem propria).
verify_tag_regex() {
  local tag=${1-}
  if [[ $tag =~ $VERIFY_ENSAIO_RE ]]; then
    erro 'tag de ensaio: nao instalavel'
    return 2
  fi
  [[ $tag =~ $VERIFY_TAG_RE ]] || { erro 'tag fora do padrao vN.N.N'; return 1; }
  return 0
}

# verify_slot_info SLOT : define SLOT_AMBIENTE SLOT_COMPONENTE SLOT_PACOTE SLOT_SHAKEY (tabela unica das anotacoes).
verify_slot_info() {
  # shellcheck disable=SC2034  # variaveis lidas pelos chamadores (SLOT_*)
  case ${1-} in
    API_DIGEST) SLOT_AMBIENTE=release SLOT_COMPONENTE=api SLOT_PACOTE=ciocircle-api SLOT_SHAKEY=API_SHA ;;
    WEB_DIGEST) SLOT_AMBIENTE=release SLOT_COMPONENTE=web SLOT_PACOTE=ciocircle-web SLOT_SHAKEY=WEB_SHA ;;
    WEB_HML_DIGEST) SLOT_AMBIENTE=homologacao SLOT_COMPONENTE=web-hml SLOT_PACOTE=ciocircle-web-hml SLOT_SHAKEY=WEB_SHA ;;
    *) erro 'slot desconhecido'; return 1 ;;
  esac
}

# docker_limpeza_env : DOCKER_LIMPAR = "-u NOME" para TODA variavel DOCKER_* do ambiente (HOST, CONTEXT, CONFIG, TLS_*, CERT_PATH, API_VERSION...).
# O nome e validado ANTES de virar argumento; nome estranho recusa. O diretorio de credenciais de leitura entra so pelo -v do --docker-config.
docker_limpeza_env() {
  local tmp kv nome
  local -a kvs
  DOCKER_LIMPAR=()
  tmp="$(mktemp)" || return 1
  if ! env -0 >"$tmp"; then rm -f -- "$tmp"; erro 'falha ao ler o ambiente'; return 1; fi
  mapfile -d '' -t kvs <"$tmp"
  rm -f -- "$tmp"
  for kv in "${kvs[@]}"; do
    nome=${kv%%=*}
    [[ $nome == DOCKER_* ]] || continue
    [[ $nome =~ ^DOCKER_[A-Z0-9_]+$ ]] || { erro "variavel DOCKER_* com nome invalido: $(printf '%q' "$nome") (so o nome e citado)"; return 1; }
    DOCKER_LIMPAR+=(-u "$nome")
  done
}

# verify_slot SLOT DIGEST SHA TAG COSIGN_PUB DOCKER_CONFIG NAMESPACE [IMAGEM_COSIGN]
# Chama o cosign como CONTEINER por digest. Esta funcao NAO aplica a regex de release da tag (a prova real do ensaio a chama direto).
verify_slot() {
  local slot=${1-} digest=${2-} sha=${3-} tag=${4-} pub=${5-} cfg=${6-} ns=${7-} img=${8:-$COSIGN_IMAGEM_PADRAO}
  verify_slot_info "$slot" || return 1
  input_digest "$digest" DIGEST || return 1
  input_sha40 "$sha" SHA || return 1
  input_anotacao "$tag" TAG || return 1
  input_nome_ghcr "$ns" NAMESPACE || return 1
  input_caminho "$pub" COSIGN_PUB || return 1
  input_caminho "$cfg" DOCKER_CONFIG || return 1
  [[ $img =~ @sha256:[0-9a-f]{64}$ ]] || { erro 'imagem do cosign sem digest'; return 1; }
  docker_limpeza_env || return 1
  env "${DOCKER_LIMPAR[@]}" docker --context default run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64 --tmpfs /tmp \
    -v "$cfg:/root/.docker:ro" -v "$pub:/cosign.pub:ro" "$img" \
    verify --key /cosign.pub --insecure-ignore-tlog=true \
    -a "ambiente=$SLOT_AMBIENTE" -a "componente=$SLOT_COMPONENTE" -a "tag=$tag" -a "sha=$sha" \
    "ghcr.io/$ns/$SLOT_PACOTE@$digest" >/dev/null 2>&1 || { erro "falha ao verificar o slot $slot"; return 1; }
}

# digests_parse ARQUIVO : parser FECHADO; resultado em DIG (arrays associativos). 5 chaves, sem repeticao, sem CR/BOM/NUL.
digests_parse() {
  local f=${1-} linha chave valor primeiro
  declare -gA DIG=()
  [[ -f $f ]] || { erro 'arquivo de digests ausente'; return 1; }
  # le o MESMO arquivo duas vezes, so para leitura (nenhuma escrita): SC2094 e falso positivo aqui
  # shellcheck disable=SC2094
  tr -d '\000' <"$f" | cmp -s - "$f" || { erro 'digests com NUL'; return 1; }
  if grep -q $'\r' "$f"; then erro 'digests com CR'; return 1; fi
  primeiro="$(head -c3 "$f" | od -An -tx1 | tr -d ' \n')"
  [[ $primeiro != efbbbf ]] || { erro 'digests com BOM'; return 1; }
  while IFS= read -r linha || [[ -n $linha ]]; do
    if [[ -z $linha || $linha == \#* ]]; then continue; fi
    [[ $linha =~ ^([A-Z_]+)=(.*)$ ]] || { erro 'linha invalida em digests'; return 1; }
    chave=${BASH_REMATCH[1]}
    valor=${BASH_REMATCH[2]}
    case $chave in
      API_SHA|WEB_SHA) input_sha40 "$valor" "$chave" || return 1 ;;
      API_DIGEST|WEB_DIGEST|WEB_HML_DIGEST) input_digest "$valor" "$chave" || return 1 ;;
      *) erro "chave desconhecida em digests: $chave"; return 1 ;;
    esac
    [[ -z ${DIG[$chave]+x} ]] || { erro "chave repetida em digests: $chave"; return 1; }
    DIG[$chave]=$valor
  done <"$f"
}

# revogados_ler ARQUIVO : imprime os digests (um por linha); linha invalida = recusa.
revogados_ler() {
  local linha
  [[ -f ${1-} ]] || return 0
  while IFS= read -r linha || [[ -n $linha ]]; do
    if [[ -z $linha || $linha == \#* ]]; then continue; fi
    input_digest "$linha" REVOGADO || return 1
    printf '%s\n' "$linha"
  done <"$1"
}

# objeto_da_tag REPO TAG CAMINHO : conteudo do arquivo NO COMMIT DA TAG (nunca da arvore de trabalho).
objeto_da_tag() {
  git -C "$1" show "refs/tags/$2^{commit}:$3"
}

# verify_git_tag REPO TAG ALLOWED_SIGNERS : tag ANOTADA, cabecalho "tag <nome>" igual a pedida (anti replay), assinatura SSH valida.
# Resultado: VERIFY_FP (fingerprint real da saida) e VERIFY_PRINCIPAL.
verify_git_tag() {
  local repo=${1-} tag=${2-} signers=${3-} tipo saida
  local -a nomes
  VERIFY_FP=
  VERIFY_PRINCIPAL=
  tipo="$(git -C "$repo" cat-file -t "refs/tags/$tag" 2>/dev/null)" || { erro 'tag inexistente'; return 1; }
  [[ $tipo == tag ]] || { erro 'a tag nao e anotada'; return 1; }
  mapfile -t nomes < <(git -C "$repo" cat-file tag "refs/tags/$tag" | sed -n '/^$/q;s/^tag //p')
  [[ ${#nomes[@]} -eq 1 && ${nomes[0]} == "$tag" ]] || { erro 'cabecalho tag difere da tag pedida'; return 1; }
  saida="$(git -C "$repo" -c gpg.format=ssh -c "gpg.ssh.allowedSignersFile=$signers" verify-tag "refs/tags/$tag" 2>&1)" || { erro 'assinatura da tag invalida'; return 1; }
  [[ $saida =~ for\ ([A-Za-z0-9._-]+)\ with\ [A-Z0-9-]+\ key\ (SHA256:[A-Za-z0-9+/]{43}) ]] || { erro 'saida do verify-tag sem fingerprint'; return 1; }
  VERIFY_PRINCIPAL=${BASH_REMATCH[1]}
  VERIFY_FP=${BASH_REMATCH[2]}
  if [[ -z $VERIFY_PRINCIPAL || $VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" ]]; then
    VERIFY_FP=
    erro 'principal da assinatura diferente do esperado'
    return 1
  fi
}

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

# trust_conferir TRUST_ENV FP PUB_SHA : guardado igual = ok; ausente ou diferente = confirmacao digitada do valor novo.
trust_conferir_i() {
  local arquivo=${1-} fp=${2-} pubsha=${3-} motivo
  if trust_ler "$arquivo"; then
    if [[ $fp == "$TRUST_FP" && $pubsha == "$TRUST_PUB_SHA" ]]; then TRUST_GUARDADA=1; return 0; fi
    motivo='a chave de assinatura ou a chave do cosign mudou: exige confirmacao digitada'
  else
    if [[ ${TRUST_ESTADO-} == recusada ]]; then motivo='a ancora (trust.env) existe mas foi RECUSADA (dono, modo ou link errados): exige confirmacao digitada'; else motivo='a ancora (trust.env) nao esta guardada: o root a grava com install.sh preparar; ate la, a primeira instalacao exige confirmacao digitada'; fi
  fi
  trust_abrir_entrada || { erro "$motivo"; return 1; }
  trust_dizer "ATENCAO: $motivo"
  if ! trust_ler "$arquivo" || [[ $fp != "$TRUST_FP" ]]; then trust_digitado 'fingerprint da chave de tags' "$fp" || return 1; fi
  if ! trust_ler "$arquivo" || [[ $pubsha != "$TRUST_PUB_SHA" ]]; then trust_digitado 'sha256 do cosign.pub' "$pubsha" || return 1; fi
  return 0
}

# trust_conferir : wrapper UNICO (L-D4): fecha os descritores 8 e 9 da confirmacao em TODOS os caminhos de retorno (guardado igual, sem terminal,
# falha parcial da abertura, erro de digitacao, sucesso). Nenhum filho (git, docker do cosign) herda o terminal.
trust_conferir() {
  local rc=0
  # shellcheck disable=SC2034  # lida por bin/verificar-release (mesmo shell)
  TRUST_GUARDADA=0
  trust_conferir_i "$@" || rc=$?
  exec 8>&- 9<&-
  return "$rc"
}

# trust_gravar ARQUIVO FP PUB_SHA : grava a ANCORA (trust.env, root 0644, atomico). NAO e chamada pelo verificar (ele nunca grava a ancora);
# existe para o 'install.sh preparar' da fatia E2 (root, com os valores digitados do PO) e hoje so e coberta por teste direto (a E v2 nao a chama em nenhum fluxo).
trust_gravar() {
  local arquivo=${1-} dir tmp
  # a ancora e de root, modo 0644: --gravar-trust e o UNICO passo do instalador que exige uid 0
  [[ "$(id -u)" == "$(trust_uid_ancora)" ]] || { erro 'gravar a ancora de confianca exige o dono dela (root): rode so este passo como root'; return 1; }
  [[ ! -L $arquivo && ( ! -e $arquivo || -f $arquivo ) ]] || { erro 'destino da ancora e link ou nao e arquivo comum: recusado'; return 1; }
  dir="$(dirname "$arquivo")"
  tmp="$(umask 077; mktemp "$dir/.trust.XXXXXX")" || return 1
  printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\n' "$2" "$3" >"$tmp"
  chmod 644 "$tmp"
  mv -T -- "$tmp" "$arquivo"
}

# ---- ultima versao: maior tag que casa a regex de release (ensaio e fora do padrao ignorados) ----
# tags_de_release REPO : "maj min pat tag" ordenado numericamente (maior primeiro). Erro do git ou do sort = erro (nunca lista vazia calada).
tags_de_release() {
  local tag todas linhas=
  todas="$(git -C "${1-}" tag -l)" || { erro 'falha ao listar as tags'; return 1; }
  while IFS= read -r tag; do
    [[ -n $tag ]] || continue
    if verify_tag_regex "$tag" 2>/dev/null && [[ $tag =~ $VERIFY_TAG_RE ]]; then
      linhas+="${BASH_REMATCH[1]} ${BASH_REMATCH[2]} ${BASH_REMATCH[3]} $tag"$'\n'
    fi
  done <<<"$todas"
  [[ -z $linhas ]] && return 0
  sort -k1,1nr -k2,2nr -k3,3nr <<<"$linhas" || { erro 'falha ao ordenar as tags'; return 1; }
}

# ---- resultado verificado (contrato com a fatia D): tudo-ou-nada, 0600, sem seguir link ----
# verificado_gravar DIR CHAVE=VALOR... : so e chamado DEPOIS de todos os slots. Temporario com nome fixo e noclobber (recusa link
# simbolico plantado), modo 0600 explicito mesmo com umask frouxa, rename atomico (mv -T nao segue link no destino).
verificado_gravar() {
  local dir=${1-} tmp par
  shift
  [[ -d $dir && ! -L $dir ]] || { erro 'diretorio de saida invalido'; return 1; }
  [[ $(stat -c '%a %u' "$dir") == "700 $(id -u)" ]] || { erro 'diretorio de saida deve ser 0700 e do dono'; return 1; }
  tmp="$dir/.verificado.tmp"
  # resultado ou temporario ANTERIOR no diretorio: recusa (nunca sobrescreve em silencio)
  if [[ -e $tmp || -L $tmp || -e $dir/verificado.env || -L $dir/verificado.env ]]; then erro 'ja existe verificado.env ou residuo na saida: use um diretorio novo'; return 1; fi
  if ! ( set -C; umask 077; : >"$tmp" ) 2>/dev/null; then erro 'nao foi possivel criar o temporario (existe?)'; return 1; fi
  chmod 600 "$tmp"
  for par in "$@"; do printf '%s\n' "$par" >>"$tmp" || { rm -f -- "$tmp"; return 1; }; done
  mv -T -- "$tmp" "$dir/verificado.env" || { rm -f -- "$tmp"; return 1; }
}

# verificado_parse ARQUIVO : o mesmo parser fechado (a fatia D o reaplica); aceita TAG e as 5 chaves.
verificado_parse() {
  local f=${1-} linha chave valor
  declare -gA VER=()
  [[ -f $f && ! -L $f ]] || { erro 'verificado.env invalido'; return 1; }
  [[ $(stat -c '%a' "$f") == 600 ]] || { erro 'verificado.env com modo diferente de 0600'; return 1; }
  while IFS= read -r linha || [[ -n $linha ]]; do
    [[ $linha =~ ^([A-Z_]+)=([^\"\'\ ]+)$ ]] || { erro 'linha invalida em verificado.env'; return 1; }
    chave=${BASH_REMATCH[1]}
    valor=${BASH_REMATCH[2]}
    case $chave in
      TAG) input_anotacao "$valor" TAG || return 1 ;;
      API_SHA|WEB_SHA) input_sha40 "$valor" "$chave" || return 1 ;;
      API_DIGEST|WEB_DIGEST|WEB_HML_DIGEST) input_digest "$valor" "$chave" || return 1 ;;
      *) erro 'chave desconhecida em verificado.env'; return 1 ;;
    esac
    [[ -z ${VER[$chave]+x} ]] || { erro 'chave repetida em verificado.env'; return 1; }
    VER[$chave]=$valor
  done <"$f"
}

# revogados_de_objeto REPO TAG : digests revogados NO OBJETO DA TAG, um por linha, em REVOGADOS_LIDOS (array).
# Arquivo ausente na tag ou linha invalida = ERRO (nunca lista truncada): o erro e capturado em variavel, nao em substituicao de processo.
revogados_de_objeto() {
  local conteudo saida tmpr
  conteudo="$(objeto_da_tag "${1-}" "${2-}" releases/revogados.txt 2>/dev/null && printf x)" || { erro "tag ${2-} sem releases/revogados.txt"; return 1; }
  conteudo=${conteudo%x}
  tmpr="$(mktemp)" || return 1
  printf '%s' "$conteudo" >"$tmpr"
  if ! saida="$(revogados_ler "$tmpr")"; then rm -f -- "$tmpr"; erro "revogados.txt da tag ${2-} com linha invalida"; return 1; fi
  rm -f -- "$tmpr"
  REVOGADOS_LIDOS=()
  [[ -z $saida ]] || mapfile -t REVOGADOS_LIDOS <<<"$saida"
}

# revogados_efetivos REPO TAG FP_ACEITO : REVOGADOS = os da tag pedida (OBRIGATORIO: ausente ou invalido recusa) + os da MAIOR tag real
# que passa no verify-tag COMPLETO (cabecalho incluso, mesma chave aceita). Tag que falha nao contribui, nao bloqueia e e RELATADA;
# mas uma tag que VERIFICA e tem revogados.txt ausente/invalido recusa (nao ha lista truncada).
revogados_efetivos() {
  local repo=${1-} tag=${2-} fp=${3-} tmp cand tags
  REVOGADOS=()
  revogados_de_objeto "$repo" "$tag" || return 1
  REVOGADOS+=("${REVOGADOS_LIDOS[@]}")
  tags="$(tags_de_release "$repo")" || return 1
  tmp="$(mktemp -d)" || return 1
  while read -r _ _ _ cand; do
    [[ -n $cand ]] || continue
    if objeto_da_tag "$repo" "$cand" trust/allowed_signers >"$tmp/sigs" 2>/dev/null \
       && verify_git_tag "$repo" "$cand" "$tmp/sigs" 2>/dev/null && [[ $VERIFY_FP == "$fp" ]]; then
      revogados_de_objeto "$repo" "$cand" || { rm -rf -- "$tmp"; return 1; }
      REVOGADOS+=("${REVOGADOS_LIDOS[@]}")
      break
    fi
    # so imprime o NOME depois de validado pela regex de release (linha fixa que o install.sh repete no fim)
    if [[ $cand =~ $VERIFY_TAG_RE ]]; then aviso "TAG-IGNORADA $cand"; fi
  done <<<"$tags"
  rm -rf -- "$tmp"
}
