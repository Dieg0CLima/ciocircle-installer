# shellcheck shell=bash
# SEGREDOS: cria os arquivos que FALTAM, como o usuario da aplicacao (dono do diretorio = quem executa), 0600 em diretorio 0700.
# Conjunto acoplado (api.env, db.env, garage.env, web.env): tudo ausente = gera; tudo completo = confere sem imprimir; mistura = RECUSA sem tocar.
# Nunca sobrescreve, nunca regenera, nunca imprime valor, tamanho ou prefixo. Valor nunca em argv (printf interno) e nunca exportado.
# shellcheck source=lib/preflight.sh
source "$(dirname "${BASH_SOURCE[0]}")/preflight.sh"

# seg_gen_hex BYTES : GEN = 2*BYTES hex; openssl que falha ou devolve outro formato NUNCA vira valor
seg_gen_hex() {
  local v
  v="$(openssl rand -hex "$1" 2>/dev/null)" || return 1
  [[ $v =~ ^[0-9a-f]{$(($1 * 2))}$ ]] || return 1
  GEN=$v
}
seg_gen_b64u() {
  local v t
  for t in 1 2 3 4 5 6 7 8; do
    v="$(set -o pipefail; openssl rand -base64 32 2>/dev/null | tr '+/' '-_' | tr -d '=\n')" || return 1
    [[ $v =~ ^[A-Za-z0-9_-]{43}$ ]] || return 1
    # as politicas da API recusam valores com certas palavras (probabilidade ~1e-6): regera
    if ! [[ ${v,,} =~ $SEG_PALAVRAS_RECUSADAS ]]; then GEN=$v; return 0; fi
  done
  return 1
}

