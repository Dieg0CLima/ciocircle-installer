#!/usr/bin/env bash
# Mutantes da fatia E: cada um e uma copia TEMPORARIA com UMA falha plantada (as camadas redundantes sao removidas JUNTAS); o teste que protege tem de REPROVAR.
# Mutante que sobrevive = teste cego = falha. A arvore real nunca e alterada (hash conferido antes e depois).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1

hash_arvore() { (find lib bin test trust releases -type f -print0; printf '%s\0' README.md .gitignore tlds-reservados.txt) | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1; }
ANTES="$(hash_arvore)"
MORTOS=0; VIVOS=0; N=0; SEM_ALVO=0
CP=

mut() {
  local f="$CP/$1" c
  c="$(cat "$f"; printf x)"; c=${c%x}
  [[ $c == *"$2"* ]] || { SEM_ALVO=$((SEM_ALVO + 1)); falha "mutante $ID sem alvo em $1"; return 1; }
  c=${c/"$2"/"$3"}
  printf '%s' "$c" >"$f"
}
roda() {
  ID=$1; local teste=$2 fn=$3 saida
  if [[ -n ${SO_MUTANTE-} && $ID != "$SO_MUTANTE" ]]; then return; fi
  N=$((N + 1))
  CP="$TMPT/m.$N"; cp -a "$RAIZ" "$CP"; rm -rf -- "$CP/.git"
  if ! "$fn"; then VIVOS=$((VIVOS + 1)); return; fi
  if [[ ${SO_ALVO-} == 1 ]]; then MORTOS=$((MORTOS + 1)); return; fi  # so confere que o alvo da mutacao existe (nao roda o teste)
  saida="$(cd "$CP" && INSTALADOR_RAIZ="$CP" timeout 300 bash "test/$teste" 2>&1)"; local rc=$?
  afirma
  if (( rc != 0 )); then MORTOS=$((MORTOS + 1)); else VIVOS=$((VIVOS + 1)); falha "SOBREVIVEU $ID ($teste): ${saida: -200}"; fi
}

