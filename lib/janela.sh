# shellcheck shell=bash
# Fatia F1: a JANELA de credencial. Ordem fixa: login -> verificar-release -> pull por digest -> logout -> conferencia dos RepoDigests.
# Tudo como o usuario da aplicacao (nunca root). O token so existe na memoria desta execucao: lido no terminal, entregue ao cliente SO pela entrada
# padrao (pipe de printf), nunca em argv, ambiente, arquivo, here-string ou log. A credencial fica num diretorio NOVO e temporario, que e apagado
# em qualquer saida (fim, erro, INT, TERM, HUP); SIGKILL deixa resto, e o proximo uso o RECUSA. Nenhuma parte do ensaio real foi executada (so stubs).
_JAN_AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/entradas.sh
source "$_JAN_AQUI/entradas.sh"

JAN_BASE='' JAN_DIR='' JAN_BIN='' JAN_FILHO='' JAN_LOGADO=0 JAN_FECHADA=0 JAN_ENV=() JAN_CMD=()

# janela_ambiente_limpo : JAN_ENV = "-u NOME" para DOCKER_*, COMPOSE_* e os ganchos de teste (nenhum chega ao cliente do registro). So builtins.
janela_ambiente_limpo() {
  local nome
  JAN_ENV=()
  for nome in $(compgen -A export); do
    case $nome in DOCKER_*|COMPOSE_*|INSTALADOR_*|TRUST_ENTRADA|TRUST_SAIDA) JAN_ENV+=(-u "$nome") ;; esac  # limpa tambem INSTALADOR_TESTE e os ganchos
  done
  return 0
}

# jcmd CONFIG ARGS... : monta JAN_CMD, o comando EXTERNO do cliente docker da janela (env + exec: o pid em segundo plano e o do proprio cliente).
# Ambiente limpo, PATH so com o proprio cliente (sem ajudantes de credencial), sempre --config explicito e --context default.
jcmd() {
  local cfg=${1-}
  shift
  JAN_CMD=(env "${JAN_ENV[@]}" PATH="$JAN_BIN" "$JAN_BIN/docker" --config "$cfg" --context default "$@")
}
# jdocker CONFIG ARGS... : A UNICA porta para o cliente docker da janela (primeiro plano)
jdocker() { jcmd "$@"; "${JAN_CMD[@]}"; }

# janela_rodar [-m] COMANDO... : roda em segundo plano e espera; um sinal para o script interrompe o wait e o trap age NA HORA (o filho morre).
# Com -m a saida do COMANDO e descartada (o redirecionamento e so do comando, nunca do shell: a mensagem do trap precisa do stderr de verdade).
janela_rodar() {
  local mudo=0 rc
  if [[ ${1-} == -m ]]; then mudo=1; shift; fi
  if (( mudo == 1 )); then "$@" >/dev/null 2>&1 & else "$@" & fi
  JAN_FILHO=$!
  wait "$JAN_FILHO"
  rc=$?
  JAN_FILHO=''
  return "$rc"
}

# janela_restos BASE MEU : 0 se NAO ha resto de janela anterior em BASE; senao 1 (a mensagem manda REVOGAR o token; so nomes, nunca conteudo).
# O config.json PADRAO do cliente (home/.docker/config.json) so passa por LISTA BRANCA: ausente, ou (sem espacos nem quebras) igual a {} ou {"currentContext":"default"};
# qualquer outra coisa (JSON invalido, chave desconhecida, escape, chave em outra linha, link, diretorio) e resto: o run do cosign leria esse arquivo.
janela_restos() {
  local base=${1-} meu=${2-} f n c achou=0
  local -a nomes=()
  shopt -s nullglob dotglob
  for f in "$base"/*; do
    [[ $f != "$meu" ]] || continue
    n=${f##*/}
    if [[ $n == janela.* ]]; then
      nomes+=("$n"); achou=1
    elif [[ $n == config.json ]]; then
      c=x
      if [[ -f $f && ! -L $f ]]; then c="$(<"$f")" || c=x; fi
      if [[ $c != '{}' && $c != '{"currentContext":"default"}' ]]; then nomes+=("$n"); achou=1; fi
    fi
  done
  shopt -u nullglob dotglob
  if (( achou == 1 )); then
    erro "resto de uma janela anterior em home/.docker (${nomes[*]}): REVOGUE o token no GitHub agora (a credencial pode estar em disco) e so depois apague esse item; nada foi feito"
    return 1
  fi
  return 0
}

