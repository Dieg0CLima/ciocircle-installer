#!/usr/bin/env bash
# CORR-ENS-1, trava de instancia unica e reconferencia numerica do preparar: mesmo cenario falso do preparar_test.sh; todo caso com trava presa roda sob timeout
# FALSOS; o stub de install e um ENVELOPE (registra -o/-g e executa o install -d -m REAL sem eles). O gate roda como usuario comum: a suite RECUSA EUID 0.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1

# guarda: a suite nao roda como root (em root real os ganchos sao ignorados e o teste operaria em /etc DE VERDADE)
guarda_nao_root() { [[ ${1-} != 0 ]]; }
assert_eq 1 "$(guarda_nao_root 1000 && echo 1 || echo 0)" "guarda: uid 1000 pode rodar a suite"
assert_eq 0 "$(guarda_nao_root 0 && echo 1 || echo 0)" "guarda: uid 0 e RECUSADO (EUID injetado)"
if ! guarda_nao_root "$EUID"; then printf 'erro: a suite do preparar nao roda como root\n' >&2; exit 2; fi

FP="SHA256:$(printf 'A%.0s' $(seq 43))"
SHA="$(printf 'a%.0s' $(seq 64))"
ETC="$TMPT/etc/ciocircle"; SRV="$TMPT/srv/ciocircle"; FER="$TMPT/fer"; CL="$TMPT/clone"; mkdir -p "$TMPT/etc" "$TMPT/srv" "$FER"; chmod 755 "$TMPT/etc" "$TMPT/srv"
PW="$TMPT/passwd"; GR="$TMPT/group"; TAB="$TMPT/stat.tab"; LOGU="$TMPT/useradd.log"; LOGI="$TMPT/install.log"; ENT="$TMPT/entrada"; SAI="$TMPT/saida-tty"; NOL="$TMPT/nologin"
: >"$NOL"; chmod 755 "$NOL"
# copia do clone (sem .git): o preparar confere dono/modo do clone e os testes alteram a copia
cp -a "$RAIZ" "$CL"; rm -rf "$CL/.git"; chmod -R go-w "$CL"
cat >"$FER/getent" <<STUB
#!/bin/bash
printf x >>"$TMPT/getent.log"
case "\$1" in
  passwd) if [[ -z \${2-} ]]; then cat "$PW"; else grep -E "^\$2:" "$PW"; fi ;;
  group) if [[ -z \${2-} ]]; then cat "$GR"; else grep -E "^\$2:|^[^:]*:[^:]*:\$2:" "$GR"; fi ;;
  *) exit 2 ;;
esac
STUB
cat >"$FER/useradd" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGU"
printf 'ciocircle:x:999:999::/nonexistent:$NOL\n' >>"$PW"
printf 'ciocircle:x:999:\n' >>"$GR"
sed -i 's/^docker:x:998:.*/docker:x:998:ciocircle/' "$GR"
STUB
# envelope do install: registra os argumentos, executa o install -d -m REAL sem -o/-g e grava dono/grupo/modo na tabela do stat
cat >"$FER/install" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGI"
if [[ -n \${INSTALADOR_STUB_INSTALL_FALHA-} && \$(wc -l <"$LOGI") == \$INSTALADOR_STUB_INSTALL_FALHA ]]; then exit 1; fi
modo=''; dono=''; grupo=''; args=()
while (( \$# )); do case \$1 in -d) shift ;; -m) modo=\$2; shift 2 ;; -o) dono=\$2; shift 2 ;; -g) grupo=\$2; shift 2 ;; --) shift ;; *) args+=("\$1"); shift ;; esac; done
/usr/bin/install -d -m "\$modo" -- "\${args[@]}" || exit 1
printf '%s %s %s %s\n' "\${args[0]}" "\$dono" "\$grupo" "\$((8#\$modo))" | sed 's/ \([0-9]*\)\$/ \1/' >>"$TAB"
STUB
cat >"$FER/stat" <<STUB
#!/bin/bash
fmt=\$2; p=\${@: -1}
if [[ \$fmt == '%u %a' ]] && ovr=\$(grep -F -m1 "\$p " "$TMPT/stat.ovr" 2>/dev/null) && [[ -n \$ovr ]]; then read -r _ u m <<<"\$ovr"; printf '%s %s\n' "\$u" "\$m"; exit 0; fi
if [[ \$fmt == '%u:%g %a' ]] && ovr=\$(grep -F -m1 "\$p " "$TMPT/stat.ovr2" 2>/dev/null) && [[ -n \$ovr ]]; then read -r _ ug m <<<"\$ovr"; printf '%s %s\n' "\$ug" "\$m"; exit 0; fi
linha=\$(grep -F "\$p " "$TAB" 2>/dev/null | tail -1)
if [[ -n \$linha ]]; then
  read -r _ dono grupo modo <<<"\$linha"; modo=\$(printf '%o' "\$modo")
  # CORR-ENS-1 (L-12): '%u:%g %a' = NUMEROS da mesma linha da tabela + passwd/group falsos; root = uid do runner de teste (PREP_RAIZ_UID, o runner nao e root) e gid do grupo root falso
  if [[ \$fmt == '%u:%g %a' ]]; then if [[ \$dono == root ]]; then u=\$(id -u); else u=\$(grep -m1 "^\$dono:" "$PW" | cut -d: -f3); fi; g=\$(grep -m1 "^\$grupo:" "$GR" | cut -d: -f3); printf '%s:%s %s\n' "\$u" "\$g" "\$modo"; exit 0; fi
  case "\$fmt" in '%U %G %a') printf '%s %s %s\n' "\$dono" "\$grupo" "\$modo"; exit 0 ;; '%U %a') printf '%s %s\n' "\$dono" "\$modo"; exit 0 ;; esac