m280() { mut lib/segredos.sh $'  recusa_xtrace || return 2\n' $'  recusa_xtrace; set -x\n'; }
m281() { mut lib/preflight.sh 'if docker compose version >/dev/null 2>&1' 'if docker compose ps >/dev/null 2>&1'; }
m282() { mut lib/segleitura.sh 'SEG_USUARIO_PADRAO=ciocircle' 'SEG_USUARIO_PADRAO=ciocircle@host'; }
m283() { mut lib/segleitura.sh 'if [[ ${INSTALADOR_TESTE-} == 1 && -n ${ref-} ]]; then' 'if [[ -n ${ref-} ]]; then'; }
THI=higiene_test.sh
TAN=ancora_nao_grava_test.sh
m334() { mut lib/preflight.sh 'if docker compose version >/dev/null 2>&1' 'if docker --context x compose ps >/dev/null 2>&1'; }
m327() { mut lib/segleitura.sh $'  if [[ -n ${P[MAIL_REAL_DELIVERY]+x} ]]; then erro' $'  if false; then erro'; }
m328() { mut lib/segleitura.sh $'  if [[ ${P[HUB_AMBIENTE]-} == homologacao ]]; then erro' $'  if false; then erro'; }
m329() { mut lib/segleitura.sh $'  [[ $SEG_PERFIL == prod ]] || return 0\n  seg_ler' $'  [[ $SEG_PERFIL != prod ]] || return 0\n  seg_ler'; }
m330() { mut lib/segleitura.sh $'  if [[ -n ${P[MAIL_REAL_DELIVERY]+x} ]]; then erro' $'  if [[ -n ${P[MAIL_REAL_DELIVERY]-} ]]; then erro'; }
m331() { mut lib/segleitura.sh $'  seg_prod_sem_envio_real "$SEG_DIR/api.env" || rc=1\n' $''; }
m332() { mut lib/preflight.sh $'    seg_prod_sem_envio_real "$SEG_DIR/api.env" || pf_falha' $'    seg_prod_sem_envio_real "$SEG_DIR/api.env" && pf_falha'; }
m333() { mut lib/segredos.sh $'      SEG_LIMPAR_MOV+=("$a")\n      if ! mv' $'      if ! mv'; }
m323() { mut lib/segvalores.sh $'[[ ${l[i]} != "${l[j]}" ]] || return 1' $'true'; }
m324() { mut lib/segleitura.sh $'    seg_mail_credencial_ok "${A[MAIL_REAL_SMTP_USERNAME]-}" ||' $'    true ||'; }
m325() { mut lib/segleitura.sh $'    seg_mail_url_ok "${A[APP_PUBLIC_URL]-}" ||' $'    true ||'; }
m326() { mut lib/segvalores.sh $'$((10#$1)) -ge 1 && $((10#$1)) -le 200' $'$1 -ge 1 && $1 -le 200'; }
m335() { mut bin/verificar-release $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    *) exit 2 ;;'; }
m336() { mut install.sh $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    *) exit 2 ;;'; }
m337() { mut bin/verificar-release $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    *) erro "argumento desconhecido: $1"; exit 0 ;;'; }
m338() { mut install.sh $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    *) erro "argumento desconhecido: $1"; exit 0 ;;'; }
m339() { mut bin/verificar-release $'if [[ $1 == --* ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi' $':'; }
m340() { mut install.sh $'if [[ $1 == --* ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi' $':'; }
m341() { mut bin/verificar-release $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    *) erro "argumento desconhecido: $1 $(cat "${TRUST_ENTRADA-/dev/null}" 2>/dev/null)"; exit 2 ;;'; }
m342() { mut lib/preflight.sh $'dir="$(seg_gancho INSTALADOR_PREFIXO_SRV /srv/ciocircle)"' $'dir=/opt/ciocircle'; }
m343() { mut lib/preflight.sh 'if docker compose version >/dev/null 2>&1' 'if docker compose version >/dev/null 2>&1 && docker compose ps >/dev/null 2>&1'; }
m344() { mut lib/preflight.sh 'if docker compose version >/dev/null 2>&1' 'if docker --context x --host y compose version >/dev/null 2>&1'; }
m345() { mut lib/segredos.sh $'|| [[ -f $SEG_DIR/$a && ! -L $SEG_DIR/$a && -n ${SEG_LIMPAR_INO[$a]-} && "$(stat -c %i -- "$SEG_DIR/$a" 2>/dev/null)" == "${SEG_LIMPAR_INO[$a]}" ]]; then' $'|| true; then'; }
m346() { mut lib/segredos.sh $'SEG_LIMPAR_INO[$a]="$(stat -c %i -- "${TMP[$a]}")" || { falhou=$a; break; }' $'SEG_LIMPAR_INO[$a]=0'; }
m347() { mut lib/verify.sh $'trust_digitado \'sha256 do cosign.pub\' "$pubsha" || return 1; fi\n' $'trust_digitado \'sha256 do cosign.pub\' "$pubsha" || return 1; fi\n  trust_gravar "$arquivo" "$fp" "$pubsha" || true\n'; }
m348() { mut lib/preflight.sh 'if docker compose version >/dev/null 2>&1' 'if docker compose version; docker compose ps'; }
m349() { mut lib/segredos.sh $'[[ -f $SEG_DIR/$a && ! -L $SEG_DIR/$a && -n ${SEG_LIMPAR_INO[$a]-} && "$(stat -c %i --' $'[[ -n ${SEG_LIMPAR_INO[$a]-} && "$(stat -L -c %i --'; }
m350() { mut lib/segredos.sh $'"$(stat -c %i -- "$SEG_DIR/$a" 2>/dev/null)" == "${SEG_LIMPAR_INO[$a]}"' $'"$(stat -c %i -- "$SEG_DIR/$a" 2>/dev/null || echo "${SEG_LIMPAR_INO[$a]}")" == "${SEG_LIMPAR_INO[$a]}"'; }
m316() { mut lib/verify.sh $'then TRUST_GUARDADA=1; return 0; fi' $'then return 0; fi'; }
m317() { mut lib/segvalores.sh $'prod) SEG_PERFIL=prod; SEG_DB_BASE=$SEG_BASE_PROD ;;' $'prod) SEG_PERFIL=prod; SEG_DB_BASE=$SEG_BASE_HML ;;'; }
m318() { mut lib/segvalores.sh $'    *) return 1 ;;\n  esac\n}\n' $'    *) SEG_PERFIL=${1-}; SEG_DB_BASE=ciocircle_${1-} ;;\n  esac\n}\n'; }
m319() { mut lib/preflight.sh $'seg_define_perfil "$2" || { erro \'perfil invalido (use hml ou prod)\'; return 2; }' $'seg_define_perfil "$2" || true'; }
m320() { mut lib/segvalores.sh $'  [[ ${#l[@]} -ge 1 && ${#l[@]} -le 3 ]] || return 1\n' $'  [[ ${#l[@]} -ge 1 ]] || return 1\n'; }
m321() { mut lib/segvalores.sh $'[[ ${x,,} == ciocircle.com.br ]] || return 1; done' $'true; done'; }
m322() { mut lib/segleitura.sh $'    seg_mail_dominios_ok "${A[INVITATION_RECIPIENT_DOMAINS]-}" ||' $'    true ||'; }
m284() { mut lib/segredos.sh $'  trap seg_sinal INT TERM HUP\n  trap seg_saida EXIT\n' $'  :\n'; }
m285() { mut lib/segredos.sh $'    if ! [[ ${v,,} =~ $SEG_PALAVRAS_RECUSADAS ]]; then GEN=$v; return 0; fi' $'    GEN=$v; return 0'; }
m287() { mut lib/segvalores.sh $'SEG_MAIL_EXCLUIDAS=(MAIL_SANDBOX_SMTP_HOST MAIL_SANDBOX_SMTP_PORT SMTP_USERNAME SMTP_PASSWORD)' $'SEG_MAIL_EXCLUIDAS=()'; }
m288() { mut lib/segvalores.sh $'[[ ${#1} -ge 16 ]]' $'[[ ${#1} -ge 1 ]]'; }
m289() { mut lib/segvalores.sh $'seg_mail_host_ok() { local x; for x in "${SEG_MAIL_HOSTS[@]}"; do [[ ${1-} != "$x" ]] || return 0; done; return 1; }' $'seg_mail_host_ok() { return 0; }'; }
m290() { mut lib/segleitura.sh $'[[ ${A[MAIL_REAL_DELIVERY]} == homologacao ]] || {' $'true || {'; }
m291() { mut lib/segvalores.sh $'seg_mail_endereco_ok() { [[ ${1-} =~ ^[a-z0-9][a-z0-9._+-]{0,63}@ciocircle\\.com\\.br$ ]]; }' $'seg_mail_endereco_ok() { [[ ${1-} == *@* ]]; }'; }
m292() { mut lib/segvalores.sh $'  [[ ${#l[@]} -ge 1 && ${#l[@]} -le 10 ]] || return 1\n' $'  [[ ${#l[@]} -ge 1 ]] || return 1\n'; }
m293() { mut lib/segvalores.sh $'[[ $((10#$1)) -ge 1 && $((10#$1)) -le 200 ]]' $'true'; }
m294() { mut lib/segvalores.sh $'seg_mail_url_ok() { [[ ${1-} =~ ^https://[A-Za-z0-9.-]+/?$ ]]; }' $'seg_mail_url_ok() { [[ ${1-} =~ ^https?://.+$ ]]; }'; }
m295() { mut lib/segleitura.sh $'[[ ${A[HUB_AMBIENTE]-} == homologacao ]] || {' $'true || {'; }
m296() { mut lib/segvalores.sh $'seg_mail_porta_ok() { [[ -z ${1-} || ${1-} == 587 || ${1-} == 465 ]]; }' $'seg_mail_porta_ok() { return 0; }'; }
m297() { mut lib/segleitura.sh $'TICKET_PREVIOUS_PUBLIC_KEYS|opkeys|0' $'TICKET_PREVIOUS_PUBLIC_KEYS|opx|0'; }
m298() { mut lib/segvalores.sh $'install -d -m 0755 -o root -g root /etc/ciocircle && install -d -m 0700 -o %s -g %s /etc/ciocircle/secrets' $'install -d -m 0700 -o %s -g %s /etc/ciocircle /etc/ciocircle/secrets' && mut lib/segvalores.sh $'"$1" "$1"' $'"$1" "$1"'; }
m299() { mut lib/common.sh $'  [[ -n ${INSTALADOR_TESTE+x} ]] || return 0\n  {' $'  return 0\n  {'; }
m300() { mut bin/verificar-release $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    --gravar-trust) shift ;;
    *) erro "argumento desconhecido: $1"; exit 2 ;;'; }