# janela_remover_dir : B-FV-3. Remove SO o config.json e depois o diretorio (rmdir: com qualquer arquivo a mais, FALHA e nao apaga nada alem do esperado).
janela_remover_dir() {
  local d=$JAN_DIR f extra=0
  [[ -n $d ]] || return 0
  [[ -e $d || -L $d ]] || return 0
  if [[ $d != /* || $d == *..* || $d == *//* || $d == */ || -L $d || ! -d $d || -z $JAN_BASE || ${d%/*} != "$JAN_BASE" || ! ${d##*/} =~ ^janela\.[A-Za-z0-9]{6}$ ]]; then
    erro 'ERRO ALTO: o diretorio da credencial nao confere com o esperado; NADA foi apagado; REVOGUE o token no GitHub'; return 1
  fi
  [[ $(stat -c '%u' -- "$d") == "$UID" ]] || { erro 'ERRO ALTO: o diretorio da credencial nao e do usuario; NADA foi apagado; REVOGUE o token no GitHub'; return 1; }
  shopt -s nullglob dotglob
  for f in "$d"/*; do [[ ${f##*/} == config.json ]] || extra=1; done
  shopt -u nullglob dotglob
  rm -f -- "$d/config.json" || { erro 'ERRO ALTO: nao consegui apagar a credencial; REVOGUE o token no GitHub'; return 1; }
  rmdir -- "$d" 2>/dev/null || { erro "ERRO ALTO: o diretorio da credencial nao esta vazio$( ((extra)) && printf ' (arquivo inesperado)'); so a credencial foi apagada; REVOGUE o token no GitHub"; return 1; }
  JAN_DIR=''
}

janela_remover_bin() {
  [[ -n $JAN_BIN ]] || return 0
  rm -f -- "$JAN_BIN/docker" 2>/dev/null
  rmdir -- "$JAN_BIN" 2>/dev/null
  JAN_BIN=''
}

# janela_esquecer : o token some da memoria (em TODO caminho de saida)
janela_esquecer() { JAN_TOK=''; unset JAN_TOK; }

# janela_arvore PID : lista o processo e todos os descendentes (filhos primeiro). janela_matar SINAL : envia o sinal a JAN_ARVORE (lida antes, por isso o neto orfao tambem cai)
janela_arvore() {
  local c
  for c in $(pgrep -P "$1" 2>/dev/null); do janela_arvore "$c"; done
  printf '%s\n' "$1"
}
janela_matar() {
  local p
  for p in $JAN_ARVORE; do kill "${1:--TERM}" "$p" 2>/dev/null; done
  return 0
}

# janela_fechar : encerra o filho em andamento, faz o logout e apaga a credencial. Idempotente. Falha de logout ou de remocao = ERRO ALTO (retorno 1).
janela_fechar() {
  local rc=0 i
  janela_esquecer
  (( JAN_FECHADA == 0 )) || return 0
  JAN_FECHADA=1
  if [[ -n $JAN_FILHO ]]; then
    JAN_ARVORE="$(janela_arvore "$JAN_FILHO")"   # a arvore e lida ANTES do TERM: o pai morre e os netos viram orfaos
    janela_matar -TERM
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do kill -0 "$JAN_FILHO" 2>/dev/null || break; sleep 0.1; done
    janela_matar -KILL
    wait "$JAN_FILHO" 2>/dev/null
    JAN_FILHO=''
  fi
  if (( JAN_LOGADO == 1 )); then
    jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 || { erro 'ERRO ALTO: o logout falhou; REVOGUE o token no GitHub'; rc=1; }
    JAN_LOGADO=0
  fi
  janela_remover_dir || rc=1
  return "$rc"
}

janela_limpar() {
  local rc=0
  janela_fechar || rc=1
  janela_remover_bin
  return "$rc"
}