fi
exec /usr/bin/stat "\$@"
STUB
chmod 755 "$FER"/*

# estado inicial "limpo": passwd/group de um servidor com docker e sem ciocircle; nada nas pastas
reset() {
  : >"$TMPT/stat.ovr"
  printf 'root:x:0:0::/root:/bin/bash\n' >"$PW"; printf 'root:x:0:\ndocker:x:998:\n' >"$GR"
  rm -rf "${TMPT:?}/etc" "${TMPT:?}/srv"; mkdir -p "$TMPT/etc" "$TMPT/srv"; chmod 755 "$TMPT/etc" "$TMPT/srv"; : >"$TAB"; : >"$LOGU"; : >"$LOGI"; : >"$SAI"
  printf '%s\n%s\n%s\n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"
}
# prep [VAR=valor...] : roda o preparar como o roteiro manda (env -i /bin/bash -p CAMINHO), so com os ganchos de teste
# shellcheck disable=SC2120
prep() {
  run timeout 120 setsid -w env -i INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_NOLOGIN=$NOL" \
    "INSTALADOR_UID_RAIZ=$(id -u)" INSTALADOR_EUID_TESTE=0 "INSTALADOR_UID_ANCORA=$(id -u)" "INSTALADOR_PAIS_ATE=$CL" "INSTALADOR_TRUST_ENTRADA=$ENT" "INSTALADOR_TRUST_SAIDA=$SAI" \
    "$@" /bin/bash -p "$CL/install.sh" preparar ${PREP_ARGS-}
}
nlog() { wc -l <"$1" | tr -d ' '; }
LOCK="$TMPT/etc/ciocircle-preparar.lock"; BAR="$TMPT/barreira"
# useradd de mentira que SINCRONIZA por arquivo-barreira (nunca sleep cego): escreve 'pronto' e espera 'libera'
cat >"$TMPT/useradd_barreira" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGU"
: >"$BAR.pronto"
for _ in \$(seq 1 200); do [[ -e $BAR.libera ]] && break; /usr/bin/sleep 0.05; done
printf 'ciocircle:x:999:999::/nonexistent:$NOL\n' >>"$PW"
printf 'ciocircle:x:999:\n' >>"$GR"
sed -i 's/^docker:x:998:.*/docker:x:998:ciocircle/' "$GR"
STUB
chmod 755 "$TMPT/useradd_barreira"
cat >"$FER/mktemp" <<STUB
#!/bin/bash
if [[ -e $BAR.mk ]]; then : >"$BAR.mkpronto"; for _ in \$(seq 1 200); do [[ -e $BAR.mklibera ]] && break; /usr/bin/sleep 0.05; done; fi
exec /usr/bin/mktemp "\$@"
STUB
chmod 755 "$FER/mktemp"
espera_arquivo() { for _ in $(seq 1 200); do [[ -e $1 ]] && return 0; /usr/bin/sleep 0.05; done; return 1; }