# seg_gerar_valores : preenche SEG_NOVO[arquivo|CHAVE] em MEMORIA (nada em disco); retorna 1 se qualquer geracao falhar ou houver repeticao
seg_gerar_valores() {
  local linha k dbpass
  declare -gA SEG_NOVO=()
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"
    case $T_TIPO in
      hex64) seg_gen_hex 32 || return 1 ;;
      hex128) seg_gen_hex 64 || return 1 ;;
      b64u43) seg_gen_b64u || return 1 ;;
      kid) seg_gen_hex 4 || return 1; GEN="hub-$GEN" ;;
      *) continue ;;
    esac
    SEG_NOVO["$T_ARQ|$T_CHAVE"]=$GEN
  done
  dbpass=${SEG_NOVO['db.env|APP_DB_PASSWORD']}
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"
    case $T_TIPO in
      url:*) SEG_NOVO["$T_ARQ|$T_CHAVE"]="$(seg_modelo_url "${T_TIPO#url:}" "$dbpass")" ;;
      ssr) SEG_NOVO["$T_ARQ|$T_CHAVE"]=${SEG_NOVO['api.env|PUBLIC_SSR_TOKEN']} ;;
    esac
  done
  # todos distintos (o token SSR do web e o MESMO do api por contrato; as URLs embutem a senha do banco)
  local -a chaves=(api.env\|SECRET_KEY_BASE api.env\|DEVISE_JWT_SECRET_KEY api.env\|ACCESS_CODE_PEPPER api.env\|TICKET_SIGNING_KEY api.env\|PUBLIC_SSR_TOKEN
    db.env\|POSTGRES_PASSWORD db.env\|APP_DB_PASSWORD garage.env\|GARAGE_RPC_SECRET garage.env\|GARAGE_ADMIN_TOKEN)
  for k in "${SEG_DOMINIO[@]}"; do chaves+=("api.env|$k"); done
  local i j
  for ((i = 0; i < ${#chaves[@]}; i++)); do
    for ((j = i + 1; j < ${#chaves[@]}; j++)); do
      [[ ${SEG_NOVO[${chaves[i]}]} != "${SEG_NOVO[${chaves[j]}]}" ]] || { erro 'geracao repetiu um valor: nada foi escrito'; return 1; }
    done
  done
}

# seg_conteudo ARQUIVO : texto do arquivo (cabecalho + NOME=valor na ordem da tabela)
seg_conteudo() {
  local linha out="# $1 (gerado pelo instalador; 0600). Nunca copie este arquivo em claro para fora do servidor.
"
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"
    if ! { [[ $T_ARQ == "$1" ]] && seg_gerada "$T_TIPO"; }; then continue; fi
    out+="$T_CHAVE=${SEG_NOVO["$T_ARQ|$T_CHAVE"]}"$'\n'
  done
  printf '%s' "$out"
}

# seg_escrever_todos : TODOS os temporarios primeiro (mesmo diretorio, umask 077, chmod 0600, dono conferido, so entao o valor, fsync); depois
# um mv -T por arquivo. Falha em qualquer ponto remove SO o que foi criado NESTA execucao e diz qual faltou.
# Limpeza por SINAL (INT, TERM, HUP) e por saida: remove SO os temporarios e os arquivos criados NESTA execucao
SEG_LIMPAR_TMP=()
SEG_LIMPAR_MOV=()
SEG_EM_ESCRITA=0
declare -A SEG_LIMPAR_INO=()
SEG_PRESERVADOS=()
# seg_preservados_txt : sufixo das mensagens, SO quando a limpeza preservou algo (S-E2P-3): diz o NOME (nunca valor) do que sobreviveu
seg_preservados_txt() {
  if [[ ${#SEG_PRESERVADOS[@]} -gt 0 ]]; then printf ' PRESERVADO (nao se prova ser do instalador; confira antes de apagar): %s.' "${SEG_PRESERVADOS[*]}"; fi
}
seg_limpar_execucao() {
  local p a
  local -a mantem=()
  SEG_PRESERVADOS=()
  # ATENCAO: esta conferencia (inclusive a do link) TEM de rodar ANTES de remover os temporarios: depois, o inode do temporario ja nao existe para comparar
  # S-6: so remove o que e NOSSO: o destino precisa ser arquivo REGULAR, nao link, com o MESMO inode do temporario que movemos (alheio, link ou outro tipo que surgiu no meio sobrevive)
  for a in "${SEG_LIMPAR_MOV[@]}"; do
    if [[ ! -e $SEG_DIR/$a && ! -L $SEG_DIR/$a ]] || [[ -f $SEG_DIR/$a && ! -L $SEG_DIR/$a && -n ${SEG_LIMPAR_INO[$a]-} && "$(stat -c %i -- "$SEG_DIR/$a" 2>/dev/null)" == "${SEG_LIMPAR_INO[$a]}" ]]; then mantem+=("$a"); else SEG_PRESERVADOS+=("$a"); fi
  done
  SEG_LIMPAR_MOV=("${mantem[@]}")
  for p in "${SEG_LIMPAR_TMP[@]}"; do rm -f -- "$p"; done
  for a in "${SEG_LIMPAR_MOV[@]}"; do rm -f -- "$SEG_DIR/$a"; done
  SEG_LIMPAR_TMP=(); SEG_LIMPAR_MOV=()
}
seg_sinal() { seg_limpar_execucao; erro 'interrompido: removidos os temporarios e os arquivos criados NESTA execucao que se prova serem do instalador (nada que ja existia foi tocado); confira o diretorio antes de rodar de novo, nao apague arquivos as cegas'"$(seg_preservados_txt)"; exit 130; }
seg_saida() { if [[ $SEG_EM_ESCRITA == 1 ]]; then seg_limpar_execucao; fi; }

seg_escrever_todos() {
  local a tmp dono dest falhou=
  local -A TMP=()
  local -a movidos=()
  umask 077
  SEG_EM_ESCRITA=1
  trap seg_sinal INT TERM HUP
  trap seg_saida EXIT
  for a in "${SEG_ARQUIVOS[@]}"; do
    tmp="$(mktemp "$SEG_DIR/.$a.XXXXXX")" || { falhou=$a; break; }
    TMP[$a]=$tmp; SEG_LIMPAR_TMP+=("$tmp")
    chmod 600 "$tmp" || { falhou=$a; break; }
    dono="$(stat -c %u -- "$tmp")" || { falhou=$a; break; }
    [[ $dono == "$(seg_euid)" ]] || { falhou=$a; break; }
    seg_conteudo "$a" >"$tmp" || { falhou=$a; break; }
    sync "$tmp" 2>/dev/null || { falhou=$a; break; }
  done
  if [[ -z $falhou ]]; then
    for a in "${SEG_ARQUIVOS[@]}"; do
      dest="$SEG_DIR/$a"
      # -n: nunca sobrescreve (fecha a janela entre a checagem e o mv); o temporario TEM de ter sumido, senao o destino ja existia
      if [[ -e $dest || -L $dest ]]; then falhou=$a; break; fi  # destino ja existe: NAO e nosso, nunca entra na limpeza
      # registrado ANTES do mv (L-V2-2): uma interrupcao entre o mv e o registro nao deixa arquivo orfao; o inode do temporario (que o mv preserva) prova depois
      # que o destino e NOSSO (S-6)
      SEG_LIMPAR_INO[$a]="$(stat -c %i -- "${TMP[$a]}")" || { falhou=$a; break; }
      SEG_LIMPAR_MOV+=("$a")
      if ! mv -T -n -- "${TMP[$a]}" "$dest" || [[ -e ${TMP[$a]} ]]; then
        # o temporario continua la = o mv recusou (destino surgiu no meio): o destino NAO e nosso (o inode nao confere, S-6)
        falhou=$a; break
      fi
      movidos+=("$a")
    done
  fi
  if [[ -n $falhou ]]; then
    seg_limpar_execucao
    SEG_EM_ESCRITA=0; trap - INT TERM HUP EXIT
    erro "FALHA ao gravar $falhou: removidos os arquivos criados NESTA execucao (${movidos[*]:-nenhum}); nada que ja existia foi tocado; rode de novo.$(seg_preservados_txt)"
    return 1
  fi
  SEG_EM_ESCRITA=0; SEG_LIMPAR_TMP=(); SEG_LIMPAR_MOV=(); trap - INT TERM HUP EXIT
  sync "$SEG_DIR" 2>/dev/null || true
  for a in "${SEG_ARQUIVOS[@]}"; do printf 'criado: %s\n' "$a"; done
}

seg_faltantes() { # ARQ : NOMES das chaves geradas que faltam (so nomes)
  local linha out=
  local -A V=()
  seg_ler "$SEG_DIR/$1" V 2>/dev/null || true
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"
    if ! { [[ $T_ARQ == "$1" ]] && seg_gerada "$T_TIPO"; }; then continue; fi
    [[ -n ${V[$T_CHAVE]+x} ]] || out+=" $T_CHAVE"
  done
  printf '%s' "$out"
}

seg_aviso_perda() {
  printf '%s\n' 'ATENCAO: faca copia FORA do servidor (com o PO) das chaves de dominio ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY, ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT,' \
    'CPF_INDEX_KEY, INDICATION_HASH_KEY e COMMUNICATION_HASH_KEY: se forem perdidas, os dados pessoais cifrados ficam ILEGIVEIS (LGPD). O instalador nunca as mostra.'
}

servidor_segredos() {
  local rc=0 a raiz
  recusa_xtrace || return 2
  aviso_teste_servidor
  seg_path_seguro
  seg_parse_opcoes "$@" || return 2
  seg_usuario_valido "$SEG_USUARIO" || return 1
  if [[ $(id -un) != "$SEG_USUARIO" || $(seg_euid) == 0 ]]; then erro "execute como o usuario da aplicacao ($SEG_USUARIO), por exemplo sudo -u $SEG_USUARIO -- bash install.sh ..., nunca como root: o dono dos segredos e quem executa"; return 1; fi
  if ! segdir_validar "$SEG_DIR_ARG"; then
    erro "$(seg_comando_criar_dir "$SEG_USUARIO")"
    return 1
  fi
  raiz="$(raiz_do_instalador)"
  seg_estado_conjunto
  seg_classe_conjunto
  case $SEG_CLASSE in
    mistura)
      for a in "${SEG_ARQUIVOS[@]}"; do
        printf 'arquivo %s: %s%s\n' "$a" "${SEG_ST[$a]}" "$([[ ${SEG_ST[$a]} == ausente || ${SEG_ST[$a]} == completo ]] || seg_faltantes "$a" | sed 's/^\(.\)/ (faltam:\1/;s/$/)/;s/()//')"
      done
      erro "CONJUNTO DE SEGREDOS EM MISTURA: nada foi alterado. Se o banco AINDA NAO foi inicializado, apague os 4 arquivos deste diretorio (depois de conferir um a um que sao seus, por exemplo sobras de uma interrupcao anterior: o instalador preserva o que nao prova ser dele) e rode de novo; se o banco JA foi inicializado, NAO regenere (a senha do banco ja existe): restaure o backup ou acrescente a mao a chave que falta. Perfil em uso: $SEG_PERFIL (banco $SEG_DB_BASE): se o conjunto foi gerado com outro perfil, rode com o mesmo --perfil"
      return 1 ;;
    completo)
      seg_cruzado || return 1
      printf 'conjunto de segredos ja completo e coerente: nada a fazer\n' ;;
    ausente)
      seg_gerar_valores || return 1
      seg_escrever_todos || return 1 ;;
  esac
  SEG_PENDENTES=()
  seg_operador "$raiz" || rc=1
  for a in "${SEG_PENDENTES[@]}"; do printf 'AVISO  PENDENTE (operador escreve em api.env com editor de texto): %s\n' "$a"; done
  seg_aviso_perda
  return "$rc"
}
