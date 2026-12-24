#!/usr/bin/env bash
# F1, janela: INT/TERM/HUP SO ao PID do script com o stub parado dentro do pull (L-F-3, C-F1-2 da Vigia): a credencial e apagada na hora, o filho morre,
# o logout acontece; duas janelas ao mesmo tempo (a 2a recusa e nao apaga nada da 1a); SIGKILL deixa resto e o proximo estagio RECUSA (L-FV-7).
set -uo pipefail
# shellcheck source=test/helpers_f.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers_f.sh"
f1_monta
mapfile -t AMB < <(f1_ambiente)
PRONTO="$TMPT/pronto"

# inicia NOME_SAIDA : janela com o stub parado no pull; PID em JPID, filhos em FILHOS; espera o stub chegar (ate 10 s)
inicia() {
  rm -f "$PRONTO"; : >"$LOG"
  env --default-signal=INT,TERM,HUP,QUIT,PIPE "${AMB[@]}" "${PAUSA:-STUB_PAUSA=pull}" "STUB_PRONTO=$PRONTO" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/$1" >"$TMPT/saida.$1" 2>&1 </dev/null &
  JPID=$!
  local i
  for i in $(seq 1 100); do [[ -e $PRONTO ]] && break; sleep 0.1; done
  FILHOS="$(desc "$JPID")"
  [[ -e $PRONTO ]]
}
desc() { local c; for c in $(pgrep -P "$1"); do printf '%s ' "$c"; desc "$c"; done; }
vivo() { kill -0 "$1" 2>/dev/null; }
espera() { local i; for i in $(seq 1 60); do vivo "$1" || return 0; sleep 0.1; done; return 1; }

for par in "INT 130" "TERM 143" "HUP 129" "QUIT 131" "PIPE 141"; do
  set -- $par; sig=$1; rcesp=$2
  inicia "sig$sig"
  afirma; [[ -e $PRONTO ]] || falha "o stub nao chegou ao pull ($sig)"
  assert_eq 1 "$([[ $(so_dir "$SRV/home/.docker") == janela.* ]] && echo 1 || echo 0)" "$sig: a janela esta aberta (diretorio com a credencial)"
  d="$SRV/home/.docker/$(so_dir "$SRV/home/.docker" | tr -d ' ')"; assert_arquivo "$d/config.json" "$sig: config.json existe antes do sinal"
  T0=$(date +%s%N); kill "-$sig" "$JPID"   # SO ao PID do script (nunca ao grupo)
  assert_eq 1 "$(espera "$JPID" && echo 1 || echo 0)" "$sig: o script termina em ate 6 s com o pull ainda parado"
  wait "$JPID" 2>/dev/null; RC=$?; MS=$(( ($(date +%s%N) - T0) / 1000000 ))
  assert_eq 1 "$(( MS < 1500 ? 1 : 0 ))" "$sig: limpeza imediata (${MS} ms, sem esperar o pull de 30 s)"
  assert_eq "$rcesp" "$RC" "$sig: saida 128+n"
  assert_eq "" "$(so_dir "$SRV/home/.docker")" "$sig: credencial e diretorio apagados"
  assert_eq 1 "$(grep -c 'sub=logout' "$LOG")" "$sig: logout feito"
  for f in $FILHOS; do assert_eq 0 "$(vivo "$f" && echo 1 || echo 0)" "$sig: o filho $f (o pull parado) morreu"; done
  assert_contem "$(cat "$TMPT/saida.sig$sig")" 'interrompido' "$sig: mensagem"; assert_nao_contem "$(cat "$TMPT/saida.sig$sig")" "$SENTINELA_SEGREDO" "$sig: sem token"
