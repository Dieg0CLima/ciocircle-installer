#!/usr/bin/env bash
# fatia E: (1) trust_ler recusa dono que nao e o da ancora (root), modo > 0644 e link; trust_gravar (chamado so pelo preparar) so como dono; modo 0644.
# (2) L-D4: os descritores 8 e 9 da confirmacao sao fechados em TODOS os caminhos (conferido pelo NUMERO) e nenhum filho os herda (ponta a ponta).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
CH="$TMPT/chaves"; chave_nova "$CH" k1; signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
FP1="$(fp_da_chave "$CH/k1")"; PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
UID_="$(id -u)"
tl() { run env "$@" bash -c 'source "$1/lib/verify.sh"; trust_ler "$2"' _ "$RAIZ" "$TMPT/t.env"; }
escreve_trust "$TMPT/t.env" "$FP1" "$PUBSHA"
tl INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_"; assert_rc 0 "ancora do dono esperado, 0600, passa"
chmod 644 "$TMPT/t.env"; tl INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_"; assert_rc 0 "0644 passa"
chmod 400 "$TMPT/t.env"; tl INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_"; assert_rc 0 "0400 passa"
for m in 664 666 755 646 660 700 777; do chmod $m "$TMPT/t.env"; tl INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_"; assert_rc_diferente_de_zero "modo $m (> 0644) recusado"; done
chmod 644 "$TMPT/t.env"; tl INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA=4242; assert_rc_diferente_de_zero "dono diferente do da ancora recusado"
tl -u INSTALADOR_UID_ANCORA INSTALADOR_TESTE=1; assert_rc_diferente_de_zero "padrao: a ancora e de ROOT (uid 0); o arquivo do usuario e recusado"
tl INSTALADOR_UID_ANCORA="$UID_"; assert_rc_diferente_de_zero "em PRODUCAO (sem INSTALADOR_TESTE=1) o gancho do dono e ignorado"
ln -s "$TMPT/t.env" "$TMPT/elo.env"; run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" bash -c 'source "$1/lib/verify.sh"; trust_ler "$2"' _ "$RAIZ" "$TMPT/elo.env"; assert_rc_diferente_de_zero "link recusado"
printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\nX=1\n' "$FP1" "$PUBSHA" >"$TMPT/t2.env"; chmod 644 "$TMPT/t2.env"
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" bash -c 'source "$1/lib/verify.sh"; trust_ler "$2"' _ "$RAIZ" "$TMPT/t2.env"; assert_rc_diferente_de_zero "linha desconhecida recusada (controle: o resto continua fechado)"
run env bash -c 'source "$1/lib/verify.sh"; trust_gravar "$2" "$3" "$4"' _ "$RAIZ" "$TMPT/g.env" "$FP1" "$PUBSHA"; assert_rc_diferente_de_zero "trust_gravar sem uid de root e recusado"; assert_sem_arquivo "$TMPT/g.env" "nada gravado"
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" bash -c 'source "$1/lib/verify.sh"; trust_gravar "$2" "$3" "$4"' _ "$RAIZ" "$TMPT/g.env" "$FP1" "$PUBSHA"; assert_rc 0 "com o dono esperado grava"; assert_eq 644 "$(stat -c %a "$TMPT/g.env")" "gravado 0644"

# ---- L-D4: fd 8 e 9 pelo NUMERO, em cada caminho real de trust_conferir ----
printf '%s\n%s\n' "$FP1" "$PUBSHA" >"$TMPT/dig-ok"; printf '%s\n%s\n' "$FP1" 'a' >"$TMPT/dig-sha-ruim"; printf 'errado\n' >"$TMPT/dig-fp-ruim"
escreve_trust "$TMPT/guard.env" "$FP1" "$PUBSHA"; chmod 644 "$TMPT/guard.env"
fds() { # ARQ_TRUST FP ENTRADA : roda trust_conferir e informa, pelo NUMERO, se 8 e 9 seguem abertos NO MESMO shell
  run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" TRUST_ENTRADA="$3" TRUST_SAIDA="$TMPT/tela" bash -c 'source "$1/lib/verify.sh"; trust_conferir "$2" "$3" "$4"; rc=$?; f8=fechado; f9=fechado; [[ -e /proc/$$/fd/8 ]] && f8=ABERTO; [[ -e /proc/$$/fd/9 ]] && f9=ABERTO; echo "rc=$rc fd8=$f8 fd9=$f9"' _ "$RAIZ" "$1" "$2" "$PUBSHA"
}
fds "$TMPT/guard.env" "$FP1" "$TMPT/dig-ok"; assert_contem "$RUN_OUT" 'rc=0 fd8=fechado fd9=fechado' "caminho 1: guardado igual (nada foi aberto)"
fds "$TMPT/naoexiste.env" "$FP1" /nonexistent; assert_contem "$RUN_OUT" 'rc=1 fd8=fechado fd9=fechado' "caminho 2: sem terminal"
fds "$TMPT/naoexiste.env" "$FP1" "$TMPT/dig-fp-ruim"; assert_contem "$RUN_OUT" 'rc=1 fd8=fechado fd9=fechado' "caminho 3: fingerprint errado"
fds "$TMPT/naoexiste.env" "$FP1" "$TMPT/dig-sha-ruim"; assert_contem "$RUN_OUT" 'rc=1 fd8=fechado fd9=fechado' "caminho 4: sha errado"
fds "$TMPT/naoexiste.env" "$FP1" "$TMPT/dig-ok"; assert_contem "$RUN_OUT" 'rc=0 fd8=fechado fd9=fechado' "caminho 5: sucesso"
# wrapper com rc=0 sob set -e (L-E-10): o "|| rc=$?" nao derruba o shell
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" TRUST_ENTRADA="$TMPT/dig-ok" TRUST_SAIDA="$TMPT/tela" bash -c 'set -euo pipefail; source "$1/lib/verify.sh"; trust_conferir "$2" "$3" "$4"; echo vivo' _ "$RAIZ" "$TMPT/naoexiste.env" "$FP1" "$PUBSHA"; assert_contem "$RUN_OUT" 'vivo' "rc=0 sob set -e: segue"
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" TRUST_ENTRADA=/nonexistent bash -c 'set -euo pipefail; source "$1/lib/verify.sh"; r=0; trust_conferir "$2" "$3" "$4" || r=$?; echo "r=$r"' _ "$RAIZ" "$TMPT/naoexiste.env" "$FP1" "$PUBSHA"; assert_contem "$RUN_OUT" 'r=1' "rc=1 sob set -e: capturado pelo chamador"
# ---- ponta a ponta: o stub do docker (filho do verificar-release) NAO herda 8 nem 9 ----
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"; R="$TMPT/r"; repo_novo "$R"; faz_tag "$R" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
CFG="$TMPT/cfg"; mkdir -p "$CFG"; chmod 700 "$CFG"; SAIDA="$TMPT/saida"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"; LOG="$TMPT/stub.log"; : >"$LOG"; rm -f "$LOG.fd"
run iso setsid -w env TRUST_ENTRADA="$TMPT/dig-ok" TRUST_SAIDA="$TMPT/tela" PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R" --tag v1.0.0 --perfil hml --namespace exemplo-ns --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/novo-trust.env"
assert_rc 0 "1a instalacao com a confirmacao digitada (terminal de teste) verifica"; assert_eq 1 "$([[ $(grep -c . "$LOG") -ge 2 ]] && echo 1 || echo 0)" "o docker (filho) rodou: o teste e valido"
assert_sem_arquivo "$LOG.fd" "o filho (docker) NAO herdou os descritores 8 e 9 da confirmacao"
resumo
