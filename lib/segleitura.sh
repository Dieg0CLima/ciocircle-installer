# shellcheck shell=bash
# SO LEITURA (teste estatico: nenhuma primitiva de escrita neste arquivo nem em lib/preflight.sh). Tabela fechada de chaves, parser fechado
# (gramatica do env_file do Compose), validacao do diretorio de segredos e estado do conjunto de arquivos. NUNCA imprime valor, tamanho ou prefixo.
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/segvalores.sh
source "$(dirname "${BASH_SOURCE[0]}")/segvalores.sh"
# shellcheck source=lib/segaberto.sh
source "$(dirname "${BASH_SOURCE[0]}")/segaberto.sh"
# shellcheck source=lib/input.sh
source "$(dirname "${BASH_SOURCE[0]}")/input.sh"

# PATH FIXO: o PATH do operador e superficie. O gancho INSTALADOR_FERRAMENTAS (um diretorio de stubs, na frente) SO vale com INSTALADOR_TESTE=1.
seg_path_seguro() {
  PATH=/usr/sbin:/usr/bin:/sbin:/bin
  if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-} && ${INSTALADOR_FERRAMENTAS-} == /* ]]; then PATH="$INSTALADOR_FERRAMENTAS:$PATH"; fi
  export PATH
}
# Ganchos de TESTE (todos so com INSTALADOR_TESTE=1; ATENCAO: UID_PAIS, PREFIXO_PERMITIDO, PAIS_ATE e FSTIPO RELAXAM a conferencia do diretorio e de
# seus pais; nenhum relaxa dono, modo 0600/0700 do proprio arquivo ou diretorio; preflight e segredos avisam em voz alta quando INSTALADOR_TESTE existe):
#   INSTALADOR_UID_PAIS (dono esperado dos pais do diretorio; padrao 0), INSTALADOR_PREFIXO_PERMITIDO (padrao /etc/ciocircle/),
#   INSTALADOR_PAIS_ATE (ate onde subir conferindo os pais; padrao /), INSTALADOR_FSTIPO (tipo do sistema de arquivos), INSTALADOR_PROC_MEMINFO, INSTALADOR_OS_RELEASE, INSTALADOR_APOS_ABRIR.
seg_gancho() { # NOME PADRAO : valor do gancho so sob INSTALADOR_TESTE=1
  local -n ref=$1
  local padrao=$2
  if [[ ${INSTALADOR_TESTE-} == 1 && -n ${ref-} ]]; then printf '%s' "$ref"; else printf '%s' "$padrao"; fi
}

# shellcheck disable=SC2034  # lidos por lib/preflight.sh (opcoes) e lib/segredos.sh
SEG_USUARIO_PADRAO=ciocircle
# shellcheck disable=SC2034  # idem
SEG_DIR_PADRAO=/etc/ciocircle/secrets
SEG_ARQUIVOS=(api.env db.env garage.env web.env)

# TABELA FECHADA: arquivo|CHAVE|tipo|piso|fonte do nome (arquivo:linha na main da API, commit 75b5ddd3dc9a)
#  tipos GERADOS: hex64 hex128 b64u43 kid ssr (= PUBLIC_SSR_TOKEN) url:<sufixo do banco>
#  tipos do OPERADOR: op (obrigatoria) opx (opcional) opkeys (kid:base64,...) opmail opemails opdomains superadmin (SUPER_ADMIN_EMAILS: regra da API, ver seg_superadmin_ok); piso = tamanho minimo (0 = so nao vazio)
SEG_TABELA=(
  'api.env|SECRET_KEY_BASE|hex128|0|lib/secret_key_base_policy.rb:22'
  'api.env|DEVISE_JWT_SECRET_KEY|hex64|0|config/initializers/devise.rb:14'
  'api.env|ACCESS_CODE_PEPPER|hex64|0|lib/access_code_keys.rb:18'
  'api.env|TICKET_SIGNING_KEY|b64u43|0|lib/ticket_keys.rb:13'
  'api.env|TICKET_KID|kid|0|lib/ticket_keys.rb:14'
  'api.env|PUBLIC_SSR_TOKEN|hex64|0|lib/public_initiative_settings.rb:30'
  'api.env|COMMUNICATION_HASH_KEY|hex64|0|lib/communication_keys.rb:12'
  'api.env|INDICATION_HASH_KEY|hex64|0|lib/indication_keys.rb:10'
  'api.env|ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY|hex64|0|lib/participe_keys.rb:14'
  'api.env|ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT|hex64|0|lib/participe_keys.rb:15'
  'api.env|CPF_INDEX_KEY|hex64|0|lib/participe_keys.rb:16'
  'api.env|DATABASE_URL|url:|0|deploy/homologacao/env/api.env.example:18'
  'api.env|QUEUE_DATABASE_URL|url:_queue|0|deploy/homologacao/env/api.env.example:19'
  'api.env|CACHE_DATABASE_URL|url:_cache|0|deploy/homologacao/env/api.env.example:20'
  'api.env|CABLE_DATABASE_URL|url:_cable|0|deploy/homologacao/env/api.env.example:21'
  'api.env|AWS_ACCESS_KEY_ID|op|16|deploy/homologacao/env/api.env.example:23'
  'api.env|AWS_SECRET_ACCESS_KEY|op|32|deploy/homologacao/env/api.env.example:24'
  'api.env|AWS_S3_BUCKET|op|0|deploy/homologacao/env/api.env.example:25'
  'api.env|SUPER_ADMIN_EMAILS|superadmin|0|deploy/homologacao/env/api.env.example:30'
  'api.env|DEVISE_MAILER_SENDER|opmail|0|deploy/homologacao/env/api.env.example:31'
  'api.env|INVITATION_MAIL_FROM|opmail|0|deploy/homologacao/env/api.env.example:32'
  'api.env|INVITATION_RECIPIENT_DOMAINS|opdomains|0|deploy/homologacao/env/api.env.example:33'
  'api.env|TICKET_PREVIOUS_PUBLIC_KEYS|opkeys|0|deploy/homologacao/env/api.env.example:8'
  'api.env|PUBLIC_SSR_TOKEN_PREVIOUS|opx|0|deploy/homologacao/env/api.env.example:10'
  'db.env|POSTGRES_PASSWORD|hex64|0|deploy/homologacao/env/db.env.example:2'
  'db.env|APP_DB_PASSWORD|hex64|0|deploy/homologacao/env/db.env.example:3'
  'garage.env|GARAGE_RPC_SECRET|hex64|0|deploy/homologacao/env/garage.env.example:2'
  'garage.env|GARAGE_ADMIN_TOKEN|b64u43|0|deploy/homologacao/env/garage.env.example:3'
  'web.env|NUXT_HUB_SSR_TOKEN|ssr|0|deploy/homologacao/env/web.env.example:2'
)
# As chaves de DOMINIO: a perda torna dado pessoal ilegivel (aviso fixo E-5). RAILS_MASTER_KEY so existe em config/deploy.yml (Kamal): fora.
SEG_DOMINIO=(ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT CPF_INDEX_KEY INDICATION_HASH_KEY COMMUNICATION_HASH_KEY)

seg_campos() { # LINHA_DA_TABELA : define T_ARQ T_CHAVE T_TIPO T_PISO T_FONTE
  # T_FONTE e a coluna "fonte do nome" (arquivo:linha na API): documentacao da tabela, lida so por humanos e pelo teste
  # shellcheck disable=SC2034
  IFS='|' read -r T_ARQ T_CHAVE T_TIPO T_PISO T_FONTE <<<"$1"
}
seg_gerada() { case $1 in hex64|hex128|b64u43|kid|ssr|url:*) return 0 ;; esac; return 1; }

seg_euid() { id -u; }
seg_usuario_valido() { # NOME : formato + existencia (getent), SEM imprimir a linha do passwd
  [[ ${1-} =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { input_recusa USUARIO_APP; return 1; }
  getent passwd -- "$1" >/dev/null 2>&1 || { erro "o usuario da aplicacao nao existe (crie com useradd e coloque no grupo docker; o instalador nao cria usuario)"; return 1; }
}

# segdir_validar DIR : lista PERMITIDA (so sob /etc/ciocircle/), realpath igual ao texto (nenhum link), dono = quem executa, 0700, pais de root e nao
# graviveis, sistema de arquivos LOCAL. Mensagens citam o motivo, nunca conteudo. Sai com SEG_DIR no caminho aceito.
segdir_validar() {
  local d=${1-} prefixo paiuid uid tipo fs p pai parada
  prefixo="$(seg_gancho INSTALADOR_PREFIXO_PERMITIDO /etc/ciocircle/)"
  paiuid="$(seg_gancho INSTALADOR_UID_PAIS 0)"
  input_caminho "$d" SEGREDOS_DIR || return 1
  [[ $d == "$prefixo"* && $d != */ ]] || { erro "SEGREDOS_DIR fora da lista permitida (so sob $prefixo)"; return 1; }
  [[ -d $d && ! -L $d ]] || { erro "SEGREDOS_DIR ausente ou e link"; return 1; }
  p="$(realpath -e -- "$d" 2>/dev/null)" || { erro 'SEGREDOS_DIR nao resolve'; return 1; }
  [[ $p == "$d" ]] || { erro 'SEGREDOS_DIR tem link em algum componente'; return 1; }
  uid="$(seg_euid)"
  tipo="$(stat -c '%u %a' -- "$d")" || return 1
  [[ ${tipo%% *} == "$uid" ]] || { erro 'SEGREDOS_DIR nao pertence a quem executa o instalador'; return 1; }
  [[ ${tipo#* } == 700 ]] || { erro 'SEGREDOS_DIR deve ter modo 0700'; return 1; }
  fs="$(seg_gancho INSTALADOR_FSTIPO "$(stat -f -c %T -- "$d")")"
  case $fs in nfs|nfs4|cifs|smb|smb2|fuseblk|fuse|sshfs|9p|afs|ceph) erro 'SEGREDOS_DIR esta em sistema de arquivos remoto (use disco local)'; return 1 ;; esac
  pai=$d
  parada="$(seg_gancho INSTALADOR_PAIS_ATE /)"
  while [[ $pai != "$parada" && $pai != / ]]; do
    pai="$(dirname -- "$pai")"
    tipo="$(stat -c '%u %A' -- "$pai")" || return 1
    [[ ${tipo%% *} == "$paiuid" ]] || { erro 'um diretorio pai do SEGREDOS_DIR nao pertence a root'; return 1; }
    [[ ${tipo#* } != ?????w* && ${tipo#* } != ????????w* ]] || { erro 'um diretorio pai do SEGREDOS_DIR e gravavel por grupo ou outros'; return 1; }
  done
  SEG_DIR=$d
}

# seg_ler ARQUIVO NOME_DO_ARRAY : le o arquivo por UM descritor (dono, modo e tipo conferidos no MESMO descritor: sem troca por link entre a
# checagem e a leitura). Preenche o array associativo NOME->valor. Erros citam arquivo e NOME, nunca valor. Retorna 1 ausente, 2 invalido.
seg_ler() {
  local f=${1-} conteudo linha chave valor tam info uid n=0
  local -n alvo=$2
  alvo=()
  SEG_LIDOS=()   # NOMES lidos, em ordem (so nomes; usado pelo par modo x api.env sem listar chaves do array)
  [[ -e $f || -L $f ]] || return 1
  [[ ! -L $f ]] || { erro "$(basename -- "$f"): e link (recusado)"; return 2; }
  exec 7<"$f" || return 2
  if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -x ${INSTALADOR_APOS_ABRIR-} ]]; then "$INSTALADOR_APOS_ABRIR" "$f" || true; fi
  uid="$(seg_euid)"
  info="$(stat -L -c '%u %a %F %s' /proc/self/fd/7)" || { exec 7<&-; return 2; }
  tam=${info##* }
  [[ $info == "$uid 600 regular file $tam" || $info == "$uid 600 regular empty file $tam" ]] || {
    exec 7<&-; erro "$(basename -- "$f"): dono, modo ou tipo invalidos (precisa: dono = quem executa, 0600, arquivo comum)"; return 2; }
  conteudo="$(cat <&7 2>/dev/null; printf x)"
  exec 7<&-
  conteudo=${conteudo%x}
  (( ${#conteudo} == tam )) || { erro "$(basename -- "$f"): contem NUL ou ilegivel (recusado)"; return 2; }
  [[ ! $conteudo =~ [^[:print:]$'\n'] ]] || { erro "$(basename -- "$f"): caracter de controle ou invisivel (recusado)"; return 2; }
  while IFS= read -r linha || [[ -n $linha ]]; do
    n=$((n + 1))
    [[ -z $linha || $linha == \#* ]] && continue
    [[ $linha =~ ^([A-Z][A-Z0-9_]*)=(.*)$ ]] || { erro "$(basename -- "$f"): linha $n fora da gramatica NOME=valor"; return 2; }
    chave=${BASH_REMATCH[1]}
    valor=${BASH_REMATCH[2]}
    SEG_LIDOS+=("$chave")
    [[ $valor =~ $SEG_ALFABETO_LINHA ]] || { erro "$(basename -- "$f"): $chave: valor com caracter fora do alfabeto (use A-Z a-z 0-9 + / = . _ - ; sem aspas, sem \$, sem #, sem barra invertida)"; return 2; }
    [[ $valor != " "* && $valor != *" " ]] || { erro "$(basename -- "$f"): $chave: espaco nas pontas"; return 2; }
    [[ -z ${alvo[$chave]+x} ]] || { erro "$(basename -- "$f"): $chave: chave repetida"; return 2; }
    # shellcheck disable=SC2004  # a chave de um array ASSOCIATIVO e o texto de $chave (sem $ seria a palavra literal)
    alvo[$chave]=$valor
  done <<<"$conteudo"
  return 0
}

# seg_exemplo_igual ARQUIVO CHAVE VALOR RAIZ : o valor e IGUAL ao do *.example do clone (templates/<arquivo>.example)? Exemplo VAZIO ou ausente e ignorado.
seg_exemplo_igual() {
  local ex="$4/templates/$1.example" linha ev
  [[ -f $ex ]] || return 1
  while IFS= read -r linha || [[ -n $linha ]]; do
    [[ $linha == "$2="* ]] || continue
    ev=${linha#"$2="}
    [[ -n $ev && $ev == "$3" ]] && return 0
  done <"$ex"
  return 1
}

# seg_estado_arquivo ARQ : escreve em SEG_ESTADO: ausente | completo | parcial | invalido (so as chaves GERADAS contam para "completo")
seg_estado_arquivo() {
  local nome=$1 f="$SEG_DIR/$1" rc=0 linha k tem=0 falta=0 senha=
  local -A V=()
  seg_ler "$f" V || rc=$?
  if (( rc == 1 )); then SEG_ESTADO=ausente; return 0; fi
  if (( rc != 0 )); then SEG_ESTADO=invalido; return 0; fi
  if [[ $nome == api.env ]]; then senha="${SEG_DBPASS-}"; fi
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"; [[ $T_ARQ == "$nome" ]] || continue
    seg_gerada "$T_TIPO" || continue
    if [[ -n ${V[$T_CHAVE]+x} ]]; then tem=$((tem + 1)); seg_valor_ok "$T_TIPO" "$T_PISO" "${V[$T_CHAVE]}" "$senha" || { SEG_ESTADO=invalido; return 0; }; else falta=$((falta + 1)); fi
  done
  k=$((tem + falta))
  if [[ $tem -eq 0 ]]; then SEG_ESTADO=parcial; elif [[ $falta -eq 0 && $k -gt 0 ]]; then SEG_ESTADO=completo; else SEG_ESTADO=parcial; fi
}

# seg_estado_conjunto : preenche SEG_ST[arquivo] e SEG_DBPASS (a senha do banco vem do db.env e valida as 4 URLs do api.env)
seg_estado_conjunto() {
  local a
  local -A D=()
  declare -gA SEG_ST=()
  SEG_DBPASS=
  if seg_ler "$SEG_DIR/db.env" D 2>/dev/null; then SEG_DBPASS=${D[APP_DB_PASSWORD]-}; fi
  for a in "${SEG_ARQUIVOS[@]}"; do seg_estado_arquivo "$a"; SEG_ST[$a]=$SEG_ESTADO; done
}
# seg_classe_conjunto : ausente | completo | mistura (qualquer outra combinacao, inclusive arquivo invalido)
seg_classe_conjunto() {
  local a n_aus=0 n_ok=0
  for a in "${SEG_ARQUIVOS[@]}"; do
    case ${SEG_ST[$a]} in ausente) n_aus=$((n_aus + 1)) ;; completo) n_ok=$((n_ok + 1)) ;; esac
  done
  # shellcheck disable=SC2034  # SEG_CLASSE e lida por lib/preflight.sh e lib/segredos.sh
  if (( n_aus == 4 )); then SEG_CLASSE=ausente; elif (( n_ok == 4 )); then SEG_CLASSE=completo; else SEG_CLASSE=mistura; fi
}
# seg_cruzado : com o conjunto completo, confere a IGUALDADE entre arquivos acoplados e a DISTINCAO dos demais, sem imprimir valor
seg_cruzado() {
  local -A A=() B=() G=() W=()
  local -a vals=()
  local k i j
  seg_ler "$SEG_DIR/api.env" A && seg_ler "$SEG_DIR/db.env" B && seg_ler "$SEG_DIR/garage.env" G && seg_ler "$SEG_DIR/web.env" W || return 1
  [[ ${A[PUBLIC_SSR_TOKEN]-} == "${W[NUXT_HUB_SSR_TOKEN]-x}" ]] || { erro 'PUBLIC_SSR_TOKEN (api.env) difere de NUXT_HUB_SSR_TOKEN (web.env)'; return 1; }
  for k in SECRET_KEY_BASE DEVISE_JWT_SECRET_KEY ACCESS_CODE_PEPPER TICKET_SIGNING_KEY PUBLIC_SSR_TOKEN "${SEG_DOMINIO[@]}"; do vals+=("${A[$k]}"); done
  vals+=("${B[POSTGRES_PASSWORD]}" "${B[APP_DB_PASSWORD]}" "${G[GARAGE_RPC_SECRET]}" "${G[GARAGE_ADMIN_TOKEN]}")
  for ((i = 0; i < ${#vals[@]}; i++)); do
    for ((j = i + 1; j < ${#vals[@]}; j++)); do
      [[ ${vals[i]} != "${vals[j]}" ]] || { erro 'dois segredos tem o MESMO valor (devem ser todos distintos)'; return 1; }
    done
  done
}
# seg_prod_sem_envio_real ARQUIVO_API_ENV (M-V2-1, Decisao 180 item 6: na producao o envio real continua DESLIGADO): com --perfil prod,
# MAIL_REAL_DELIVERY presente (mesmo VAZIO) e HUB_AMBIENTE=homologacao sao INVALIDOS; a mensagem cita so o NOME da variavel, nunca o valor.
# Fora do perfil prod nao faz nada. Retorno 1 se invalido.
seg_prod_sem_envio_real() {
  local -A P=(); local rc=0
  [[ $SEG_PERFIL == prod ]] || return 0
  seg_ler "${1-}" P || return 1
  if [[ -n ${P[MAIL_REAL_DELIVERY]+x} ]]; then erro 'INVALIDA: api.env: MAIL_REAL_DELIVERY (no perfil prod o envio real fica desligado: apague a linha; Decisao 180)'; rc=1; fi
  if [[ ${P[HUB_AMBIENTE]-} == homologacao ]]; then erro 'INVALIDA: api.env: HUB_AMBIENTE (no perfil prod nao pode valer homologacao; Decisao 180)'; rc=1; fi
  return "$rc"
}
# ---- MODO DE E-MAIL EXPLICITO (Decisao 180; parecer da Vigia E-M1..E-M10) ----
# O modo (mailpit|real) fica no estado do PROPRIO instalador, NAO no api.env: $SEG_DIR/email.modo (NOME=valor, so EMAIL_MODO=mailpit|real; nada de segredo),
# lido pelo MESMO leitor estrito dos segredos (dono = quem executa o segredos, 0600, arquivo comum, sem link, sem caracter de controle). A reexecucao e a
# atualizacao usam o modo GRAVADO; trocar so com --email explicito. prod nao tem modo (envio desligado; --email la e recusado).
SEG_EMAIL_ARQ=email.modo
# shellcheck disable=SC2034  # lidas por lib/segredos.sh e lib/preflight.sh
SEG_EMAIL_FLAG=''
SEG_LIDOS=()
SEG_EMAIL_MODO=''
# shellcheck disable=SC2034  # lida por lib/segredos.sh
SEG_EMAIL_GRAVADO=''
# seg_email_ler_estado : define SEG_EMAIL_GRAVADO ('' se ausente = padrao do perfil). Presente e ruim (link, dono, modo, outra chave, outro valor) = RECUSA (E-M1).
seg_email_ler_estado() {
  local f=$SEG_DIR/$SEG_EMAIL_ARQ rc=0
  local -A E=()
  SEG_EMAIL_GRAVADO=''
  [[ -e $f || -L $f ]] || return 0
  seg_ler "$f" E || rc=$?
  if (( rc != 0 )) || [[ ${#E[@]} -ne 1 ]] || ! seg_email_modo_valido "${E[EMAIL_MODO]-}"; then
    erro "email: o estado do modo de e-mail ($SEG_EMAIL_ARQ) esta ilegivel, com outro dono/modo ou com conteudo fora da lista (mailpit|real): nada foi alterado; confira o arquivo (nunca assumo um modo em silencio)"
    return 1
  fi
  # shellcheck disable=SC2034  # lida por lib/segredos.sh
  SEG_EMAIL_GRAVADO=${E[EMAIL_MODO]}
}
# seg_email_par ARRAY_DO_API_ENV (chamar logo apos o seg_ler do api.env: usa SEG_LIDOS) : o PAR modo x api.env (E-M4/E-M5/E-M6). Diz so NOMES. A API recusa o boot com os dois blocos ao mesmo tempo: lib/real_mail_policy.rb
# linhas 43 (EXCLUDED_VARIABLES), 56 (excluded_present) e 95-96 (validate -> fail!) em 75b5ddd; testes da API: test/lib/real_mail_policy_test.rb:39 e test/security/real_mail_boot_test.rb:65 (E-M8).
seg_email_par() {
  local -n _ap=$1
  local k v rc=0
  [[ $SEG_PERFIL != prod ]] || return 0
  while IFS= read -r k; do
    [[ -n $k ]] || continue
    case $SEG_EMAIL_MODO in
      mailpit) if [[ $k == MAIL_REAL_* ]]; then erro "INVALIDA: api.env: $k (modo de e-mail MAILPIT: remova as linhas MAIL_REAL_*; para o envio real rode com --email real)"; rc=1; fi ;;
      real)
        # a lista INTEIRA de EXCLUDED_VARIABLES da API (real_mail_policy.rb:43), valor com strip nas duas pontas como a API (:56)
        if [[ " ${SEG_MAIL_EXCLUIDAS[*]} " == *" $k "* ]]; then
          v=${_ap[$k]}; v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
          if [[ -n $v ]]; then erro "INVALIDA: api.env: $k (modo de e-mail REAL: REMOVA esta linha do api.env; o instalador nao escreve MAIL_SANDBOX_*; a API recusa subir com os dois blocos)"; rc=1; fi
        fi ;;
    esac
  done < <(printf '%s\n' "${SEG_LIDOS[@]}" | LC_ALL=C sort -u)
  # OB-2 (Vigia): em hml/MAILPIT o api.env tem de trazer as 2 linhas do sandbox (o compose da API nao as da mais, D192 F-1); sem elas a API perde o sandbox e recusa o boot.
  # Cobre tambem o caso "estado do modo nao gravado" (real escolhido, falha ao gravar, proximo render cai no padrao mailpit): o par real x mailpit RECUSA.
  if [[ $SEG_EMAIL_MODO == mailpit ]]; then
    [[ ${_ap[MAIL_SANDBOX_SMTP_HOST]-} == mailpit ]] || { erro 'FALTA: api.env: MAIL_SANDBOX_SMTP_HOST (modo de e-mail MAILPIT: a linha tem de existir com o valor do sandbox; sem ela a API recusa o boot)'; rc=1; }
    [[ ${_ap[MAIL_SANDBOX_SMTP_PORT]-} == 1025 ]] || { erro 'FALTA: api.env: MAIL_SANDBOX_SMTP_PORT (modo de e-mail MAILPIT: a linha tem de existir com o valor do sandbox; sem ela a API recusa o boot)'; rc=1; }
  fi
  return "$rc"
}
# seg_operador RAIZ : confere o que o OPERADOR escreve em api.env (pendentes = AVISO; invalido/placeholder/igual ao exemplo = FALTA).
# MAIL_REAL_DELIVERY "definida" = PRESENTE no arquivo, mesmo vazia (e assim que a API a le); presente exige a senha SMTP (so presenca).
# Saidas: SEG_PENDENTES (nomes), retorno 1 se algo INVALIDO. Nunca imprime valor, tamanho ou prefixo.
seg_operador() {
  local raiz=${1-} linha v rc=0
  local -A A=()
  SEG_PENDENTES=()
  seg_ler "$SEG_DIR/api.env" A || return 1
  seg_prod_sem_envio_real "$SEG_DIR/api.env" || rc=1
  seg_email_par A || rc=1
  seg_aberto A || rc=1
  for linha in "${SEG_TABELA[@]}"; do
    seg_campos "$linha"
    if ! { [[ $T_ARQ == api.env ]] && ! seg_gerada "$T_TIPO"; }; then continue; fi
    if [[ -z ${A[$T_CHAVE]+x} ]]; then [[ $T_TIPO == opx || $T_TIPO == opkeys ]] || SEG_PENDENTES+=("$T_CHAVE"); continue; fi
    v=${A[$T_CHAVE]}
    if [[ -z $v && ($T_TIPO == opx || $T_TIPO == opkeys) ]]; then continue; fi
    if ! seg_valor_ok "$T_TIPO" "$T_PISO" "$v" || seg_exemplo_igual api.env "$T_CHAVE" "$v" "$raiz"; then erro "FALTA: api.env: $T_CHAVE (vazia, placeholder, formato ou piso invalido)"; rc=1; fi
  done
  if [[ $SEG_PERFIL != prod && ( -n ${A[MAIL_REAL_DELIVERY]+x} || ${SEG_EMAIL_MODO-} == real ) ]]; then
    # modo REAL com o bloco ausente ou incompleto RECUSA (E-M7): nunca cai para mailpit em silencio
    [[ -n ${A[MAIL_REAL_DELIVERY]+x} ]] || { erro 'FALTA: api.env: MAIL_REAL_DELIVERY (modo de e-mail REAL: o bloco MAIL_REAL_* completo e obrigatorio)'; rc=1; }
    # presente (mesmo vazia) = ligada: a API exige todos os itens abaixo e RECUSA o boot se faltar um (so NOMES na mensagem)
    [[ ${A[MAIL_REAL_DELIVERY]-homologacao} == homologacao ]] || { erro 'INVALIDA: api.env: MAIL_REAL_DELIVERY (deve valer homologacao; para desligar apague a linha)'; rc=1; }
    [[ ${A[HUB_AMBIENTE]-} == homologacao ]] || { erro 'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao com MAIL_REAL_DELIVERY)'; rc=1; }
    seg_mail_host_ok "${A[MAIL_REAL_SMTP_HOST]-}" || { erro 'FALTA: api.env: MAIL_REAL_SMTP_HOST (so os hosts do ZeptoMail da lista fechada)'; rc=1; }
    seg_mail_porta_ok "${A[MAIL_REAL_SMTP_PORT]-}" || { erro 'INVALIDA: api.env: MAIL_REAL_SMTP_PORT (587 ou 465)'; rc=1; }
    seg_mail_credencial_ok "${A[MAIL_REAL_SMTP_USERNAME]-}" || { erro 'FALTA: api.env: MAIL_REAL_SMTP_USERNAME'; rc=1; }
    seg_mail_senha_ok "${A[MAIL_REAL_SMTP_PASSWORD]-}" || { erro 'FALTA: api.env: MAIL_REAL_SMTP_PASSWORD (obrigatoria, piso de tamanho, escreva com editor de texto; so A-Za-z0-9 + / = . _ -)'; rc=1; }
    seg_ab_from_ok "${A[MAIL_REAL_FROM]-}" || { erro 'FALTA: api.env: MAIL_REAL_FROM (um endereco do dominio permitido, em minusculas; na homologacao tambem o subdominio hml)'; rc=1; }
    seg_mail_enderecos_ok "${A[MAIL_REAL_RECIPIENT_ADDRESSES]-}" || { erro 'FALTA: api.env: MAIL_REAL_RECIPIENT_ADDRESSES (1 a 10 enderecos exatos e distintos do dominio permitido)'; rc=1; }
    seg_mail_cap_ok "${A[MAIL_REAL_DAILY_CAP]-}" || { erro 'INVALIDA: api.env: MAIL_REAL_DAILY_CAP (1 a 200)'; rc=1; }
    seg_mail_dominios_ok "${A[INVITATION_RECIPIENT_DOMAINS]-}" || { erro 'INVALIDA: api.env: INVITATION_RECIPIENT_DOMAINS (com o envio real: ate 3 dominios e todos do dominio permitido)'; rc=1; }
    seg_mail_url_ok "${A[APP_PUBLIC_URL]-}" || { erro 'FALTA: api.env: APP_PUBLIC_URL (origem https, sem caminho)'; rc=1; }
    # as variaveis excluidas (MAIL_SANDBOX_*, SMTP_USERNAME/PASSWORD) sao conferidas em seg_email_par (modo real = lista inteira da API)
  fi
  return "$rc"
}