# ---- (a) duas execucoes em paralelo: exatamente uma conclui, a outra recusa; useradd 1 vez ----
reset; rm -f "$BAR".*; cp "$FER/useradd" "$TMPT/useradd_ok"; cp "$TMPT/useradd_barreira" "$FER/useradd"
( prep >"$TMPT/p1.out"; echo "$RUN_RC" >"$TMPT/p1.rc" ) &
P1=$!
espera_arquivo "$BAR.pronto" || falha "a 1a instancia nao chegou ao useradd"
prep; assert_rc 1 "2a instancia com a 1a em andamento: recusa"
assert_contem "$RUN_OUT" "outro preparar" "a recusa diz que ha outro preparar"
: >"$BAR.libera"; wait "$P1"
assert_eq 0 "$(cat "$TMPT/p1.rc")" "a 1a instancia conclui rc 0"
assert_eq 1 "$(nlog "$LOGU")" "useradd chamado 1 vez"
cp "$TMPT/useradd_ok" "$FER/useradd"

# ---- (b) trava presa por processo de fundo: recusa SEM escrever nada ----
reset; : >"$TMPT/getent.log"; : >"$LOCK"; chmod 600 "$LOCK"
flock -n "$LOCK" sleep 30 & HOLD=$!
/usr/bin/sleep 0.3
prep; assert_rc 1 "trava presa: recusa"
assert_contem "$RUN_OUT" "outro preparar" "trava presa: mensagem"
[[ ! -e $ETC && ! -e $SRV ]] && afirma_ok=1 || afirma_ok=0
assert_eq 1 "$afirma_ok" "trava presa: nada foi escrito"
assert_eq 0 "$(nlog "$LOGU")" "trava presa: useradd nao chamado"
assert_eq 0 "$(wc -c <"$TMPT/getent.log" 2>/dev/null | tr -d " ")" "trava presa: a fase A (getent) NAO rodou: a trava vem ANTES dela"
# ---- (c) detentor morto por SIGKILL: a trava solta e a execucao seguinte conclui ----
pkill -KILL -P "$HOLD" 2>/dev/null; kill -KILL "$HOLD" 2>/dev/null; wait "$HOLD" 2>/dev/null # o flock(1) forka o sleep: mata os dois (so os meus, por pid)
prep; assert_rc 0 "apos SIGKILL do detentor: conclui"

# ---- (b2) trava segura ate DEPOIS do trust.env: a 1a instancia para no mktemp do trust_gravar; a 2a tem de recusar ----
reset; rm -f "$BAR".*; : >"$BAR.mk"
( prep >"$TMPT/p1.out"; echo "$RUN_RC" >"$TMPT/p1.rc" ) &
P1=$!
espera_arquivo "$BAR.mkpronto" || falha "a 1a instancia nao chegou ao trust_gravar"
arvore() { find "$TMPT/etc" "$TMPT/srv" -printf '%p %U:%G %m %s %T@\n' 2>/dev/null | LC_ALL=C sort | sha256sum | cut -c1-64; }
H1="$(arvore)"
prep; assert_rc 1 "2a instancia com a 1a antes de gravar o trust.env: recusa"
assert_eq "$H1" "$(arvore)" "b2: a 2a instancia NAO escreveu nada (hash da arvore igual antes e depois)"
assert_contem "$RUN_OUT" "outro preparar" "b2: mensagem"
: >"$BAR.mklibera"; wait "$P1"; rm -f "$BAR.mk"
assert_eq 0 "$(cat "$TMPT/p1.rc")" "b2: a 1a conclui"