# shellcheck disable=SC2317  # chamada pelo trap
janela_sinal() {
  janela_limpar
  erro 'interrompido: a janela foi fechada'
  exit $((128 + $1))
}

# janela_token_ler : JAN_TOK (variavel de shell, nunca exportada). TTY real; gancho de teste so com arquivo e so em teste.
janela_token_ler() {
  umask 077
  JAN_TOK=''
  recusa_xtrace || return 2
  if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_TOKEN_ARQ-} ]]; then
    input_arquivo_valor "$INSTALADOR_TOKEN_ARQ" TOKEN || return 2  # gancho so com INSTALADOR_TESTE=1 (guarda acima)
    JAN_TOK=$INPUT_VALOR
    INPUT_VALOR=''
  else
    if [[ ! -t 0 || -f /dev/stderr ]]; then erro 'a janela precisa de um terminal para ler o token (nao use pipe, redirecionamento nem arquivo)'; return 2; fi
    printf 'token do registro (nao aparece na tela): ' >&2
    IFS= read -rs -t 600 JAN_TOK || { printf '\n' >&2; erro 'token nao informado'; return 2; }
    printf '\n' >&2
  fi
  [[ $JAN_TOK =~ ^[A-Za-z0-9_-]{20,255}$ ]] || { erro 'token em formato invalido (nada foi ecoado)'; return 2; }
}

