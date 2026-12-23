#!/usr/bin/env bash
# fatia E (decisao do Maestro): o "verificar" NUNCA grava a ancora. Na E2 a opcao --gravar-trust SOME: no MEIO da linha e "argumento desconhecido", como
# ULTIMO argumento e "exige um valor" (rc 2, no INICIO, antes de git/docker/cosign, sem tocar em arquivo). Sem trust.env a confirmacao DIGITADA continua (compara, segue se bater, falha se nao), nada e
# gravado e o fim avisa em destaque; com trust.env guardado (root 0644) compara sem perguntar e nao avisa.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
CH="$TMPT/chaves"; chave_nova "$CH" k1; signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
FP1="$(fp_da_chave "$CH/k1")"; PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"
NS=exemplo-ns; CFG="$TMPT/cfg"; mkdir -p "$CFG"; chmod 700 "$CFG"
R="$TMPT/r"; repo_novo "$R"; faz_tag "$R" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
AREA="$TMPT/area"; mkdir -p "$AREA"; chmod 700 "$AREA"; CONT=0
vr() { # TRUST_ENV ENTRADA [EXTRAS...] : bin/verificar-release com stubs; LOG do docker em $LOG
  local te=$1 entrada=$2; shift 2
  LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/saidas/s.$((++CONT))"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
  run iso setsid -w env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" INSTALADOR_TESTE=1 TRUST_ENTRADA="$entrada" "$RAIZ/bin/verificar-release" \
    --repo "$R" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$te" "$@"
}
# retrato da AREA: LISTA de caminhos+modo+tipo MAIS o hash dos arquivos (o hash so ve o que existe; a lista pega o que NAO deveria existir)
retrato() { (cd "$AREA" && find . -printf '%p %m %y\n' | sort; find . -type f -exec sha256sum {} + | sort) | sha256sum | cut -d' ' -f1; }
printf '%s\n%s\n' "$FP1" "$PUBSHA" >"$TMPT/dig-ok"

# ---- --gravar-trust (opcao REMOVIDA na E2): rc 2 no INICIO, sem tocar nada (bin/verificar-release e install.sh, no meio e como ULTIMO argumento) ----
mkdir -p "$TMPT/saidas"; escreve_trust "$AREA/t-existe.env" "$FP1" "$PUBSHA"; chmod 644 "$AREA/t-existe.env"; ANTES="$(retrato)"
for te in t-nao.env t-existe.env; do for pos in meio ultimo; do
  if [[ $pos == meio ]]; then EXTRA=(--gravar-trust --slots API_DIGEST); else EXTRA=(--gravar-trust); fi
  vr "$AREA/$te" "$TMPT/dig-ok" "${EXTRA[@]}"
  assert_rc 2 "bin/verificar-release --gravar-trust ($pos, $te): erro de uso (rc 2)"
  if [[ $pos == meio ]]; then
    assert_contem "$RUN_OUT" 'argumento desconhecido: --gravar-trust' "($pos) a mensagem e 'argumento desconhecido'"
    assert_nao_contem "$RUN_OUT" 'exige um valor' "($pos) nao e a mensagem de opcao sem valor"
  else
    assert_contem "$RUN_OUT" 'a opcao --gravar-trust exige um valor' "($pos) a mensagem e 'exige um valor' (a checagem de valor vem antes do case)"
    assert_nao_contem "$RUN_OUT" 'argumento desconhecido' "($pos) nao e a mensagem de argumento desconhecido"
  fi
  assert_nao_contem "$RUN_OUT" "$FP1" "($pos) nao ecoa o fingerprint"
  assert_eq "" "$(cat "$LOG")" "($pos) log do stub docker VAZIO: recusou antes de git/cosign/docker"
  [[ $te != t-nao.env ]] || assert_sem_arquivo "$AREA/t-nao.env" "($pos) o trust.env nao foi criado"
  assert_eq "" "$(find "$TMPT/saidas" -name verificado.env | tr -d '\n')" "($pos) nenhum verificado.env gravado"
done; done
assert_eq "$ANTES" "$(retrato)" "retrato (lista+modo+hash) da area igual antes e depois das recusas, com --trust-env existente E ausente (a saida do vr fica fora da area)"
run iso env INSTALADOR_TESTE=1 bash "$RAIZ/install.sh" verificar --tag v1.0.0 --perfil hml --repo "$R" --gravar-trust
assert_rc 2 "install.sh verificar --gravar-trust (ultimo argumento): erro de uso"; assert_contem "$RUN_OUT" 'a opcao --gravar-trust exige um valor' "install.sh (ultimo): 'exige um valor'"
assert_nao_contem "$RUN_OUT" "$FP1" "install.sh (ultimo): nao ecoa o fingerprint"
run iso env INSTALADOR_TESTE=1 bash "$RAIZ/install.sh" verificar --tag v1.0.0 --perfil hml --repo "$R" --gravar-trust --slots API_DIGEST
assert_rc 2 "install.sh verificar --gravar-trust (meio): erro de uso"; assert_contem "$RUN_OUT" 'argumento desconhecido: --gravar-trust' "install.sh (meio): 'argumento desconhecido'"
assert_nao_contem "$RUN_OUT" 'exige um valor' "install.sh (meio): nao e 'exige um valor'"
assert_nao_contem "$RUN_OUT" "$FP1" "install.sh (meio): nao ecoa o fingerprint"
assert_eq "$ANTES" "$(retrato)" "retrato da area igual depois dos casos do install.sh (nada tocado)"
run iso env INSTALADOR_TESTE=1 bash "$RAIZ/install.sh" ajuda; assert_nao_contem "$RUN_OUT" 'gravar-trust' "o uso nao anuncia mais --gravar-trust"

