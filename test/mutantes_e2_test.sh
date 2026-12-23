#!/usr/bin/env bash
# Mutantes da fatia E2 (install.sh preparar): cada um e uma copia TEMPORARIA com UMA falha plantada; o teste que protege tem de REPROVAR.
# Mutante que sobrevive = teste cego = falha. So roda na cadeia oficial; a arvore real nunca e alterada (hash antes = depois). RECUSA root.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
if [[ $EUID == 0 ]]; then printf 'erro: os mutantes do preparar nao rodam como root\n' >&2; exit 2; fi

hash_arvore() { (find lib bin test trust releases -type f -print0; printf '%s\0' README.md .gitignore tlds-reservados.txt) | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1; }
ANTES="$(hash_arvore)"
MORTOS=0; VIVOS=0; N=0; SEM_ALVO=0
CP=
TP=preparar_test.sh; TAM=preparar_ambiente_test.sh; TES=preparar_estatico_test.sh; TSEG=segredos_test.sh; SEGL=lib/segredos.sh; ANC=lib/ancora.sh; TH=higiene_test.sh
P=lib/preparar.sh; I=install.sh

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

# ---- estado do sistema (fase A) ----
e01() { mut $P '(( uid >= 1 && uid <= 999 )) ||' 'true ||'; }
e02() { mut $P '[[ $shell == "$PREP_NOLOGIN" ]] ||' 'true ||'; }
e03() { mut $P '[[ $home == /nonexistent ]] ||' 'true ||'; }
e04() { mut $P '[[ $nome_grupo == "$PREP_USUARIO" ]] ||' 'true ||'; }
e05() { mut $P 'if [[ ${#sup[@]} -ne 1 || ${sup[0]-} != docker ]]; then' 'if false; then'; }
e06() { mut $P '[[ -x $PREP_NOLOGIN ]] ||' 'true ||'; }
e07() { mut $P 'getent group docker >/dev/null 2>&1 ||' 'true ||'; }
e08() { mut $P 'if getent group "$PREP_USUARIO" >/dev/null 2>&1; then prep_dif' 'if false; then prep_dif'; }
e09() { mut $P 'if [[ -L $c ]]; then prep_dif' 'if false; then prep_dif'; }
e10() { mut $P 'if [[ ! -d $c ]]; then prep_dif' 'if false; then prep_dif'; }
e11() { mut $P 'if [[ $info != "$dono $grupo $modo" ]]; then' 'if false; then'; }
e12() { mut $P 'if [[ -n $info ]] && (( (8#${info#* } & 8#022) != 0 )); then' 'if false; then'; }
e13() { mut $P '"$PREP_SRV/saida|$PREP_USUARIO|$PREP_USUARIO|750"' '"$PREP_SRV/saida|$PREP_USUARIO|$PREP_USUARIO|700"'; }
e14() { mut $P '"$PREP_SRV/saida|$PREP_USUARIO|$PREP_USUARIO|750"' '"$PREP_SRV/saida|$PREP_USUARIO|$PREP_USUARIO|755"'; }
e15() { mut $P '"$PREP_SRV/home|$PREP_USUARIO|$PREP_USUARIO|700"' '"$PREP_SRV/home|$PREP_USUARIO|$PREP_USUARIO|755"'; }
e16() { mut $P $'    "$PREP_SRV/home/.docker|$PREP_USUARIO|$PREP_USUARIO|700" \\\n' ''; }
e17() { mut $P '"$PREP_ETC/secrets|$PREP_USUARIO|$PREP_USUARIO|700"' '"$PREP_ETC/secrets|$PREP_USUARIO|$PREP_USUARIO|755"'; }
e18() { mut $P '"$PREP_SRV/instalador|$PREP_USUARIO|$PREP_USUARIO|755"' '"$PREP_SRV/instalador|root|root|755"'; }
# ---- clone do root (C-1, S-5) ----
e20() { mut $P 'if prep_sob_srv "$raiz"; then' 'if false; then'; }
e21() { mut $P '|| (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: $f precisa' '|| false; then prep_dif "clone: $f precisa'; }
e22() { mut $P 'if [[ $uid != "$PREP_RAIZ_UID" ]] || (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: $f precisa' 'if (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: $f precisa'; }
e23() { mut $P '[[ $d == "$ate" || $d == / ]] && break' 'break'; }
e24() { mut $P 'if [[ $uid != "$PREP_RAIZ_UID" ]] || (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: o diretorio' 'if (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: o diretorio'; }
# ---- digitacao e ancora ----
e30() { mut $P 'if [[ $v1 != "$v2" ]]; then erro "confirmacao diferente: $rotulo (tentativa $tent de 3)"; continue; fi' ':'; }
e31() { mut $P 'if [[ ! $v1 =~ $re ]]; then erro "formato invalido: $rotulo (tentativa $tent de 3)"; continue; fi' ':'; }
e32() { mut $P 'for tent in 1 2 3; do' 'for tent in 1; do'; }
e33() { mut $P 'if [[ ${#PREP_DIF[@]} -gt 0 ]]; then' 'if false; then'; }
e34() { mut $P 'if [[ $fp == "$TRUST_FP" && $sha == "$TRUST_PUB_SHA" ]]; then PREP_TRUST_EXISTE=1; else' 'if true; then PREP_TRUST_EXISTE=1; else'; }
e35() { mut $P 'trust_gravar "$trust" "$fp" "$sha" ||' 'true ||'; }
e36() { mut $P 'if [[ -e $trust || -L $trust ]]; then erro "PAROU: $trust surgiu' 'if false; then erro "PAROU: $trust surgiu'; }
e37() { mut $P 'if [[ $PREP_USUARIO_AUSENTE == 1 ]]; then' 'if true; then'; }
e38() { mut $P '--no-create-home --home-dir /nonexistent' '--create-home --home-dir /nonexistent'; }
e39() { mut $P 'install -d -m "0$modo" -o "$dono" -g "$grupo" -- "$c"' 'install -d -o "$dono" -g "$grupo" -- "$c"'; }
e40() { mut $P '--shell "$PREP_NOLOGIN" -G docker' '--shell /bin/bash -G docker'; }
e41() { mut $P '-G docker "$PREP_USUARIO"' '"$PREP_USUARIO"'; }
e42() { mut lib/ancora.sh 'chmod 644' 'chmod 666'; }
# ---- root de verdade e ganchos ---- (o rastro nao tem mutante proprio: a guarda do topo do install.sh e o env -i que o descarta sao camadas redundantes, mutacao equivalente)
e50() { mut $P 'if [[ $uid == 0 && $euid == 0 ]]; then return 0; fi' 'if [[ $uid == 0 || $euid == 0 ]]; then return 0; fi'; }
e51() { mut $P 'if [[ $teste == 1 && $uid != 0 && $hook == 0 ]]; then return 0; fi' 'if [[ $teste == 1 && $hook == 0 ]]; then return 0; fi'; }
e52() { mut $P '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_SRV-} ]]' '[[ ${INSTALADOR_TESTE-} == 1 && -n ${INSTALADOR_PREFIXO_SRV-} ]]'; }
e53() { mut $P '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_ETC-} ]]' '[[ -n ${INSTALADOR_PREFIXO_ETC-} ]]'; }
# ---- ambiente do preparar (install.sh) ----
a01() { mut $I 'builtin exec /usr/bin/env -i "${PREP_LISTA[@]}"' 'builtin exec /usr/bin/env "${PREP_LISTA[@]}"'; }
a02() { mut $I '  [[ $- == *p* ]] ||' '  true ||'; }
a03() { mut $I $'  PATH=/usr/sbin:/usr/bin:/sbin:/bin\n  if [[ ${INSTALADOR_REEXEC-}' $'  if [[ ${INSTALADOR_REEXEC-}'; }
a04() { mut $I 'if [[ ${INSTALADOR_REEXEC-} != 1 || ${2-} != --reexecutado ]]; then' 'if [[ ${INSTALADOR_REEXEC-} != 1 && ${2-} != --reexecutado ]]; then'; }
a05() { mut $I 'if [[ -n $(declare -Fx) || "$(' 'if false && [[ -n $(declare -Fx) || "$('; }
a06() { mut $I "grep -Ev '^(PWD|SHLVL|OLDPWD|_)=')" "grep -Ev '^(PWD|SHLVL|OLDPWD|_|EXTRA)=')"; }
a07() { mut $I "'LANG=C' 'LC_ALL=C' 'HOME=/root'" "'LANG=C' 'HOME=/root'"; }
a08() { mut $I "'LANG=C' 'LC_ALL=C' 'HOME=/root'" "'LANG=C' 'LC_ALL=C' 'HOME=/tmp'"; }
a09() { mut $I 'if [[ $term =~ ^[A-Za-z0-9._+-]{1,40}$ ]]; then' 'if true; then'; }
a10() { mut $I 'if [[ $teste == 1 && $uid != 0 ]]; then for h in' 'if [[ $teste == 1 ]]; then for h in'; }
a11() { mut $I 'if [[ $teste == 1 && $uid != 0 ]]; then for h in' 'if [[ $uid != 0 ]]; then for h in'; }
a12() { mut $I 'if [[ $h == INSTALADOR_* ]]; then' 'if true; then'; }
a13() { mut $I '[[ $n == INSTALADOR_* && $n != INSTALADOR_REEXEC ]] || continue' '[[ $n == INSTALADOR_* ]] || continue'; }
a14() { mut $I '[[ ${BASH_SOURCE[0]} == /* ]] ||' 'true ||'; }
a15() { mut $I "'PATH=/usr/sbin:/usr/bin:/sbin:/bin' 'LANG=C'" "'PATH=/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin' 'LANG=C'"; }
a16() { mut $I $'    shift\n    [[ ${1-} != --reexecutado ]] || shift' $'    [[ ${1-} != --reexecutado ]] || shift'; }