m301() { mut install.sh $'    *) erro "argumento desconhecido: $1"; exit 2 ;;' $'    --gravar-trust) shift ;;
    *) erro "argumento desconhecido: $1"; exit 2 ;;'; }
m302() { mut lib/verify.sh $'if [[ ${TRUST_ESTADO-} == recusada ]]; then motivo=\'a ancora (trust.env) existe mas foi RECUSADA' $'if false; then motivo=\'a ancora (trust.env) existe mas foi RECUSADA'; }
m303() { mut bin/verificar-release $'if [[ ${TRUST_GUARDADA-0} != 1 ]]; then' $'if false; then'; }
m304() { mut lib/ancora.sh $'  [[ ! -L $arquivo && ( ! -e $arquivo || -f $arquivo ) ]] || { erro \'destino da ancora e link ou nao e arquivo comum: recusado\'; return 1; }\n' $''; }
m305() { mut lib/preflight.sh $'  recusa_xtrace || return 2\n  aviso_teste_servidor\n' $'  aviso_teste_servidor\n'; }
m306() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>\\\\-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._\\\\-]+$ ]]'; }
m307() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>?-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._?-]+$ ]]'; }
m308() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>&-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._&-]+$ ]]'; }
m309() { mut lib/verify.sh $'  trust_conferir_i "$@" || rc=$?\n  exec 8>&- 9<&-' $'  trust_conferir_i "$@" || true\n  exec 8>&- 9<&-'; }
TG=segredos_test.sh; TGV=segredos_valores_test.sh; TPF=preflight_test.sh; TA=trust_ancora_ld4_test.sh

