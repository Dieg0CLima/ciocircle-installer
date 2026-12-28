#!/usr/bin/env bash
# CORR-ENS-1: mutantes do preparar (trava, reconferencia numerica, orfaos). Cada mutante altera lib/preparar.sh, roda test/preparar_trava_test.sh e tem de FALHAR;
# o controle (sem mutacao) tem de passar antes e depois, e o sha256 do arquivo e conferido no fim. NUNCA interromper com a arvore mutada (a copia limpa fica em $BAK).
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALVO="$RAIZ/lib/preparar.sh"; BAK="$(mktemp)"; cp -p "$ALVO" "$BAK"; SHA0="$(sha256sum <"$ALVO")"
restaura() { cp -p "$BAK" "$ALVO"; }
trap restaura EXIT
roda() { timeout 250 bash "$RAIZ/test/preparar_trava_test.sh" >/dev/null 2>&1; }
falhas=0
roda || { echo "CONTROLE ANTES: FALHOU"; exit 1; }; echo "controle antes: verde"
mutante() { # NOME ANTIGO NOVO
  python3 - "$ALVO" "$2" "$3" <<'PY' || { echo "$1: PADRAO NAO ENCONTRADO"; falhas=$((falhas + 1)); return; }
import sys
p,a,b=sys.argv[1:4]; s=open(p).read()
if a not in s: sys.exit(1)
open(p,'w').write(s.replace(a,b,1))
PY
  if roda; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  restaura
}
mutante2() { # NOME ANT1 NOV1 ANT2 NOV2 : duas trocas na mesma copia
  python3 - "$ALVO" "$2" "$3" "$4" "$5" <<'PY' || { echo "$1: PADRAO NAO ENCONTRADO"; falhas=$((falhas + 1)); return; }
import sys
p,a,b,c,d=sys.argv[1:6]; s=open(p).read()
if a not in s or c not in s: sys.exit(1)
open(p,'w').write(s.replace(a,b,1).replace(c,d,1))
PY
  if roda; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  restaura
}
mutante M01-sem-trava 'prep_trava || return 1' ':'
mutante2 M02-trava-depois-da-fase-A 'prep_trava || return 1' ':' '  prep_fase_a_sistema
  if [[ ${#PREP_DIF[@]} -gt 0 ]]; then' '  prep_fase_a_sistema
  prep_trava || return 1
  if [[ ${#PREP_DIF[@]} -gt 0 ]]; then'
mutante M03-trava-solta-antes-do-trust '    trust_gravar "$trust" "$fp" "$sha"' '    prep_destrava; trust_gravar "$trust" "$fp" "$sha"'
mutante M10-fd-herdado-por-filho 'prep_ext() { "$@" 7>&-; }' 'prep_ext() { "$@"; }'
mutante M04-reconferencia-so-por-nome '[[ $real == "$esperado" ]] ||' 'true ||'
mutante M05-uid-raiz-fixo-0 '"$PREP_RAIZ_UID:$gid_root $modo"' '"0:$gid_root $modo"'
mutante M06-sem-reconferencia 'prep_reconferir || {' 'true || {'
mutante M07-sem-orfao-dono 'if [[ $o_dono == UNKNOWN || $o_dono =~ ^[0-9]+$ ]]; then' 'if false; then'
mutante M08-trust-sem-conferir '[[ $real == "$PREP_RAIZ_UID 644" ]] ||' 'true ||'
mutante M09-sem-duplicata 'if (( n_nome > 1 || n_uid > 1 || n_gnome > 1 || n_gid > 1 )); then' 'if false; then'
mutante M11-trava-link-aceita 'if [[ -L $lock ]] || { [[ -e $lock ]] && [[ ! -f $lock ]]; }; then' 'if false; then'
mutante M12-trava-modo-nao-conferido 'if [[ $info != "$PREP_RAIZ_UID 600" ]]; then' 'if false; then'
mutante M13-orfao-grupo 'if [[ $o_grupo == UNKNOWN || $o_grupo =~ ^[0-9]+$ ]]; then' 'if false; then'
mutante M14-trava-solta-cedo 'prep_corpo
  rc=$?
  prep_destrava' 'prep_destrava
  prep_corpo
  rc=$?'
mutante M15-orfao-dono-so-numerico 'if [[ $o_dono == UNKNOWN || $o_dono =~ ^[0-9]+$ ]]; then' 'if [[ $o_dono =~ ^[0-9]+$ ]]; then'
mutante M16-orfao-grupo-so-numerico 'if [[ $o_grupo == UNKNOWN || $o_grupo =~ ^[0-9]+$ ]]; then' 'if [[ $o_grupo =~ ^[0-9]+$ ]]; then'
mutante M17-trava-em-tmp 'PREP_TRAVA=/run/ciocircle-preparar.lock' 'PREP_TRAVA=/tmp/ciocircle-preparar.lock'
mutante M18-sem-command-v-flock "command -v flock >/dev/null 2>&1 || { erro 'o preparar exige o comando flock (util-linux)'; return 1; }" ':'
roda || { echo "CONTROLE DEPOIS: FALHOU"; falhas=$((falhas + 1)); } && echo "controle depois: verde"
[[ "$(sha256sum <"$ALVO")" == "$SHA0" ]] || { echo "ARVORE ALTERADA"; falhas=$((falhas + 1)); }
echo "mutantes: $falhas sobrevivente(s)/erro(s)"
[[ $falhas -eq 0 ]]
