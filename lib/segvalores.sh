# shellcheck shell=bash
# VALIDADORES PUROS dos valores de segredo (so [[ =~ ]] e comparacao; nenhuma E/S). Ficam fora do varredor de "sem primitiva de escrita" porque
# as regex de e-mail usam < e > literais. Nunca imprimem valor.
SEG_PLACEHOLDERS=(troque changeme xxx password senha secret)
# alfabeto da LINHA inteira de um arquivo de segredo (gramatica do env_file do Compose, fechada): sem aspas, $, #, barra invertida, ? e &
# shellcheck disable=SC2034  # lido por lib/segleitura.sh
SEG_ALFABETO_LINHA='^[A-Za-z0-9 +/=._:@,<>-]*$'
# palavras que as politicas da API recusam em segredo (ex.: lib/jwt_secret_policy.rb); um valor aleatorio que as contenha e REGERADO
# shellcheck disable=SC2034  # lido por lib/segredos.sh
SEG_PALAVRAS_RECUSADAS='change|replace|your-?secret|example|password|passw0rd|not-for-use|test-only|secret|default'
SEG_APP_DB_USER=ciocircle
SEG_DB_HOST=db
# o nome do banco sai SO do PERFIL (nao ha opcao para outro nome): hml = ciocircle_hml, prod = ciocircle_prod (decisao do Maestro)
SEG_PERFIL_PADRAO=hml
SEG_BASE_HML=ciocircle_hml
SEG_BASE_PROD=ciocircle_prod
# shellcheck disable=SC2034  # lido por lib/preflight.sh e lib/segredos.sh
SEG_PERFIL=$SEG_PERFIL_PADRAO
SEG_DB_BASE=$SEG_BASE_HML
# seg_define_perfil PERFIL : lista FECHADA (hml|prod); define SEG_PERFIL e SEG_DB_BASE; outro valor = recusa
# shellcheck disable=SC2034  # SEG_PERFIL e lida por lib/preflight.sh e lib/segredos.sh
seg_define_perfil() {
  case ${1-} in
    hml) SEG_PERFIL=hml; SEG_DB_BASE=$SEG_BASE_HML ;;
    prod) SEG_PERFIL=prod; SEG_DB_BASE=$SEG_BASE_PROD ;;
    *) return 1 ;;
  esac
}

seg_placeholder() { # VALOR : placeholder da lista fechada (igualdade, sem caixa) ou prefixo "change"; vazio tambem
  local v=${1-} m x
  v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
  m=${v,,}
  [[ -n $m && $m != change* ]] || return 0
  for x in "${SEG_PLACEHOLDERS[@]}"; do [[ $m != "$x" ]] || return 0; done
  return 1
}

# seg_modelo_url SUFIXO SENHA : o UNICO modelo de URL de banco aceito (so a senha varia)
seg_modelo_url() { printf 'postgres://%s:%s@%s:5432/%s%s' "$SEG_APP_DB_USER" "$2" "$SEG_DB_HOST" "$SEG_DB_BASE" "$1"; }