# ---- M-E2P-1 / L-E2P-1 / L-E2P-2: conferencia previa do clone ANTES do source, builtin exit, EUID, mv -T -n ----
p01() { mut $I $'  preparar_confere_clone "$AQUI" || builtin exit 1\n  # shellcheck source=lib/preparar.sh\n  source "$PREPARAR_RAIZ/lib/preparar.sh"' $'  # shellcheck source=lib/preparar.sh\n  source "$AQUI/lib/preparar.sh"\n  preparar_confere_clone "$AQUI" || builtin exit 1'; }  # checagem DEPOIS do source
p02() { mut $I ' "$raiz/lib/common.sh"' ''; }
p03() { mut $I ' "$raiz/lib/ancora.sh"' ''; }
p04() { mut $I ' "$raiz/lib/preparar.sh"; do' '; do'; }
p05() { mut $I '[[ $d == "$ate" || $d == / ]] && break' 'break'; }
p06() { mut $I 'if [[ $uid != "$raizuid" ]] ||' 'if false ||' && mut $I 'if [[ $uid != "$raizuid" ]] ||' 'if false ||' && mut $I 'if [[ $uid != "$raizuid" ]] ||' 'if false ||'; }  # B-E2P2-1: as TRES ocorrencias (arquivos, lib/, pais); com so 2 os pais ainda recusavam e o mutante sobrevivia
p07() { mut $I '(( (8#$modo & 8#022) != 0 ))' 'false'; }  # L-E2P2-2: so a 1a ocorrencia do modo (os 4 arquivos); P08 e so os PAIS; P06 e as 3 do dono
p08() { mut $I $'ok=1; break; }\n    uid=${info%% *}; modo=${info#* }\n    if [[ $uid != "$raizuid" ]] || (( (8#$modo & 8#022) != 0 )); then' $'ok=1; break; }\n    uid=${info%% *}; modo=${info#* }\n    if [[ $uid != "$raizuid" ]] || false; then'; }  # B-E2P2-1: modo ignorado SO no laco dos PAIS (contexto unico)
p09() { mut $I '"erro: clone: $f ilegivel" >&2; ok=1; continue; }' '"" >/dev/null; continue; }'; }
p10() { mut $I 'if [[ $raiz == "$srv" || $raiz == "$srv"/* ]]; then' 'if false; then'; }
p11() { mut $I $'(use o clone do root)" >&2\n    return 1' $'(use o clone do root)" >&2\n    return 0'; }
p12() { mut $I "[[ \$- == *p* ]] || { builtin printf '%s\\n' 'erro: o preparar so roda no modo privilegiado do bash e pelo caminho ABSOLUTO: env -i /bin/bash -p /caminho/install.sh preparar (ver README)' >&2; builtin exit 2; }" "[[ \$- == *p* ]] || { builtin printf '%s\\n' 'erro: o preparar so roda no modo privilegiado do bash e pelo caminho ABSOLUTO: env -i /bin/bash -p /caminho/install.sh preparar (ver README)' >&2; exit 2; }"; }
p13() { mut $ANC '[[ "$EUID" == "$(trust_uid_ancora)" ]]' '[[ "$(id -u)" == "$(trust_uid_ancora)" ]]'; }
p14() { mut $ANC 'mv -T -n --' 'mv -T --'; }
p15() { mut $ANC $'  [[ ! -e $tmp ]] || { rm -f -- "$tmp"; erro \'o destino da ancora surgiu durante a gravacao: nao foi sobrescrito\'; return 1; }\n' ''; }
p17() { mut $I 'if [[ -L $f ]]; then builtin printf' 'if false; then builtin printf'; }
p18() { mut $P '  elif [[ ${TRUST_ESTADO-} == recusada ]]; then' '  elif false; then'; }
p19() { mut $P 'if [[ -L $f ]]; then prep_dif' 'if false; then prep_dif'; }
p20() { mut $I $'  d=$raiz/lib\n  info=' $'  d=$raiz\n  info='; }
p21() { mut $P 'useradd --system --user-group' 'useradd --user-group'; }
p22() { mut $P 'useradd --system --user-group' 'useradd --system'; }
p23() { mut $SEGL '; else SEG_PRESERVADOS+=("$a"); fi' '; fi'; }
p24() { mut $SEGL '"${SEG_PRESERVADOS[*]}"; fi' '""; fi'; }
p25a() { mut $SEGL '"$(seg_preservados_txt)"; exit 130; }' "' PRESERVADO (nenhum).'; exit 130; }"; }
p25b() { mut $SEGL 'rode de novo.$(seg_preservados_txt)"' 'rode de novo. PRESERVADO (nenhum)."'; }
p26() { mut $SEGL 'then mantem+=("$a"); else SEG_PRESERVADOS+=("$a"); fi' 'then mantem+=("$a"); SEG_PRESERVADOS+=("$a"); else SEG_PRESERVADOS+=("$a"); fi'; }
p27() { mut $SEGL $'  local -a mantem=()\n  SEG_PRESERVADOS=()' '  local -a mantem=()'; }
p28() { mut test/higiene_test.sh 'conta_arquivo() { conta_compose "$(juntar_continuacoes "$1")"; }' 'conta_arquivo() { conta_compose "$(cat "$1")"; }'; }
p29() { mut $I 'source "$PREPARAR_RAIZ/lib/preparar.sh"' 'source "$AQUI/lib/preparar.sh"'; }  # S-E2P-5
p30() { mut $I 'servidor_preparar "$PREPARAR_RAIZ" "$@"' 'servidor_preparar "$AQUI" "$@"'; }  # S-E2P-5
p16() { mut $I 'preparar_confere_clone "$AQUI" || builtin exit 1' 'preparar_confere_clone "$AQUI" || true'; }