# ---- sem trust.env: a confirmacao DIGITADA compara; bate = segue; nao bate = falha; NADA e gravado; o fim avisa em destaque ----
ANTES="$(retrato)"
vr "$AREA/t-nao.env" "$TMPT/dig-ok"; assert_rc 0 "digitado inteiro e igual: passa"
assert_contem "$RUN_OUT" 'a ancora nao esta guardada' "aviso em destaque no FIM"; assert_contem "$RUN_OUT" 'install.sh preparar' "o aviso manda o root usar o preparar"
assert_contem "$RUN_OUT" 'ATENCAO' "o aviso e um bloco ATENCAO"
assert_sem_arquivo "$AREA/t-nao.env" "nada gravado onde o trust.env ficaria"
assert_eq "" "$(find "$AREA" -maxdepth 1 \( -name '*.env' ! -name t-existe.env -o -name '.trust*' \) | tr -d '\n')" "nenhum trust.env nem temporario na area"
printf '%s\n%s\n' "$FP1" 'errado' >"$TMPT/dig-ruim"; vr "$AREA/t-nao.env" "$TMPT/dig-ruim"; assert_rc_diferente_de_zero "digitado diferente: falha"
vr "$AREA/t-nao.env" /nonexistent; assert_rc_diferente_de_zero "sem trust.env e sem terminal: falha"; assert_contem "$RUN_OUT" 'nao esta guardada' "diz que a ancora falta"
assert_sem_arquivo "$AREA/t-nao.env" "nada gravado apos as falhas"

# ---- com trust.env guardado (dono da ancora, 0644): compara SEM perguntar e NAO avisa; modo errado e RECUSADA (mensagem propria) ----
escreve_trust "$AREA/t-ok.env" "$FP1" "$PUBSHA"; chmod 644 "$AREA/t-ok.env"
vr "$AREA/t-ok.env" /nonexistent; assert_rc 0 "guardado: passa sem terminal"; assert_nao_contem "$RUN_OUT" 'a ancora nao esta guardada' "guardado: sem aviso"
chmod 666 "$AREA/t-ok.env"
vr "$AREA/t-ok.env" /nonexistent; assert_rc_diferente_de_zero "ancora com modo 0666 e recusada (sem terminal)"; assert_contem "$RUN_OUT" 'RECUSADA' "mensagem propria: existe mas foi recusada (nao 'primeira instalacao')"
vr "$AREA/t-ok.env" "$TMPT/dig-ok"; assert_rc 0 "ancora recusada + digitado igual: passa (a digitacao e o valor do PO)"; assert_contem "$RUN_OUT" 'a ancora nao esta guardada' "e o fim avisa que nao esta guardada"
chmod 644 "$AREA/t-ok.env"

# ---- trust_gravar (para a E2): teste DIRETO da funcao ----
UID_="$(id -u)"; G="$TMPT/gdir"; mkdir -p "$G"
gr() { run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="${UIDX:-$UID_}" bash -c 'source "$1/lib/verify.sh"; trust_gravar "$2" "$3" "$4"' _ "$RAIZ" "$@"; }
gr "$G/a.env" "$FP1" "$PUBSHA"; assert_rc 0 "grava"; assert_eq "644 $(id -un)" "$(stat -c '%a %U' "$G/a.env")" "0644 e dono = o da ancora"
assert_eq "$(printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s' "$FP1" "$PUBSHA")" "$(cat "$G/a.env")" "conteudo exato"
assert_eq 1 "$(find "$G" -mindepth 1 | wc -l)" "sem temporario residual"
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$UID_" bash -c 'source "$1/lib/verify.sh"; declare -f trust_gravar' _ "$RAIZ"; assert_contem "$RUN_OUT" 'mv -T' "gravacao atomica (mv -T)"; assert_contem "$RUN_OUT" 'chmod 644' "modo 0644"
UIDX=4242 gr "$G/b.env" "$FP1" "$PUBSHA"; assert_rc_diferente_de_zero "quem nao e o dono da ancora e recusado"; assert_sem_arquivo "$G/b.env" "nada gravado"
ln -s "$G/a.env" "$G/elo.env"; gr "$G/elo.env" "$FP1" "$PUBSHA"; assert_rc_diferente_de_zero "destino que e LINK e recusado"; assert_eq "$FP1" "$(grep -m1 '^TRUST_SIGNER_FP=' "$G/a.env" | cut -d= -f2)" "o alvo do link nao foi tocado"
assert_contem "$RUN_OUT" 'link ou nao e arquivo comum' "destino link: recusa pela checagem EXPLICITA (o mv -n varia entre versoes do coreutils)"
mkdir "$G/dir.env"; gr "$G/dir.env" "$FP1" "$PUBSHA"; assert_rc_diferente_de_zero "destino diretorio e recusado"
resumo
