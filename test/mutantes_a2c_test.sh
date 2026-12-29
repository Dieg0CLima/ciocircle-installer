#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2015,SC1003
# fatia A2.2, mutantes do envio aberto da hml (lib/segaberto.sh e as 2 chamadas em lib/segleitura.sh e lib/segredos.sh): cada um altera UM trecho, roda test/segaberto_test.sh e tem de FALHAR;
# controle antes/depois verde e sha256 conferido. NUNCA interromper com a arvore mutada (copia limpa em $BAK). "PADRAO NAO ENCONTRADO" = rodada invalida.
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -A BAK=()
ALVOS=(lib/segaberto.sh lib/segleitura.sh lib/segredos.sh)
SHA0="$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)"
for a in "${ALVOS[@]}"; do BAK[$a]="$(mktemp)"; cp -p "$RAIZ/$a" "${BAK[$a]}"; done
restaura() { local a; for a in "${ALVOS[@]}"; do cp -p "${BAK[$a]}" "$RAIZ/$a"; done; }
trap restaura EXIT
roda() { timeout 280 bash "$RAIZ/test/segaberto_test.sh" >/dev/null 2>&1; }
falhas=0
roda || { echo "CONTROLE ANTES: FALHOU"; exit 1; }; echo "controle antes: verde"
mutante() { # NOME ARQUIVO ANTIGO NOVO [ANTIGO2 NOVO2] (as trocas valem JUNTAS; cada padrao casa EXATAMENTE 1 vez)
  python3 - "$RAIZ/$2" "${@:3}" <<'PY' || { echo "$1: PADRAO NAO ENCONTRADO"; falhas=$((falhas + 1)); restaura; return; }
import sys
p=sys.argv[1]; pares=sys.argv[2:]; s=open(p).read()
for a,b in zip(pares[0::2],pares[1::2]):
    if s.count(a)!=1: sys.exit(1)
    s=s.replace(a,b,1)
open(p,'w').write(s)
PY
  if roda; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  restaura
}
B=lib/segaberto.sh; L=lib/segleitura.sh; G=lib/segredos.sh
mutante M01-from-sufixo-sem-ponto $B $'sub=\'(hml\\.)?\'' $'sub=\'(hml)?\''
mutante M02-from-qualquer-subdominio $B $'sub=\'(hml\\.)?\'' $'sub=\'([a-z0-9.]+\\.)?\''
mutante M03-from-sem-ancora-final $B $'ciocircle\\.com\\.br$ ]]' $'ciocircle\\.com\\.br ]]'
mutante M04-from-troca-em-vez-de-acrescentar $B $'sub=\'(hml\\.)?\'' $'sub=\'hml\\.\''
mutante M05-scope-qualquer-valor $B $'seg_ab_scope_ok() { [[ ${1-} == any-homologacao ]]; }' $'seg_ab_scope_ok() { [[ -n ${1-} ]]; }'
mutante M06-scope-sem-caixa $B $'seg_ab_scope_ok() { [[ ${1-} == any-homologacao ]]; }' $'seg_ab_scope_ok() { [[ ${1,,} == any-homologacao ]]; }'
mutante M07-purge-sem-caixa $B $'seg_ab_purge_ok() { [[ ${1-} == sim ]]; }' $'seg_ab_purge_ok() { [[ ${1,,} == sim ]]; }'
mutante M08-purge-qualquer-valor $B $'seg_ab_purge_ok() { [[ ${1-} == sim ]]; }' $'seg_ab_purge_ok() { [[ -n ${1-} ]]; }'
mutante M09-teto-aceita-zero-a-esquerda $B $'^([1-9][0-9]{0,2}|1000)$' $'^([0-9]{1,3}|1000)$'
mutante M10-teto-aceita-1001-a-9999 $B $'^([1-9][0-9]{0,2}|1000)$' $'^([1-9][0-9]{0,3})$'
mutante M11-teto-aceita-vazio $B $'[[ ${1-} != *$\'\\n\'* && ${1-} =~ ^([1-9][0-9]{0,2}|1000)$ ]]' $'[[ -z ${1-} ]] || [[ ${1-} != *$\'\\n\'* && ${1-} =~ ^([1-9][0-9]{0,2}|1000)$ ]]'
mutante M12-prod-aceita-scope $B $'for k in MAIL_REAL_RECIPIENT_SCOPE HML_PURGE_CONFIRMED; do' $'for k in HML_PURGE_CONFIRMED; do'
mutante M13-prod-aceita-purge $B $'for k in MAIL_REAL_RECIPIENT_SCOPE HML_PURGE_CONFIRMED; do' $'for k in MAIL_REAL_RECIPIENT_SCOPE; do'
mutante M14-scope-em-mailpit-passa $B $'if [[ ${SEG_EMAIL_MODO-} != real ]]; then erro \'INVALIDA: api.env: MAIL_REAL_RECIPIENT_SCOPE' $'if false; then erro \'INVALIDA: api.env: MAIL_REAL_RECIPIENT_SCOPE'
mutante M15-purge-sem-validar $B $'if [[ -n ${_ab[HML_PURGE_CONFIRMED]+x} ]] && ! seg_ab_purge_ok' $'if false && ! seg_ab_purge_ok'
mutante M16-teto-presente-nao-validado $B $'if [[ -n ${_ab[$k]+x} ]] && ! seg_ab_teto_ok "${_ab[$k]}"; then' $'if false; then'
mutante M17-aberto-sem-exigir-teto-participe $B $'[[ -n ${_ab[$SEG_TETO_PARTICIPE]+x} ]] || { erro "FALTA' $'true || { erro "FALTA'
mutante M18-aberto-sem-exigir-teto-codigo $B $'[[ -n ${_ab[$SEG_TETO_CODIGO]+x} ]] || { erro "FALTA' $'true || { erro "FALTA'
mutante M19-participe-limite-20 $B $'${_ab[$SEG_TETO_PARTICIPE]} > 19 ))' $'${_ab[$SEG_TETO_PARTICIPE]} > 20 ))'
mutante M20-codigo-limite-11 $B $'${_ab[$SEG_TETO_CODIGO]} > 10 ))' $'${_ab[$SEG_TETO_CODIGO]} > 11 ))'
mutante M21-cap-minimo-9 $B $'(( 10#${_ab[MAIL_REAL_DAILY_CAP]} < 10 ))' $'(( 10#${_ab[MAIL_REAL_DAILY_CAP]} < 9 ))'
mutante M22-cap-sem-checar $B $'(( 10#${_ab[MAIL_REAL_DAILY_CAP]} < 10 ))' $'(( 10#${_ab[MAIL_REAL_DAILY_CAP]} < 0 ))'
mutante M23-erro-do-teto-ecoa-o-valor $B $'(inteiro decimal de 1 a 1000, sem zero a esquerda)"' $'(inteiro decimal de 1 a 1000, valor ${_ab[$k]})"'
mutante M24-nome-do-teto-participe-errado $B $'SEG_TETO_PARTICIPE=MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP' $'SEG_TETO_PARTICIPE=MAIL_TRIGGER_DAILY_PARTICIPE_PER_IPX'
mutante M25-nome-do-teto-codigo-errado $B $'SEG_TETO_CODIGO=MAIL_TRIGGER_DAILY_CODE_PER_IP' $'SEG_TETO_CODIGO=MAIL_TRIGGER_DAILY_CODE_PER_IPX'
mutante M31-from-hml-vale-em-prod lib/segaberto.sh $'[[ ${SEG_PERFIL-} == hml ]] && sub=\'(hml\\.)?\'' $'sub=\'(hml\\.)?\''
mutante M32-from-hml-so-se-perfil-nao-prod lib/segaberto.sh $'[[ ${SEG_PERFIL-} == hml ]] && sub' $'[[ ${SEG_PERFIL-} != hml ]] && sub'
mutante M33-purge-sem-exigir-hub-ambiente lib/segaberto.sh $'if [[ -n ${_ab[HML_PURGE_CONFIRMED]+x} && ${_ab[HUB_AMBIENTE]-} != homologacao ]]; then' $'if false; then'
mutante M34-purge-aceita-qualquer-hub-ambiente lib/segaberto.sh $'${_ab[HUB_AMBIENTE]-} != homologacao ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando' $'${_ab[HUB_AMBIENTE]-} == "" ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando'
mutante M35-hub-ambiente-exigido-sem-purge lib/segaberto.sh $'if [[ -n ${_ab[HML_PURGE_CONFIRMED]+x} && ${_ab[HUB_AMBIENTE]-} != homologacao ]]; then' $'if [[ ${_ab[HUB_AMBIENTE]-} != homologacao ]]; then'
mutante M36-hub-ambiente-sem-caixa lib/segaberto.sh $'${_ab[HUB_AMBIENTE]-} != homologacao ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando' $'${_ab[HUB_AMBIENTE],,} != homologacao ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando'
mutante M37-hub-ambiente-aceita-espaco-nas-pontas lib/segaberto.sh $'${_ab[HUB_AMBIENTE]-} != homologacao ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando' $'${_ab[HUB_AMBIENTE]-} != *homologacao* ]]; then\n      erro \'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando'
mutante M38-from-aceita-hml-com-ou-sem-ponto $B $'sub=\'(hml\\.)?\'' $'sub=\'(hml\\.?)?\''
mutante M26-segleitura-usa-o-validador-antigo $L $'seg_ab_from_ok "${A[MAIL_REAL_FROM]-}"' $'seg_mail_endereco_ok "${A[MAIL_REAL_FROM]-}"'
mutante M27-segleitura-nao-chama-seg_aberto $L $'  seg_aberto A || rc=1\n' $''
mutante M28-hml-grava-participe-20 $G $'MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3"' $'MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=20"'
mutante M29-hml-grava-codigo-100 $G $'MAIL_TRIGGER_DAILY_CODE_PER_IP=10"' $'MAIL_TRIGGER_DAILY_CODE_PER_IP=100"'
mutante M30-tambem-grava-em-prod $G $'if [[ $1 == api.env && $SEG_PERFIL == hml ]]; then out+="MAIL_TRIGGER' $'if [[ $1 == api.env ]]; then out+="MAIL_TRIGGER'
roda || { echo "CONTROLE DEPOIS: FALHOU"; falhas=$((falhas + 1)); } && echo "controle depois: verde"
[[ "$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)" == "$SHA0" ]] || { echo "ARVORE ALTERADA"; falhas=$((falhas + 1)); }
echo "mutantes: $falhas sobrevivente(s)/erro(s)"
[[ $falhas -eq 0 ]]