done
# ---- o filho em andamento e o verificar-release (script com neto): o TERM mata a ARVORE, nao so o filho direto (janela_matar) ----
PAUSA=STUB_VER_PAUSA=1; inicia ver; afirma; [[ -e $PRONTO ]] || falha "o verificar parado nao chegou ao ponto"
assert_eq 1 "$([[ $(wc -w <<<"$FILHOS") -ge 2 ]] && echo 1 || echo 0)" "verificar: ha filho e neto (o sleep) a matar"
T0=$(date +%s%N); kill -TERM "$JPID"; assert_eq 1 "$(espera "$JPID" && echo 1 || echo 0)" "verificar: o script termina em ate 6 s com o verificar ainda parado"; wait "$JPID" 2>/dev/null; MS=$(( ($(date +%s%N) - T0) / 1000000 ))
assert_eq 1 "$(( MS < 1500 ? 1 : 0 ))" "verificar: limpeza imediata (${MS} ms, sem esperar o verificar de 12 s)"
for f in $FILHOS; do assert_eq 0 "$(vivo "$f" && echo 1 || echo 0)" "verificar: o descendente $f morreu"; done
assert_eq "" "$(so_dir "$SRV/home/.docker")" "verificar: credencial apagada"; assert_eq 1 "$(grep -c 'sub=logout' "$LOG")" "verificar: logout feito"
PAUSA=
# ---- filho que IGNORA o TERM (L-F1-1 da Lupa): so o KILL de janela_matar o derruba ----
PAUSA=STUB_PAUSA=pullsurdo; inicia surdo; afirma; [[ -e $PRONTO ]] || falha "o stub surdo nao chegou ao pull"
T0=$(date +%s%N); kill -TERM "$JPID"; assert_eq 1 "$(espera "$JPID" && echo 1 || echo 0)" "surdo: o script termina em ate 6 s mesmo com o filho ignorando o TERM"; wait "$JPID" 2>/dev/null; MS=$(( ($(date +%s%N) - T0) / 1000000 ))
assert_eq 1 "$(( MS < 4000 ? 1 : 0 ))" "surdo: limpeza em ${MS} ms (TERM, espera curta, KILL)"
sleep 0.5
for f in $FILHOS; do assert_eq 0 "$(vivo "$f" && echo 1 || echo 0)" "surdo: o filho $f morreu (KILL)"; done
assert_eq "" "$(so_dir "$SRV/home/.docker")" "surdo: credencial apagada"
PAUSA=
# controle: sem sinal, a mesma janela termina normal (o stub sem pausa)
jan; assert_rc 0 "controle: sem sinal termina normal"; assert_eq "" "$(so_dir "$SRV/home/.docker")" "controle: limpo"

# ---- duas janelas ao mesmo tempo: a 2a ve a 1a como resto e RECUSA; nada da 1a e apagado ----
inicia primeira; afirma; [[ -e $PRONTO ]] || falha "1a janela nao parou no pull"
d1="$SRV/home/.docker/$(so_dir "$SRV/home/.docker" | tr -d ' ')"
: >"$LOG.2"; mapfile -t AMB2 < <(f1_ambiente | sed "s#^STUB_LOG=.*#STUB_LOG=$LOG.2#")
run env "${AMB2[@]}" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/segunda"
assert_rc 2 "2a janela recusa (a 1a esta aberta)"; assert_contem "$RUN_OUT" 'REVOGUE' "a 2a manda revogar/olhar o resto"
assert_arquivo "$d1/config.json" "a 2a NAO apagou a credencial da 1a"; assert_sem_arquivo "$SRV/saida/segunda" "a 2a nao criou saida"
assert_eq 0 "$(grep -c . "$LOG.2")" "a 2a nem chamou o docker"
kill -TERM "$JPID"; espera "$JPID"; wait "$JPID" 2>/dev/null
assert_eq "" "$(so_dir "$SRV/home/.docker")" "fim da 1a: limpo"

# ---- SIGKILL: o resto fica; o proximo estagio recusa com mensagem e nao escreve em home/hub nem em saida (L-FV-7) ----
inicia morta; afirma; [[ -e $PRONTO ]] || falha "janela a matar nao parou"
d2="$SRV/home/.docker/$(so_dir "$SRV/home/.docker" | tr -d ' ')"
kill -KILL "$JPID"; wait "$JPID" 2>/dev/null
for f in $FILHOS; do kill "$f" 2>/dev/null; done   # so os filhos DESTE teste (o stub parado), por pid
assert_arquivo "$d2/config.json" "SIGKILL deixa a credencial em disco (e o que o resto da recusa cobre)"
: >"$LOG"; mkdir -p "$SRV/home/hub"
jan; assert_rc 2 "depois do SIGKILL a janela seguinte RECUSA"; assert_contem "$RUN_OUT" 'REVOGUE' "com a mensagem de revogar"
assert_eq 0 "$(grep -c '^chamada' "$LOG")" "nenhuma chamada ao docker"; assert_eq "" "$(so_dir "$SRV/home/hub")" "nada escrito em home/hub"
assert_sem_arquivo "$SRV/saida/s$NS" "nada criado em saida"; assert_arquivo "$d2/config.json" "o resto continua la (so o operador o apaga, depois de revogar)"
resumo