# ---- (i) fd da trava NAO e herdado por filho: o useradd de mentira deixa um filho de fundo; morto o preparar, a trava tem de estar livre ----
reset; rm -f "$TMPT/filho.pid"
cp "$FER/useradd" "$TMPT/useradd_sem_filho"
cat >"$FER/useradd" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGU"
( exec /usr/bin/sleep 25 ) >/dev/null 2>&1 </dev/null &
printf '%s\n' "\$!" >"$TMPT/filho.pid"
printf 'ciocircle:x:999:999::/nonexistent:$NOL\n' >>"$PW"
printf 'ciocircle:x:999:\n' >>"$GR"
sed -i 's/^docker:x:998:.*/docker:x:998:ciocircle/' "$GR"
STUB
prep; assert_rc 0 "i: preparar conclui com o filho de fundo vivo"
flock -n "$LOCK" true; assert_eq 0 $? "i: a trava esta LIVRE com o filho de fundo ainda vivo (fd 7 nao herdado)"
[[ -s $TMPT/filho.pid ]] && kill "$(cat "$TMPT/filho.pid")" 2>/dev/null
cp "$TMPT/useradd_sem_filho" "$FER/useradd"

# ---- (e) flock ausente: PATH vazio (so builtins) = prep_trava recusa rc 1 com a mensagem do flock, antes de qualquer escrita ----
mkdir -p "$TMPT/vazio"
OUT_E="$(PATH="$TMPT/vazio" /bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/preparar.sh"; PREP_TRAVA="$2"; prep_trava; echo "rc=$?"' _ "$RAIZ" "$TMPT/trava-e" 2>&1)"
assert_contem "$OUT_E" "exige o comando flock" "e: sem flock: mensagem"; assert_contem "$OUT_E" "rc=1" "e: sem flock: rc 1"
[[ ! -e $TMPT/trava-e ]] && afirma_ok=1 || afirma_ok=0; assert_eq 1 "$afirma_ok" "e: sem flock: nenhum arquivo de trava criado"

# ---- (s) estatico: a trava padrao e /run/ciocircle-preparar.lock, NUNCA /tmp nem /run/lock ----
assert_eq 1 "$(grep -c '^PREP_TRAVA=/run/ciocircle-preparar\.lock\( \|$\)' "$RAIZ/lib/preparar.sh")" "s: PREP_TRAVA padrao = /run/ciocircle-preparar.lock"
assert_eq 0 "$(grep -E '^PREP_TRAVA=' "$RAIZ/lib/preparar.sh" | sed 's/ #.*//' | grep -c -E '/tmp|/run/lock|/var/tmp')" "s: PREP_TRAVA nunca em /tmp, /var/tmp nem /run/lock"

# ---- (d) dono e grupo orfaos: PARA na fase A, nada consertado ----
reset; prep; assert_rc 0 "d: cria"
cp "$TAB" "$TMPT/tab.bak"
sed -i "s#^\($ETC \)root#\14242#" "$TAB"; : >"$LOGI"
prep; assert_rc 1 "dono orfao: para"; assert_contem "$RUN_OUT" "dono orfao" "dono orfao: texto"; assert_eq 0 "$(nlog "$LOGI")" "dono orfao: nada escrito"
cp "$TMPT/tab.bak" "$TAB"; sed -i "s#^\($ETC \)root root#\1root 4343#" "$TAB"
prep; assert_rc 1 "grupo orfao: para"; assert_contem "$RUN_OUT" "grupo orfao" "grupo orfao: texto"
cp "$TMPT/tab.bak" "$TAB"

# ---- (d2) orfao com o stat REAL (B-CE-1): o coreutils imprime UNKNOWN; arquivo criado em userns sem root, uid 4242/gid 4343 sem entrada no passwd/group ----
if unshare -U --map-user=4242 --map-group=4343 true 2>/dev/null; then
  orf() { # MAPA_USER MAPA_GROUP : roda prep_estado_dir com o stat REAL (fora do envelope FER) sobre uma pasta criada dentro do userns
    unshare -U --map-user="$1" --map-group="$2" bash -c 'd=$1; rm -rf "$d"; mkdir "$d"; chmod 755 "$d"; source "$2/lib/common.sh"; source "$2/lib/preparar.sh"; PREP_DIF=(); prep_estado_dir "$d" root root 755; printf "%s" "${PREP_DIF[*]}"' _ "$TMPT/orf-real" "$RAIZ" 2>&1
  }
  assert_contem "$(orf 4242 4343)" "dono orfao" "stat REAL: uid sem usuario = dono orfao"
  assert_contem "$(orf "$(id -u)" 4343)" "grupo orfao" "stat REAL: gid sem grupo = grupo orfao"