roda E01 $TP e01; roda E02 $TP e02; roda E03 $TP e03; roda E04 $TP e04; roda E05 $TP e05; roda E06 $TP e06; roda E07 $TP e07; roda E08 $TP e08; roda E09 $TP e09
roda E10 $TP e10; roda E11 $TP e11; roda E12 $TP e12; roda E13 $TP e13; roda E14 $TP e14; roda E15 $TP e15; roda E16 $TP e16; roda E17 $TP e17; roda E18 $TP e18
roda E20 $TAM e20; roda E21 $TAM e21; roda E22 $TP e22; roda E23 $TAM e23; roda E24 $TAM e24
roda E30 $TP e30; roda E31 $TP e31; roda E32 $TP e32; roda E33 $TP e33; roda E34 $TP e34; roda E35 $TP e35; roda E36 $TP e36; roda E37 $TP e37; roda E38 $TP e38
roda E39 $TP e39; roda E40 $TP e40; roda E41 $TP e41; roda E42 $TP e42
roda E50 $TAM e50; roda E51 $TAM e51; roda E52 $TAM e52; roda E53 $TAM e53
roda A01 $TAM a01; roda A02 $TAM a02; roda A03 $TAM a03; roda A04 $TAM a04; roda A05 $TAM a05; roda A06 $TAM a06; roda A07 $TAM a07; roda A08 $TAM a08
roda P01 $TP p01; roda P02 $TP p02; roda P03 $TP p03; roda P04 $TP p04; roda P05 $TP p05; roda P06 $TP p06; roda P07 $TP p07; roda P08 $TP p08
roda P20 $TP p20; roda P21 $TP p21; roda P22 $TP p22; roda P23 $TSEG p23; roda P24 $TSEG p24; roda P25A $TSEG p25a; roda P25B $TSEG p25b; roda P26 $TSEG p26; roda P27 $TES p27; roda P28 $TH p28; roda P29 $TES p29; roda P30 $TES p30
roda P17 $TP p17; roda P18 $TP p18; roda P19 $TP p19; roda P09 $TP p09; roda P10 $TP p10; roda P11 $TP p11; roda P12 $TES p12; roda P13 $TES p13; roda P14 $TAM p14; roda P15 $TAM p15; roda P16 $TP p16
roda A09 $TAM a09; roda A10 $TAM a10; roda A11 $TAM a11; roda A12 $TAM a12; roda A13 $TAM a13; roda A14 $TAM a14; roda A15 $TAM a15; roda A16 $TAM a16
assert_eq "" "${SO_ALVO-}${SO_MUTANTE-}" "contagem OFICIAL: SO_ALVO e SO_MUTANTE (modos de desenvolvimento) nao podem estar definidos"
assert_eq 87 "$N" "87 mutantes da fatia E2 executados"
assert_eq 87 "$MORTOS" "87 mortos"
assert_eq 0 "$VIVOS" "0 sobreviventes"
assert_eq 0 "$SEM_ALVO" "0 mutantes sem alvo"
assert_eq "$ANTES" "$(hash_arvore)" "a arvore real ficou intacta (hash antes = depois)"
printf 'MUTANTES: %d executados, %d mortos, %d sobreviveram, %d sem alvo\n' "$N" "$MORTOS" "$VIVOS" "$SEM_ALVO"
resumo
