#!/usr/bin/env bash
# Mutantes da fatia F1 (install.sh entradas e janela): cada um e uma copia TEMPORARIA com UMA falha plantada; o teste que protege tem de REPROVAR.
# Mutante que sobrevive = teste cego = falha. So roda na cadeia oficial; a arvore real nunca e alterada (hash antes = depois). RECUSA root.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
if [[ $EUID == 0 ]]; then printf 'erro: os mutantes da F1 nao rodam como root\n' >&2; exit 2; fi

hash_arvore() { (find lib bin test trust releases -type f -print0; printf '%s\0' README.md .gitignore tlds-reservados.txt install.sh) | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1; }
ANTES="$(hash_arvore)"
MORTOS=0; VIVOS=0; N=0; SEM_ALVO=0
CP=
J=lib/janela.sh; E=lib/entradas.sh; I=install.sh
TH=higiene_test.sh; TJ=janela_test.sh; TS=janela_sinais_test.sh; TR=janela_remocao_test.sh; TE=entradas_test.sh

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

# ---- cliente docker: ambiente, PATH, --config, --context (C-F1-1, C-F1-4) ----
f01() { mut $J 'PATH="$JAN_BIN" "$JAN_BIN/docker"' 'PATH="$PATH" "$JAN_BIN/docker"'; }
f02() { mut $J '--config "$cfg" --context default' '--config "$cfg"'; }
f03() { mut $J 'case $nome in DOCKER_*|COMPOSE_*|' 'case $nome in COMPOSE_*|'; }
f04() { mut $J 'DOCKER_*|COMPOSE_*|INSTALADOR_*|' 'DOCKER_*|COMPOSE_*|'; }
f05() { mut $J 'DOCKER_*|COMPOSE_*|INSTALADOR_*|' 'DOCKER_*|INSTALADOR_*|'; }
f06() { mut $J 'ln -s -- "$real_docker" "$JAN_BIN/docker"' 'ln -s -- "$real_docker" "$JAN_BIN/docker"; ln -s -- "$(dirname "$real_docker")/docker-credential-fake" "$JAN_BIN/docker-credential-fake"'; }
f07() { mut $J '--docker-config "$JAN_DIR"' '--docker-config "$JAN_BASE"'; }
f08() { mut $J 'jcmd "$JAN_DIR" pull "$ref"' 'jcmd "$JAN_BASE" pull "$ref"'; }
f09() { mut $J '"$JAN_DIR" logout ghcr.io' '"$JAN_BASE" logout ghcr.io'; }
# ---- token: so pela entrada padrao, formato, terminal, gancho, esquecer (C-F1-2, C-F1-3, L-F1) ----
f10() { mut $J 'login ghcr.io -u "$ENT_CONTA" --password-stdin >/dev/null 2>&1 &' 'login ghcr.io -u "$ENT_CONTA" -p "$JAN_TOK" >/dev/null 2>&1 &'; }
f11() { mut $J 'printf '"'"'%s'"'"' "$JAN_TOK" | jdocker' 'printf '"'"'%s'"'"' "x" | jdocker'; }
f12() { mut $J 'login ghcr.io -u "$ENT_CONTA" --password-stdin >/dev/null 2>&1 &' 'login ghcr.io -u "$ENT_CONTA" --password-stdin >/dev/null &'; }
f13() { mut $J '[[ $JAN_TOK =~ ^[A-Za-z0-9_-]{20,255}$ ]] ||' 'true ||'; }
f14() { mut $J '  recusa_xtrace || return 2' '  true'; }
f15() { mut $J 'if [[ ! -t 0 || -f /dev/stderr ]]; then' 'if false; then'; }
f16() { mut $J '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_TOKEN_ARQ-} ]]' '[[ -n ${INSTALADOR_TOKEN_ARQ-} ]]'; }
f17() { mut $J "janela_esquecer() { JAN_TOK=''; unset JAN_TOK; }" "janela_esquecer() { JAN_TOK=''; }"; }
# ---- credencial fora do diretorio, restos, remocao (C-F1-1 Vigia, C-F1-3, C-F1-4, C-F1-7) ----
f21() { mut $J " || grep -Eq '\"(credsStore|credHelpers)\"' \"\$JAN_DIR/config.json\"" ''; }
f22() { mut $J '[[ $n == janela.* ]]' '[[ $n == janela.NUNCA ]]'; }
f23() { mut $J "elif [[ \$n == config.json ]]; then" "elif [[ \$n == config.json.NUNCA ]]; then"; }
f24() { mut $J 'if ! janela_restos "$JAN_BASE" "$JAN_DIR"; then janela_limpar; return 2; fi' 'true'; }
f25() { mut $J 'REVOGUE o token no GitHub agora' 'apague'; }
f27() { mut $J 'rmdir -- "$d" 2>/dev/null ||' 'rm -rf -- "$d" 2>/dev/null ||'; }
f28() { mut $J '${d%/*} != "$JAN_BASE" ||' ''; }
f29() { mut $J '! ${d##*/} =~ ^janela\.[A-Za-z0-9]{6}$' 'false'; }
f30() { mut $J '|| -L $d ||' '||'; }
f31() { mut $J 'rm -f -- "$d/config.json" ||' 'true ||'; }
f32() { mut $J '[[ $d != /* ||' '[[ $d != /nunca ||'; }
f33() { mut $J '[[ -n $d ]] || return 0' 'd=${d:-$JAN_BASE}'; }
# ---- ordem, logout, pull, RepoDigests (C-F1-5, S-F1-1, C-F1-9) ----
f35() { mut $J 'if (( JAN_LOGADO == 1 )); then
    jdocker "$JAN_DIR" logout' 'if (( JAN_LOGADO == 7 )); then
    jdocker "$JAN_DIR" logout'; }
f36() { mut $J 'janela_fechar || { janela_remover_bin; return 1; }' 'janela_fechar'; }
f38() { mut $J 'if (( rc != 0 )); then janela_limpar; erro "o download' 'if false; then janela_limpar; erro "o download'; }
f39() { mut $J 'if (( rc != 0 )); then janela_limpar; erro '"'"'a verificacao' 'if false; then janela_limpar; erro '"'"'a verificacao'; }
f40() { mut $J '[[ $linha == "$ref" ]]' '[[ $linha == *"$ref"* ]]'; }
f41() { mut $J '(( achou == 1 )) ||' 'true ||'; }
f42() { mut $J '@$digest"' ':latest"'; }
f43() { mut $J '    refs+=("$ref")' '    :'; }
# ---- sinais e processo em segundo plano (C-F1-2 da Vigia) ----
f44() { mut $J "trap 'janela_sinal 15' TERM" ':'; }
f45() { mut $J "trap 'janela_sinal 2' INT" ':'; }
f46() { mut $J "trap 'janela_sinal 1' HUP" ':'; }
f47() { mut $J 'if (( mudo == 1 )); then "$@" >/dev/null 2>&1 & else "$@" & fi' 'if (( mudo == 1 )); then "$@" >/dev/null 2>&1; else "$@"; fi'; }
f48() { mut $J '    janela_matar -TERM' '    :'; }
f49() { mut $J 'for c in $(pgrep -P "$1" 2>/dev/null); do janela_arvore "$c"; done' ':'; }
f51() { mut $J 'exit $((128 + $1))' 'exit 1'; }
f52() { mut $J '    jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 ||' '    true ||'; }
f66() { mut $J 'env -u INSTALADOR_TESTE -u TRUST_ENTRADA -u INSTALADOR_TOKEN_ARQ' 'env -u INSTALADOR_TESTE -u TRUST_ENTRADA'; }
f67() { mut $J 'env -u INSTALADOR_TESTE -u TRUST_ENTRADA -u INSTALADOR_TOKEN_ARQ' 'env -u TRUST_ENTRADA -u INSTALADOR_TOKEN_ARQ'; }
# ---- entradas (validadores, prefixos, root) ----
f53() { mut $E '^[A-Za-z0-9][A-Za-z0-9-]{0,38}$' '^[A-Za-z0-9@.][A-Za-z0-9@.-]{0,38}$'; }
f54() { mut $E '${ENT_SAIDA#"$ENT_SRV"/saida/}' '${ENT_SAIDA##*/}'; }
f55() { mut $E '[[ $real_repo == "$aqui" ]] ||' 'true ||'; }
f56() { mut $E '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 ]] || { erro '"'"'entrada invalida: TRUST_ENV' 'true || { erro '"'"'entrada invalida: TRUST_ENV'; }
f57() { mut $E '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_SRV-} ]]' '[[ -n ${INSTALADOR_PREFIXO_SRV-} ]]'; }
f58() { mut $E 'input_conta_maquina "$ENT_CONTA" || return 2' 'true'; }
f59() { mut $E 'verify_tag_regex "$ENT_TAG" || return 2' 'true'; }
f60() { mut $E "printf 'tag: ok" "printf 'tag=\$ENT_TAG: ok"; }
f61() { mut $E '[[ $EUID != 0 ]] ||' 'true ||'; }
f62() { mut $J '[[ $EUID != 0 ]] ||' 'true ||'; }
f63() { mut $I '  entradas|janela)' '  entradasX|janelaX)'; }
f64() { mut $J 'trust_ler "$ENT_TRUST" ||' 'true ||'; }
f65() { mut $J "[[ \$info == \"\$UID 700\" ]] ||" 'true ||'; }

# ---- guarda de lista fechada do cliente docker (L-12 do higiene_test.sh): so lib/janela.sh, so pela porta unica, so subcomando literal ----
anexa() { printf '%s\n' "$2" >>"$CP/$1"; }
g01() { anexa lib/preflight.sh 'docker pull x'; }
g02() { anexa lib/segredos.sh 'jdocker "$X" pull y'; }
g03() { mut $J 'jcmd "$JAN_DIR" pull "$ref"' 'jcmd "$JAN_DIR" "$verbo" "$ref"'; }
g04() { mut $J 'jdocker() { jcmd' 'jx() { jcmd'; }
g05() { mut $J 'jdocker "$JAN_DIR" logout ghcr.io' 'jdocker "$JAN_DIR" "log""out" ghcr.io'; }
g06() { mut $J 'janela_esquecer() {' $'jdocker "$JAN_DIR" push x\njanela_esquecer() {'; }
g07() { mut $J 'jcmd() {' $'jcmd() {\n  : "$JAN_BIN/docker" --config'; }
g08() { mut $J 'image inspect' 'image prune'; }
g09() { mut $J 'image inspect' 'image rm'; }
g10() { mut $J 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 ||' 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1; jdocker "$JAN_DIR" push x ||'; }
g11() { mut $J 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 ||' 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 && jdocker "$JAN_DIR" push x ||'; }
g12() { mut $J 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 ||' 'jdocker "$JAN_DIR" logout ghcr.io >/dev/null 2>&1 | jdocker "$JAN_DIR" push x ||'; }
g13() { mv "$CP/lib/janela.sh" "$CP/lib/janela2.sh"; }
f68() { mut $J " && \$c != '{\"currentContext\":\"default\"}'" ''; }
f69() { mut $J "if [[ \$c != '{}' && \$c != '{\"currentContext\":\"default\"}' ]]; then" 'if false; then'; }
f70() { mut $J "if [[ \$c != '{}' && \$c != '{\"currentContext\":\"default\"}' ]]; then" 'if [[ $c == *auths* || $c == *credsStore* || $c == *credHelpers* || $c == *proxies* ]]; then'; }
f71() { mut $J 'c="$(<"$f")" || c=x' 'c="$(head -1 "$f")" || c=x'; }
f72() { mut $J "if [[ -f \$f && ! -L \$f ]]; then c=" "if [[ -f \$f ]]; then c="; }
f73() { mut $J '[[ -n $home_real && $home_real == "$srv_home" ]] ||' 'true ||'; }
f74() { mut $J 'home_real="$(cd -P -- "${HOME-}" 2>/dev/null && pwd -P)"' 'home_real="${HOME-}"'; }
f75() { mut $J '[[ -n $home_real && $home_real == "$srv_home" ]] ||' '[[ -n $home_real && -n $srv_home ]] ||'; }
f76() { mut $J "  trap 'janela_sinal 3' QUIT" ''; }
f77() { mut $J "  trap 'janela_sinal 13' PIPE" ''; }
f78() { mut $J 'janela_rodar env -u INSTALADOR_TESTE' 'env -u INSTALADOR_TESTE'; }
f79() { mut $J '    janela_matar -KILL' '    :'; }
f80() { mut $J 'mkdir -m 700 -- "$ENT_SAIDA"' 'mkdir -m 755 -- "$ENT_SAIDA"'; }

roda F01 $TJ f01; roda F02 $TJ f02; roda F03 $TJ f03; roda F04 $TJ f04; roda F05 $TJ f05; roda F06 $TJ f06; roda F07 $TJ f07; roda F08 $TJ f08; roda F09 $TJ f09
roda F10 $TJ f10; roda F11 $TJ f11; roda F12 $TJ f12; roda F13 $TJ f13; roda F14 $TJ f14; roda F15 $TJ f15; roda F16 $TJ f16; roda F17 $TJ f17
roda F21 $TJ f21; roda F22 $TJ f22; roda F23 $TJ f23; roda F24 $TJ f24; roda F25 $TJ f25
roda F27 $TR f27; roda F28 $TR f28; roda F29 $TR f29; roda F30 $TR f30; roda F31 $TR f31; roda F32 $TR f32; roda F33 $TR f33
roda F35 $TJ f35; roda F36 $TJ f36; roda F38 $TJ f38; roda F39 $TJ f39; roda F40 $TJ f40; roda F41 $TJ f41; roda F42 $TJ f42; roda F43 $TJ f43
roda F44 $TS f44; roda F45 $TS f45; roda F46 $TS f46; roda F47 $TS f47; roda F48 $TS f48; roda F49 $TS f49; roda F51 $TS f51; roda F52 $TJ f52
roda F53 $TE f53; roda F54 $TE f54; roda F55 $TE f55; roda F56 $TE f56; roda F57 $TE f57; roda F58 $TE f58; roda F59 $TE f59; roda F60 $TE f60; roda F61 $TJ f61; roda F62 $TJ f62; roda F63 $TE f63
roda F66 $TJ f66; roda F67 $TJ f67; roda F64 $TJ f64; roda F65 $TJ f65
roda G01 $TH g01; roda G02 $TH g02; roda G03 $TH g03; roda G04 $TH g04; roda G05 $TH g05; roda G06 $TH g06; roda G07 $TH g07; roda G08 $TH g08; roda G09 $TH g09; roda G10 $TH g10; roda G11 $TH g11; roda G12 $TH g12; roda G13 $TH g13
roda F68 $TJ f68; roda F69 $TJ f69; roda F70 $TJ f70; roda F78 $TS f78; roda F79 $TS f79; roda F80 $TJ f80; roda F76 $TS f76; roda F77 $TS f77; roda F73 $TJ f73; roda F74 $TJ f74; roda F75 $TJ f75; roda F71 $TJ f71; roda F72 $TJ f72
assert_eq "" "${SO_ALVO-}${SO_MUTANTE-}" "contagem OFICIAL: SO_ALVO e SO_MUTANTE (modos de desenvolvimento) nao podem estar definidos"
assert_eq 86 "$N" "86 mutantes da fatia F1 executados"
assert_eq 86 "$MORTOS" "86 mortos"
assert_eq 0 "$VIVOS" "0 sobreviventes"
assert_eq 0 "$SEM_ALVO" "0 mutantes sem alvo"
assert_eq "$ANTES" "$(hash_arvore)" "a arvore real ficou intacta (hash antes = depois)"
printf 'MUTANTES: %d executados, %d mortos, %d sobreviveram, %d sem alvo\n' "$N" "$MORTOS" "$VIVOS" "$SEM_ALVO"
resumo