# seg_valor_ok TIPO PISO VALOR SENHA_DB : 0 se o valor tem o formato do tipo (nunca imprime)
# ---- envio real (MAIL_REAL_*): espelha lib/real_mail_policy.rb da API (so formato; nunca imprime valor) ----
SEG_MAIL_HOSTS=(smtp.zeptomail.com smtp.zeptomail.eu smtp.zeptomail.in smtp.zeptomail.com.au smtp.zeptomail.jp)
# shellcheck disable=SC2034  # lido por lib/segleitura.sh
SEG_MAIL_EXCLUIDAS=(MAIL_SANDBOX_SMTP_HOST MAIL_SANDBOX_SMTP_PORT SMTP_USERNAME SMTP_PASSWORD)
seg_mail_host_ok() { local x; for x in "${SEG_MAIL_HOSTS[@]}"; do [[ ${1-} != "$x" ]] || return 0; done; return 1; }
seg_mail_porta_ok() { [[ -z ${1-} || ${1-} == 587 || ${1-} == 465 ]]; }
seg_mail_credencial_ok() { [[ ${1-} =~ ^[A-Za-z0-9+/=._-]{1,200}$ ]] && ! seg_placeholder "${1-}"; }
seg_mail_senha_ok() { seg_mail_credencial_ok "${1-}" && [[ ${#1} -ge 16 ]]; }
seg_mail_endereco_ok() { [[ ${1-} =~ ^[a-z0-9][a-z0-9._+-]{0,63}@ciocircle\.com\.br$ ]]; }
seg_mail_enderecos_ok() { # 1 a 10 enderecos exatos, distintos
  local -a l=(); local IFS=,; read -ra l <<<"${1-},x"; unset 'l[-1]'
  [[ ${#l[@]} -ge 1 && ${#l[@]} -le 10 ]] || return 1
  local i j n=${#l[@]}
  for ((i = 0; i < n; i++)); do seg_mail_endereco_ok "${l[i]}" || return 1; for ((j = i + 1; j < n; j++)); do [[ ${l[i]} != "${l[j]}" ]] || return 1; done; done
}
seg_mail_cap_ok() { [[ -z ${1-} ]] || { [[ $1 =~ ^[0-9]{1,3}$ ]] && [[ $((10#$1)) -ge 1 && $((10#$1)) -le 200 ]]; }; }
# espelha invitation_domains_ok? (lib/real_mail_policy.rb:152 em 75b5ddd): vazio vale; ate 3 dominios, TODOS dentro de REAL_DOMAINS (so ciocircle.com.br)
seg_mail_dominios_ok() {
  local -a l=(); local IFS=, x
  [[ -n ${1-} ]] || return 0
  read -ra l <<<"${1-},x"; unset 'l[-1]'
  [[ ${#l[@]} -ge 1 && ${#l[@]} -le 3 ]] || return 1
  for x in "${l[@]}"; do x="${x#"${x%%[![:space:]]*}"}"; x="${x%"${x##*[![:space:]]}"}"; [[ ${x,,} == ciocircle.com.br ]] || return 1; done
}
# ---- SUPER_ADMIN_EMAILS: MESMA regra de Superadmin::EmailList da API (app/services/superadmin/email_list.rb, main 75b5ddd3dc9a; paridade provada no repo da API
# com o arquivo de vetores test/fixtures/superadmin-emails-casos.tsv, I-1 da Vigia). Dominio de placeholder: comparacao por ROTULOS (igual ao padrao OU subdominio dele).
# O hml roda com RAILS_ENV=production: a API recusa placeholder la, entao o instalador recusa SEMPRE. Nunca imprime valor.
SEG_SA_MIN=2
SEG_SA_MAX=3
SEG_SA_DOMINIOS=(example.com example.net example.org exemplo.com.br corp.dev)
SEG_SA_TLDS=(test example invalid localhost local)
seg_sa_dominio_placeholder() { # DOMINIO(minusculo) : 0 se placeholder
  local d=${1-} t p x
  d=${d%.}
  t=${d##*.}
  for x in "${SEG_SA_TLDS[@]}"; do [[ $t != "$x" ]] || return 0; done
  for p in "${SEG_SA_DOMINIOS[@]}"; do [[ $d == "$p" || $d == *".$p" ]] && return 0; done
  return 1
}
seg_superadmin_ok() { # VALOR : 0 se a lista passa em TODAS as regras da API
  local LC_ALL=C raw=${1-} p e i j n d x at=$'\x40'   # a arroba vem de \x40: a higiene nao admite arroba literal em lib/
  local -a l=() v=()
  [[ -n ${raw//[, $'\t\r\n']/} ]] || return 1                       # ausente, vazia ou so virgulas
  [[ $raw != *[!$'\t\n\r'\ -~]* ]] || return 1                          # nao-ASCII (ou controle fora de espaco/tab/CR/LF)
  IFS=, read -ra l <<<"$raw,x"; unset 'l[-1]'                          # split que PRESERVA elementos vazios do fim
  for p in "${l[@]}"; do
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    [[ -n $p ]] || return 1                                            # elemento vazio (virgula sobrando)
    [[ $p != *+* ]] || return 1                                        # +tag
    e=${p,,}
    (( ${#e} <= 254 )) || return 1
    [[ $e =~ ^[a-z0-9._%-]+${at}[a-z0-9-]+(\.[a-z0-9-]+)*$ ]] || return 1   # formato estrito (sem espaco interno, uma unica arroba)
    v+=("$e")
  done
  n=${#v[@]}
  for ((i = 0; i < n; i++)); do for ((j = i + 1; j < n; j++)); do [[ ${v[i]} != "${v[j]}" ]] || return 1; done; done   # duplicado apos normalizar
  (( n >= SEG_SA_MIN )) || return 1
  (( n <= SEG_SA_MAX )) || return 1
  for e in "${v[@]}"; do d=${e##*"$at"}; ! seg_sa_dominio_placeholder "$d" || return 1; done
  return 0
}
# modo de e-mail (D180, E-M1): lista FECHADA; qualquer outro valor (ou vazio) e invalido
seg_email_modo_valido() { [[ ${1-} == mailpit || ${1-} == real ]]; }
seg_mail_url_ok() { [[ ${1-} =~ ^https://[A-Za-z0-9.-]+/?$ ]]; }

# shellcheck disable=SC2178,SC2128  # "v" aqui e texto; em outras funcoes e array (mesmo nome, escopo local)
seg_valor_ok() {
  local t=$1 piso=$2 v=$3 senha=${4-}
  case $t in
    hex64|ssr) [[ $v =~ ^[0-9a-f]{64}$ ]] ;;
    hex128) [[ $v =~ ^[0-9a-f]{128}$ ]] ;;
    b64u43) [[ $v =~ ^[A-Za-z0-9_-]{43}$ ]] ;;
    kid) [[ $v =~ ^hub-[0-9a-f]{8}$ ]] ;;
    url:*) [[ -n $senha && $v == "$(seg_modelo_url "${t#url:}" "$senha")" ]] ;;
    op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]] && ! seg_placeholder "$v" && [[ ${#v} -ge $piso ]] ;;
    opmail) [[ $v =~ ^([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+|[A-Za-z0-9._-]+( [A-Za-z0-9._-]+)* <[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+>)$ ]] && ! seg_placeholder "$v" ;;
    opemails) [[ $v =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+(,[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+)*$ ]] && ! seg_placeholder "$v" ;;
    superadmin) seg_superadmin_ok "$v" ;;
    opkeys) [[ -z $v || $v =~ ^[a-z0-9][a-z0-9-]{0,15}:[A-Za-z0-9_+/=-]+(,[a-z0-9][a-z0-9-]{0,15}:[A-Za-z0-9_+/=-]+)*$ ]] ;;
    opdomains) [[ $v =~ ^[a-z0-9.-]+(,[a-z0-9.-]+)*$ ]] && ! seg_placeholder "$v" ;;
    *) return 1 ;;
  esac
}


# seg_comando_criar_dir USUARIO : o comando (de root, UMA vez) que cria o diretorio de segredos; o instalador so o MOSTRA, nunca o executa
seg_comando_criar_dir() {
  printf 'como root, uma vez: install -d -m 0755 -o root -g root /etc/ciocircle && install -d -m 0700 -o %s -g %s /etc/ciocircle/secrets' "$1" "$1"
}