# servidor_janela OPCOES... : o fluxo todo. Retornos: 0 ok; 2 entrada invalida/recusa; 1 falha da janela.
servidor_janela() {
  local rc=0 slot ref digest d linha achou info real_docker home_real srv_home
  local -a refs=()
  set +e
  [[ $EUID != 0 ]] || { erro 'rode como o usuario ciocircle, nunca como root'; return 2; }
  ENT_AQUI=$_JAN_AQUI/..
  ENT_AQUI="$(cd "$ENT_AQUI" && pwd -P)"
  entradas_ler "$@" || return $?
  entradas_slots "$ENT_PERFIL"
  # o run do cosign usa o config padrao de $HOME/.docker: a lista branca confere <srv>/home/.docker, entao HOME (resolvido) TEM de ser <srv>/home
  home_real="$(cd -P -- "${HOME-}" 2>/dev/null && pwd -P)" || home_real=''
  srv_home="$(cd -P -- "$ENT_SRV/home" 2>/dev/null && pwd -P)" || srv_home=''
  [[ -n $home_real && $home_real == "$srv_home" ]] || { erro 'o HOME deste usuario nao e a pasta home do servidor: o cliente docker leria OUTRO config padrao; rode como o usuario ciocircle'; return 2; }
  JAN_BASE=$ENT_SRV/home/.docker
  [[ -d $JAN_BASE && ! -L $JAN_BASE ]] || { erro 'home/.docker do servidor ausente (rode o preparar)'; return 2; }
  info="$(stat -c '%u %a' -- "$JAN_BASE")" || return 2
  [[ $info == "$UID 700" ]] || { erro 'home/.docker deve ser do usuario com modo 0700'; return 2; }
  [[ -d $ENT_SRV/saida && ! -L $ENT_SRV/saida ]] || { erro 'a pasta saida do servidor ausente (rode o preparar)'; return 2; }
  [[ ! -e $ENT_SAIDA && ! -L $ENT_SAIDA ]] || { erro 'a saida ja existe: use um nome novo'; return 2; }
  trust_ler "$ENT_TRUST" || { erro 'a ancora de confianca do servidor esta ausente ou fora do padrao (dono root, modo ate 0644)'; return 2; }
  real_docker="$(command -v docker 2>/dev/null)" && [[ $real_docker == /* ]] || { erro 'docker nao encontrado'; return 2; }
  janela_ambiente_limpo
  # leitura do token ANTES de criar qualquer coisa em disco: sem token, nada e escrito
  janela_token_ler || { rc=$?; janela_esquecer; return "$rc"; }
  JAN_BIN="$(mktemp -d)" || { janela_esquecer; return 1; }
  ln -s -- "$real_docker" "$JAN_BIN/docker" || { janela_esquecer; janela_remover_bin; return 1; }
  trap 'janela_sinal 2' INT
  trap 'janela_sinal 15' TERM
  trap 'janela_sinal 1' HUP
  trap 'janela_sinal 3' QUIT
  trap 'janela_sinal 13' PIPE
  trap 'janela_limpar' EXIT
  JAN_DIR="$(mktemp -d "$JAN_BASE/janela.XXXXXX")" || { janela_esquecer; return 1; }
  if ! janela_restos "$JAN_BASE" "$JAN_DIR"; then janela_limpar; return 2; fi

  # 1. login (so pela entrada padrao); a saida do cliente e descartada (nunca ecoa o que recebeu)
  JAN_LOGADO=1
  printf '%s' "$JAN_TOK" | jdocker "$JAN_DIR" login ghcr.io -u "$ENT_CONTA" --password-stdin >/dev/null 2>&1 &
  JAN_FILHO=$!
  wait "$JAN_FILHO"; rc=$?
  JAN_FILHO=''
  janela_esquecer
  if (( rc != 0 )); then janela_limpar; erro 'o login no registro falhou (confira a conta e o token); a janela foi fechada'; return 1; fi
  # a credencial tem de estar NESTE diretorio (nenhum ajudante de credenciais, nenhum chaveiro)
  if [[ ! -f $JAN_DIR/config.json || -L $JAN_DIR/config.json ]] || ! grep -q '"auth"' "$JAN_DIR/config.json" || grep -Eq '"(credsStore|credHelpers)"' "$JAN_DIR/config.json"; then
    janela_limpar; erro 'a credencial nao ficou so no diretorio da janela (ajudante de credenciais?); a janela foi fechada; REVOGUE o token no GitHub'; return 1
  fi

  # 2. verificar-release (o proprio nucleo, so com o diretorio da janela montado)
  mkdir -m 700 -- "$ENT_SAIDA" 2>/dev/null || { janela_limpar; erro 'nao consegui criar a saida (use um nome novo)'; return 1; }
  janela_rodar env -u INSTALADOR_TESTE -u TRUST_ENTRADA -u INSTALADOR_TOKEN_ARQ "$ENT_AQUI/bin/verificar-release" \
    --repo "$ENT_REPO" --tag "$ENT_TAG" --perfil "$ENT_PERFIL" --namespace "$ENT_NS" --docker-config "$JAN_DIR" --saida "$ENT_SAIDA" --trust-env "$ENT_TRUST"
  rc=$?
  if (( rc != 0 )); then janela_limpar; erro 'a verificacao da release falhou; a janela foi fechada; nada foi baixado'; return 1; fi
  verificado_parse "$ENT_SAIDA/verificado.env" || { janela_limpar; return 1; }

  # 3. pull por digest, so o que o verificado.env trouxe
  for slot in "${ENT_SLOTS[@]}"; do
    [[ -n ${VER[$slot]+x} ]] || { janela_limpar; erro "verificado.env sem $slot"; return 1; }
    verify_slot_info "$slot" || { janela_limpar; return 1; }
    digest=${VER[$slot]}
    ref="ghcr.io/$ENT_NS/$SLOT_PACOTE@$digest"
    jcmd "$JAN_DIR" pull "$ref"
    janela_rodar -m "${JAN_CMD[@]}"
    rc=$?
    if (( rc != 0 )); then janela_limpar; erro "o download de $SLOT_PACOTE falhou; a janela foi fechada; rode de novo com uma saida nova"; return 1; fi
    refs+=("$ref")
  done

  # 4. logout e remocao ANTES de qualquer outra conferencia
  janela_fechar || { janela_remover_bin; return 1; }

  # 5. RepoDigests: igualdade exata de uma linha (sem credencial; config so do diretorio de apoio)
  for ref in "${refs[@]}"; do
    d="$(jdocker "$JAN_BIN" image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$ref" 2>/dev/null)" || d=''
    achou=0
    while IFS= read -r linha; do [[ $linha == "$ref" ]] && achou=1; done <<<"$d"
    (( achou == 1 )) || { janela_remover_bin; erro 'a imagem baixada nao confere com o digest verificado'; return 1; }
  done
  janela_remover_bin
  printf 'ok: janela fechada; %d imagem(ns) baixada(s) por digest e conferida(s)\n' "${#refs[@]}"
  return 0
}