m200() { mut install.sh $'$- == *x* ||' $'false ||' && mut lib/common.sh $'$- == *x* ||' $'false ||'; }
m201() { mut install.sh $'${SHELLOPTS-} == *xtrace* ||' $'false ||' && mut lib/common.sh $'${SHELLOPTS-} == *xtrace* ||' $'false ||'; }
m202() { mut install.sh $'|| -n ${BASH_XTRACEFD+x} ]]' $'|| false ]]' && mut lib/common.sh $'|| -n ${BASH_XTRACEFD+x} ]]' $'|| false ]]'; }
m203() { mut lib/segredos.sh $'  recusa_xtrace || return 2\n' $'  :\n'; }
m204() { mut lib/segredos.sh $'      seg_cruzado || return 1\n      printf \'conjunto de segredos ja completo e coerente: nada a fazer\\n\' ;;' $'      seg_gerar_valores || return 1\n      seg_escrever_todos || return 1 ;;' && mut lib/segredos.sh $'      if [[ -e $dest || -L $dest ]]; then falhou=$a; break; fi' $'      if false; then falhou=$a; break; fi'; }
m205() { mut lib/segleitura.sh $'if (( n_aus == 4 )); then SEG_CLASSE=ausente' $'if (( n_aus >= 1 )); then SEG_CLASSE=ausente'; }
m206() { mut lib/segleitura.sh $'elif [[ $falta -eq 0 && $k -gt 0 ]]; then' $'elif [[ $k -gt 0 ]]; then'; }
m207() { mut lib/segredos.sh $'mv -T -n -- "${TMP[$a]}" "$dest"' $'cp -- "${TMP[$a]}" "$dest"' && mut lib/segredos.sh $' || [[ -e ${TMP[$a]} ]]; then' $'; then'; }
m208() { mut lib/segredos.sh $'for a in "${SEG_LIMPAR_MOV[@]}"; do rm -f -- "$SEG_DIR/$a"; done' $'true'; }
m209() { mut lib/segredos.sh $'chmod 600 "$tmp" ||' $'chmod 640 "$tmp" ||'; }
m210() { mut lib/segredos.sh $'    dono="$(stat -c %u -- "$tmp")" || { falhou=$a; break; }\n    [[ $dono == "$(seg_euid)" ]] || { falhou=$a; break; }\n' $'    :\n'; }
m211() { mut lib/segredos.sh $'    chmod 600 "$tmp" || { falhou=$a; break; }\n' $'    :\n'; }
m212() { mut lib/segredos.sh $'  v="$(openssl rand -hex "$1" 2>/dev/null)" || return 1\n  [[ $v =~ ^[0-9a-f]{$(($1 * 2))}$ ]] || return 1\n' $'  v="$(openssl rand -hex "$1" 2>/dev/null)" || true\n' && mut lib/segredos.sh $'      [[ ${SEG_NOVO[${chaves[i]}]} != "${SEG_NOVO[${chaves[j]}]}" ]] || { erro \'geracao repetiu um valor: nada foi escrito\'; return 1; }' $'      :'; }
m213() { mut lib/segredos.sh $'      [[ ${SEG_NOVO[${chaves[i]}]} != "${SEG_NOVO[${chaves[j]}]}" ]] || { erro \'geracao repetiu um valor: nada foi escrito\'; return 1; }' $'      :'; }
m214() { mut lib/segredos.sh $'seg_conteudo "$a" >"$tmp" ||' $'env printf \'%s\' "$(seg_conteudo "$a")" >"$tmp" ||'; }
m215() { mut lib/segleitura.sh $'erro "FALTA: api.env: $T_CHAVE (vazia, placeholder' $'erro "FALTA: api.env: $T_CHAVE valor=$v (vazia, placeholder'; }
m216() { mut lib/segleitura.sh $'erro "FALTA: api.env: $T_CHAVE (vazia, placeholder' $'erro "FALTA: api.env: $T_CHAVE tamanho=${#v} (vazia, placeholder'; }
m217() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>$-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._$-]+$ ]]'; }
m218() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>"\'"\'"\'-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._\'"-]+$ ]]'; }
m219() { mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>#-]*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._#-]+$ ]]'; }
m220() { mut lib/segvalores.sh $'  m=${v,,}' $'  m=$v'; }
m221() { mut lib/segleitura.sh $'  [[ ! -L $f ]] || { erro "$(basename -- "$f"): e link (recusado)"; return 2; }\n' $'  :\n'; }
m222() { mut lib/segleitura.sh $'  [[ $p == "$d" ]] || { erro \'SEGREDOS_DIR tem link em algum componente\'; return 1; }\n' $'  :\n' && mut lib/segleitura.sh $'tipo="$(stat -c \'%u %A\' -- "$pai")"' $'tipo="$(stat -L -c \'%u %A\' -- "$pai")"'; }
m223() { mut lib/segleitura.sh $'  [[ $d == "$prefixo"* && $d != */ ]] || { erro "SEGREDOS_DIR fora da lista permitida (so sob $prefixo)"; return 1; }\n' $'  :\n'; }
m224() { mut lib/segleitura.sh $'    [[ ${tipo#* } != ?????w* && ${tipo#* } != ????????w* ]] || { erro \'um diretorio pai do SEGREDOS_DIR e gravavel por grupo ou outros\'; return 1; }\n' $'    :\n'; }
m225() { mut lib/segleitura.sh $'    [[ ${tipo%% *} == "$paiuid" ]] || { erro \'um diretorio pai do SEGREDOS_DIR nao pertence a root\'; return 1; }\n' $'    :\n'; }
m226() { mut lib/segleitura.sh $'  case $fs in nfs|nfs4|cifs|smb|smb2|fuseblk|fuse|sshfs|9p|afs|ceph) erro \'SEGREDOS_DIR esta em sistema de arquivos remoto (use disco local)\'; return 1 ;; esac\n' $'  :\n'; }
m227() { mut lib/segleitura.sh $'  [[ ${tipo#* } == 700 ]] || { erro \'SEGREDOS_DIR deve ter modo 0700\'; return 1; }\n' $'  :\n'; }
m229() { mut lib/segleitura.sh $'stat -L -c \'%u %a %F %s\' /proc/self/fd/7' $'stat -L -c \'%u %a %F %s\' "$f"' && mut lib/segleitura.sh $'cat <&7 2>/dev/null' $'cat "$f" 2>/dev/null'; }
m230() { mut lib/segredos.sh $'apague os 4 arquivos' $'apague os arquivos'; }
m231() { mut lib/segvalores.sh $'url:*) [[ -n $senha && $v == "$(seg_modelo_url "${t#url:}" "$senha")" ]] ;;' $'url:*) [[ -n $senha ]] ;;'; }
m232() { mut lib/segleitura.sh $'  [[ ${A[PUBLIC_SSR_TOKEN]-} == "${W[NUXT_HUB_SSR_TOKEN]-x}" ]] || { erro \'PUBLIC_SSR_TOKEN (api.env) difere de NUXT_HUB_SSR_TOKEN (web.env)\'; return 1; }\n' $'  :\n'; }
m233() { mut lib/segleitura.sh $'      [[ ${vals[i]} != "${vals[j]}" ]] || { erro \'dois segredos tem o MESMO valor (devem ser todos distintos)\'; return 1; }\n' $'      :\n'; }
m234() { mut lib/segleitura.sh $'if [[ $SEG_PERFIL != prod && -n ${A[MAIL_REAL_DELIVERY]+x} ]]; then' $'if [[ $SEG_PERFIL != prod && -n ${A[MAIL_REAL_DELIVERY]-} ]]; then'; }
m236() { mut lib/segleitura.sh $' || seg_exemplo_igual api.env "$T_CHAVE" "$v" "$raiz"; then' $' ; then'; }
m237() { mut lib/preflight.sh $'    if docker --version >/dev/null 2>&1; then' $'    docker info >/dev/null 2>&1; if docker --version >/dev/null 2>&1; then'; }
m238() { mut lib/preflight.sh $'  raiz="$(raiz_do_instalador)"\n' $'  raiz="$(raiz_do_instalador)"\n  touch "$SEG_DIR_ARG/.pf"\n'; }
m239() { mut lib/preflight.sh $'[[ $kb -ge 7600000 ]]; then pf_ok' $'true; then pf_ok'; }
m240() { mut lib/preflight.sh $'[[ $livre -ge 83886080 ]]; then pf_ok' $'true; then pf_ok'; }
m241() { mut lib/preflight.sh $'if grep -Eq "[:.]${p}[[:space:]]" <<<"$saida"; then' $'if false; then'; }
m242() { mut lib/preflight.sh $'if [[ $outros -gt 0 ]]; then' $'if false; then'; }
m243() { mut lib/segleitura.sh $'  getent passwd -- "$1" >/dev/null 2>&1 ||' $'  true ||'; }
m244() { mut lib/ancora.sh $'if [[ ${info%% *} != "$(trust_uid_ancora)" ]] ||' $'if false ||'; }
m245() { mut lib/ancora.sh $'(( (8#${info#* } & ~8#644) != 0 )); then' $'false; then'; }
m246() { mut lib/ancora.sh $'  [[ -f $f && ! -L $f ]] || return 1\n  exec 6<"$f"' $'  [[ -f $f ]] || return 1\n  exec 6<"$f"'; }
m247() { mut lib/ancora.sh $'if [[ ${INSTALADOR_TESTE-} == 1 && ${INSTALADOR_UID_ANCORA-} =~ ^[0-9]+$ ]]; then' $'if [[ ${INSTALADOR_UID_ANCORA-} =~ ^[0-9]+$ ]]; then'; }
m248() { mut lib/ancora.sh $'  [[ "$EUID" == "$(trust_uid_ancora)" ]] || { erro \'gravar a ancora de confianca exige o dono dela (root): rode so este passo como root\'; return 1; }\n' $'  :\n'; }
m249() { mut lib/ancora.sh $'  chmod 644 "$tmp"\n  mv -T' $'  chmod 600 "$tmp"\n  mv -T'; }
m250() { mut lib/verify.sh $'  trust_conferir_i "$@" || rc=$?\n  exec 8>&- 9<&-\n' $'  trust_conferir_i "$@" || rc=$?\n'; }
m251() { mut lib/verify.sh $'  trust_conferir_i "$@" || rc=$?\n  exec 8>&- 9<&-\n' $'  trust_conferir_i "$@" && exec 8>&- 9<&- || rc=$?\n'; }
m252() { mut lib/verify.sh $'  exec 8>&- 9<&-\n  return "$rc"' $'  exec 8>&- 9<&-\n  return 0'; }
m254() { mut lib/segleitura.sh $'  if [[ ${INSTALADOR_TESTE-} == 1 && -n ${ref-} ]]; then' $'  if [[ -n ${ref-} ]]; then'; }
m255() { mut lib/segleitura.sh $'if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-} && ${INSTALADOR_FERRAMENTAS-} == /* ]]; then' $'if [[ -n ${INSTALADOR_FERRAMENTAS-} && ${INSTALADOR_FERRAMENTAS-} == /* ]]; then'; }
m259() { mut lib/segvalores.sh $'[[ ${#v} -ge $piso ]]' $'true'; }
m260() { mut lib/segvalores.sh $'seg_mail_credencial_ok() { [[ ${1-} =~ ^[A-Za-z0-9+/=._-]{1,200}$ ]] && ! seg_placeholder "${1-}"; }' $'seg_mail_credencial_ok() { [[ ${1-} =~ ^[A-Za-z0-9+/=._-]{1,200}$ ]]; }'; }
m261() { mut lib/segleitura.sh $'    [[ -z ${alvo[$chave]+x} ]] || { erro "$(basename -- "$f"): $chave: chave repetida"; return 2; }\n' $'    :\n'; }
m262() { mut lib/segleitura.sh $'  (( ${#conteudo} == tam )) || { erro "$(basename -- "$f"): contem NUL ou ilegivel (recusado)"; return 2; }\n' $'  :\n'; }
m263() { mut lib/segleitura.sh $'  [[ ! $conteudo =~ [^[:print:]$\'\\n\'] ]] || { erro "$(basename -- "$f"): caracter de controle ou invisivel (recusado)"; return 2; }\n' $'  :\n' && mut lib/segvalores.sh $'SEG_ALFABETO_LINHA=\'^[A-Za-z0-9 +/=._:@,<>-]*$\'' $'SEG_ALFABETO_LINHA=\'^.*$\'' && mut lib/segvalores.sh $'op|opx) [[ $v =~ ^[A-Za-z0-9+/=._-]+$ ]]' $'op|opx) [[ $v =~ ^.+$ ]]'; }
m266() { mut lib/segredos.sh $'hex128) seg_gen_hex 64 || return 1' $'hex128) seg_gen_hex 32 || return 1'; }
m267() { mut lib/segredos.sh $'GEN="hub-$GEN"' $'GEN="Hub-$GEN"'; }
m268() { mut lib/segredos.sh $'dbpass=${SEG_NOVO[\'db.env|APP_DB_PASSWORD\']}' $'dbpass=${SEG_NOVO[\'db.env|POSTGRES_PASSWORD\']}'; }
m269() { mut lib/segredos.sh $'ssr) SEG_NOVO["$T_ARQ|$T_CHAVE"]=${SEG_NOVO[\'api.env|PUBLIC_SSR_TOKEN\']} ;;' $'ssr) SEG_NOVO["$T_ARQ|$T_CHAVE"]=${SEG_NOVO[\'api.env|CPF_INDEX_KEY\']} ;;'; }
m270() { mut lib/segleitura.sh $'  \'api.env|INDICATION_HASH_KEY|hex64|0|lib/indication_keys.rb:10\'\n' $''; }
m271() { mut lib/segleitura.sh $'  \'api.env|CPF_INDEX_KEY|hex64|0|lib/participe_keys.rb:16\'\n' $'  \'api.env|CPF_INDEX_KEY|hex64|0|lib/participe_keys.rb:16\'\n  \'api.env|RAILS_MASTER_KEY|hex64|0|config/deploy.yml:39\'\n'; }

roda M200 $TG m200; roda M201 $TG m201; roda M202 $TG m202; roda M203 $TG m203; roda M204 $TG m204; roda M205 $TG m205
roda M206 $TG m206; roda M207 $TG m207; roda M208 $TG m208; roda M209 $TG m209; roda M210 $TG m210; roda M211 $TG m211
roda M212 $TG m212; roda M213 $TG m213; roda M214 $TG m214; roda M215 $TGV m215; roda M216 $TGV m216; roda M217 $TGV m217
roda M218 $TGV m218; roda M219 $TGV m219; roda M220 $TGV m220; roda M221 $TGV m221; roda M222 $TGV m222; roda M223 $TGV m223
roda M224 $TGV m224; roda M225 $TGV m225; roda M226 $TGV m226; roda M227 $TGV m227; roda M229 $TGV m229; roda M230 $TG m230
roda M231 $TG m231; roda M232 $TG m232; roda M233 $TG m233; roda M234 $TGV m234; roda M236 $TGV m236; roda M237 $TPF m237
roda M238 $TPF m238; roda M239 $TPF m239; roda M240 $TPF m240; roda M241 $TPF m241; roda M242 $TPF m242; roda M243 $TPF m243
roda M244 $TA m244; roda M245 $TA m245; roda M246 $TA m246; roda M247 $TA m247; roda M248 $TA m248; roda M249 $TA m249
roda M250 $TA m250; roda M251 $TA m251; roda M252 $TA m252; roda M254 $TGV m254; roda M255 $TPF m255; roda M259 $TGV m259
roda M260 $TGV m260; roda M261 $TGV m261; roda M262 $TGV m262; roda M263 $TGV m263; roda M266 $TG m266; roda M267 $TG m267
roda M268 $TG m268; roda M269 $TG m269; roda M270 $TG m270; roda M271 $TG m271

roda M284 $TG m284; roda M285 $TG m285; roda M287 $TGV m287; roda M288 $TGV m288; roda M289 $TGV m289; roda M290 $TGV m290; roda M291 $TGV m291; roda M292 $TGV m292; roda M293 $TGV m293; roda M294 $TGV m294; roda M295 $TGV m295; roda M296 $TGV m296; roda M297 $TGV m297; roda M298 $TPF m298; roda M299 $TPF m299; roda M300 $TAN m300; roda M301 $TAN m301; roda M302 $TAN m302; roda M303 $TAN m303; roda M304 $TAN m304; roda M305 $TPF m305; roda M306 $TGV m306; roda M307 $TGV m307; roda M308 $TGV m308; roda M309 $TA m309


roda M335 $TAN m335; roda M336 $TAN m336; roda M337 $TAN m337; roda M338 $TAN m338; roda M339 $TAN m339; roda M340 $TAN m340; roda M341 $TAN m341
roda M342 $TPF m342; roda M343 $THI m343; roda M344 $THI m344; roda M345 $TG m345; roda M346 $TG m346; roda M347 $TAN m347; roda M348 $THI m348; roda M349 $TG m349; roda M350 $TG m350
roda M316 $TAN m316; roda M317 $TG m317; roda M318 $TG m318; roda M319 $TG m319; roda M320 $TGV m320; roda M321 $TGV m321; roda M322 $TGV m322
roda M323 $TGV m323; roda M324 $TGV m324; roda M325 $TGV m325; roda M326 $TGV m326
roda M327 $TG m327; roda M328 $TG m328; roda M329 $TG m329; roda M330 $TG m330; roda M331 $TG m331; roda M332 $TPF m332; roda M333 $TG m333
roda M334 $THI m334
roda M280 $THI m280; roda M281 $THI m281; roda M282 $THI m282; roda M283 $TPF m283
assert_eq "" "${SO_ALVO-}${SO_MUTANTE-}" "contagem OFICIAL: SO_ALVO e SO_MUTANTE (modos de desenvolvimento) nao podem estar definidos"
assert_eq 128 "$N" "128 mutantes da fatia E executados"
assert_eq 128 "$MORTOS" "128 mortos"
assert_eq 0 "$VIVOS" "0 sobreviventes"
assert_eq 0 "$SEM_ALVO" "0 mutantes sem alvo"
assert_eq "$ANTES" "$(hash_arvore)" "a arvore real ficou intacta (hash antes = depois)"
printf 'MUTANTES: %d executados, %d mortos, %d sobreviveram, %d sem alvo\n' "$N" "$MORTOS" "$VIVOS" "$SEM_ALVO"
resumo
