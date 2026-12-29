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
  # hml: o e-mail de homologacao vai para o Mailpit (sandbox); as 2 linhas sao GERADAS aqui, nunca ligadas/desligadas por sed. prod NAO as tem.
  # So no modo de e-mail MAILPIT (D180): no modo real o instalador NUNCA escreve MAIL_SANDBOX_* (e o seg_operador recusa, por NOME, se existirem preenchidas).
  if [[ $1 == api.env && $SEG_PERFIL == hml && ${SEG_EMAIL_MODO-} == mailpit ]]; then out+="MAIL_SANDBOX_SMTP_HOST=mailpit"$'\n'"MAIL_SANDBOX_SMTP_PORT=1025"$'\n'; fi
  # D200: tetos diarios por IP da hml (3 no Participe, 10 no codigo), gravados SO ao CRIAR o api.env (nunca sobrescreve valor do operador); prod NAO os tem (padrao da API, 20 e 100)
  if [[ $1 == api.env && $SEG_PERFIL == hml ]]; then out+="MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3"$'\n'"MAIL_TRIGGER_DAILY_CODE_PER_IP=10"$'\n'; fi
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

# ---- modo de e-mail: lado que ESCREVE (a leitura e o par ficam em lib/segleitura.sh, que e so leitura) ----
# seg_email_gravar MODO : temporario 0600 no mesmo diretorio (umask 077) + mv atomico; nunca segue link (o destino link ja foi recusado na leitura)
seg_email_gravar() {
  local tmp
  tmp="$(umask 077; mktemp "$SEG_DIR/.$SEG_EMAIL_ARQ.XXXXXX")" || { erro 'email: nao consegui criar o temporario do estado do modo'; return 1; }
  if printf '# modo de e-mail do instalador (D180); so a palavra do modo, nunca segredo\nEMAIL_MODO=%s\n' "$1" >"$tmp" && chmod 600 "$tmp" && sync "$tmp" 2>/dev/null && mv -T -- "$tmp" "$SEG_DIR/$SEG_EMAIL_ARQ"; then
    return 0
  fi
  rm -f -- "$tmp"; erro 'email: nao consegui gravar o estado do modo'; return 1
}
# seg_email_confirmar : mailpit->real exige confirmacao DIGITADA (E-M3). Terminal real; em teste (INSTALADOR_TESTE=1, uid != 0) um arquivo-gancho faz o papel do terminal.
seg_email_confirmar() {
  local c=''
  printf '%s\n' 'ATENCAO: o modo de e-mail REAL faz sair e-mail DE VERDADE (ZeptoMail). Use SO dado FICTICIO (Decisao 92). A senha SMTP entra so pelo editor de texto, nunca por argumento.' >&2
  printf '%s' 'Digite EMAIL REAL para confirmar (qualquer outra coisa cancela): ' >&2
  if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_EMAIL_ENTRADA-} ]]; then IFS= read -r c <"$INSTALADOR_EMAIL_ENTRADA" || c=''; else { IFS= read -r c </dev/tty; } 2>/dev/null || c=''; fi
  printf '\n' >&2
  [[ $c == 'EMAIL REAL' ]] || { erro 'email: troca para o modo real NAO confirmada: nada foi alterado'; return 1; }
}
# seg_email_resolver : define SEG_EMAIL_MODO (hml: flag > gravado > mailpit; prod: vazio) e grava o estado quando muda ou e escolhido por flag.
seg_email_resolver() {
  local base
  SEG_EMAIL_MODO=''; SEG_EMAIL_PERSISTIR=''
  if [[ $SEG_PERFIL == prod ]]; then
    [[ -z $SEG_EMAIL_FLAG ]] || { erro 'email: --email nao existe em producao (o envio de e-mail fica DESLIGADO na producao; so uma decisao do PO muda isso)'; return 1; }
    return 0
  fi
  seg_email_ler_estado || return 1
  base=${SEG_EMAIL_GRAVADO:-mailpit}
  SEG_EMAIL_MODO=${SEG_EMAIL_FLAG:-$base}
  [[ -n $SEG_EMAIL_FLAG ]] || return 0
  if [[ $SEG_EMAIL_FLAG == real && $base != real ]]; then seg_email_confirmar || return 1; fi
  # A2 v1.1 (Ancora/Balanca S2): NADA e gravado aqui; o estado so e gravado por seg_email_persistir, DEPOIS das checagens do conjunto (mistura/cruzado), para que
  # "nada foi alterado" seja verdade quando o conjunto recusa.
  [[ $SEG_EMAIL_FLAG == "$SEG_EMAIL_GRAVADO" ]] || SEG_EMAIL_PERSISTIR=$SEG_EMAIL_FLAG
  return 0
}
# seg_email_persistir : grava o modo escolhido por --email (se mudou) e avisa da troca.
seg_email_persistir() {
  [[ -n ${SEG_EMAIL_PERSISTIR-} ]] || return 0
  [[ -z $SEG_EMAIL_GRAVADO ]] || printf 'AVISO  modo de e-mail trocado de %s para %s (por --email explicito)\n' "$SEG_EMAIL_GRAVADO" "$SEG_EMAIL_PERSISTIR"
  seg_email_gravar "$SEG_EMAIL_PERSISTIR" || return 1
  SEG_EMAIL_PERSISTIR=''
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
  seg_email_resolver || return 1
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
      seg_email_persistir || return 1
      printf 'conjunto de segredos ja completo e coerente: nada a fazer\n' ;;
    ausente)
      seg_gerar_valores || return 1
      seg_escrever_todos || return 1
      seg_email_persistir || return 1 ;;
  esac
  SEG_PENDENTES=()
  seg_operador "$raiz" || rc=1
  for a in "${SEG_PENDENTES[@]}"; do printf 'AVISO  PENDENTE (operador escreve em api.env com editor de texto): %s\n' "$a"; done
  seg_aviso_perda
  return "$rc"
}