else
  printf 'PULADO: (d2) unshare -U indisponivel neste ambiente; o aceite exige rodar o caso onde funcione\n'
fi

# ---- (e2) /run ausente ou nao gravavel: rc 1 com mensagem (bash normal), sem escrever nada ----
reset; prep INSTALADOR_PREPARAR_TRAVA="$TMPT/naoexiste/x.lock"; assert_rc 1 "trava em diretorio inexistente: rc 1"; assert_contem "$RUN_OUT" "nao consegui abrir a trava" "diretorio inexistente: mensagem"
[[ ! -e $ETC ]] && afirma_ok=1 || afirma_ok=0; assert_eq 1 "$afirma_ok" "diretorio inexistente: nada escrito"
mkdir -p "$TMPT/ro"; chmod 500 "$TMPT/ro"; reset
prep INSTALADOR_PREPARAR_TRAVA="$TMPT/ro/x.lock"; assert_rc 1 "trava em diretorio nao gravavel: rc 1"; assert_contem "$RUN_OUT" "nao consegui abrir a trava" "nao gravavel: mensagem"
chmod 700 "$TMPT/ro"

# ---- (f) reconferencia numerica: uid/gid trocado em CADA um dos 7 diretorios e o trust.env = rc 1, nunca 'criado' ----
for d in "$ETC" "$ETC/secrets" "$SRV" "$SRV/home" "$SRV/home/.docker" "$SRV/instalador" "$SRV/saida"; do
  reset; printf '%s 4242:4242 755\n' "$d" >"$TMPT/stat.ovr2"
  prep; assert_rc 1 "reconferencia: uid:gid trocado em $d"; assert_contem "$RUN_OUT" "ERRO ALTO" "reconferencia: ERRO ALTO em $d"
  assert_eq 0 "$(grep -c '^criado nesta execucao' <<<"$RUN_OUT")" "reconferencia: nunca 'criado' em $d"
  : >"$TMPT/stat.ovr2"
done
reset; printf '%s 4242 644\n' "$ETC/trust.env" >"$TMPT/stat.ovr"; prep; assert_rc 1 "reconferencia: trust.env de outro dono"; assert_contem "$RUN_OUT" "ERRO ALTO" "trust.env: ERRO ALTO"
reset; : >"$TMPT/stat.ovr"; printf '%s %s 600\n' "$ETC/trust.env" "$(id -u)" >"$TMPT/stat.ovr"; prep; assert_rc 1 "reconferencia: trust.env com modo errado"
# duplicata: passwd com ciocircle duplicado
reset; prep; assert_rc 0 "f: cria"; printf 'ciocircle:x:998:998::/nonexistent:%s\n' "$NOL" >>"$PW"; prep; assert_rc 1 "passwd com ciocircle duplicado: recusa"
reset; prep; assert_rc 0 "f2: cria"; printf 'outro:x:999:999::/x:%s\n' "$NOL" >>"$PW"; prep; assert_rc 1 "uid compartilhado: recusa"
reset; prep; assert_rc 0 "f3: cria"; printf 'outrog:x:999:\n' >>"$GR"; prep; assert_rc 1 "gid compartilhado: recusa"

# ---- (g) arquivo da trava: link, diretorio, outro modo; regular VAZIO criado pela propria trava e aceito ----
reset; : >"$TMPT/alvo-trava"; chmod 600 "$TMPT/alvo-trava"; ln -s "$TMPT/alvo-trava" "$LOCK"; prep; assert_rc 1 "trava que e link: recusa"; rm -f "$LOCK"
reset; mkdir "$LOCK"; prep; assert_rc 1 "trava que e diretorio: recusa"; rmdir "$LOCK"
reset; : >"$LOCK"; chmod 644 "$LOCK"; prep; assert_rc 1 "trava com modo 644: recusa"; rm -f "$LOCK"
reset; prep; assert_rc 0 "trava criada vazia pela propria execucao e aceita"; prep; assert_rc 0 "segunda execucao com a trava vazia ja existente"

resumo
