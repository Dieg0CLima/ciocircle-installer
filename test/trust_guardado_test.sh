#!/usr/bin/env bash
# Confianca ANCORADA FORA do repositorio (B-1/N-4): allowed_signers e cosign.pub da tag so valem se o fingerprint/sha ja estao guardados
# ou foram DIGITADOS inteiros; trust/ do repositorio publico nao e a ancora; as chaves REVOGADAS nunca passam.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

assert_eq "$ALLOWED_SIGNERS_SHA256" "$(sha256sum "$RAIZ/trust/allowed_signers" | cut -d' ' -f1)" "trust/allowed_signers e o vigente (sha FIXO)"
assert_eq "$COSIGN_PUB_SHA256" "$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)" "trust/cosign.pub e o vigente (sha FIXO)"
assert_eq 116 "$(wc -c <"$RAIZ/trust/allowed_signers" | tr -d ' ')" "allowed_signers tem 116 bytes"
assert_eq 1 "$(grep -c '' "$RAIZ/trust/allowed_signers")" "allowed_signers tem 1 linha"
assert_contem "$(cat "$RAIZ/trust/allowed_signers")" 'ciocircle-release namespaces="git" ssh-ed25519 ' "principal/namespace/tipo"
assert_nao_contem "$ALLOWED_SIGNERS_SHA256" "$ALLOWED_SIGNERS_REVOGADO_SHA256" "constantes distintas da revogada"
assert_nao_contem "$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)" "$COSIGN_PUB_REVOGADA_SHA256" "cosign.pub nao e a revogada"

CH="$TMPT/chaves"; chave_nova "$CH" k1; chave_nova "$CH" k2
signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
signers_de "$CH/k2.pub" ciocircle-release >"$TMPT/sig2"
FP1="$(fp_da_chave "$CH/k1")"; FP2="$(fp_da_chave "$CH/k2")"
PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"
NS=exemplo-ns; CFG="$TMPT/cfg"; mkdir -p "$CFG"; chmod 700 "$CFG"
CONT=0
vr() { # REPO TAG TRUST_ENV [TRUST_ENTRADA] ; --gravar-trust em GRAVAR
  local repo=$1 tag=$2 te=$3 entrada=${4:-/nonexistent}
  LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/s.$((++CONT))"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
  run iso setsid -w env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" INSTALADOR_TESTE=1 TRUST_ENTRADA="$entrada" "$RAIZ/bin/verificar-release" \
    --repo "$repo" --tag "$tag" --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$te" ${GRAVAR:+--gravar-trust}
}
R="$TMPT/r"; repo_novo "$R"; faz_tag "$R" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"

# 1a instalacao: sem trust.env e sem terminal recusa; com valor digitado INTEIRO passa e so grava com --gravar-trust
vr "$R" v1.0.0 "$TMPT/t-novo.env"; assert_rc_diferente_de_zero "sem trust.env e sem TTY recusa"; assert_eq "" "$(cat "$LOG")" "sem chamadas ao docker"
printf '%s\n%s\n' "$FP1" "$PUBSHA" >"$TMPT/dig-ok"
vr "$R" v1.0.0 "$TMPT/t-novo.env" "$TMPT/dig-ok"; assert_rc 0 "digitado inteiro passa"; assert_sem_arquivo "$TMPT/t-novo.env" "sem --gravar-trust NADA e gravado"
GRAVAR=1 vr "$R" v1.0.0 "$TMPT/t-novo.env" "$TMPT/dig-ok"; assert_rc 0 "com --gravar-trust passa"
assert_arquivo "$TMPT/t-novo.env" "trust.env gravado"; assert_eq 600 "$(stat -c '%a' "$TMPT/t-novo.env")" "trust.env 0600"
assert_eq "$(printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s' "$FP1" "$PUBSHA")" "$(cat "$TMPT/t-novo.env")" "conteudo do trust.env"
vr "$R" v1.0.0 "$TMPT/t-novo.env"; assert_rc 0 "agora, guardado: passa sem terminal"

# tag assinada por chave nova que ENVIA o proprio allowed_signers: sem a ancora guardada, recusa (trust/ da tag nao e a ancora)
faz_tag "$R" v1.1.0 "$CH/k2" "$TMPT/sig2" "$TMPT/dig" "$TMPT/rev"
vr "$R" v1.1.0 "$TMPT/t-novo.env"; assert_rc_diferente_de_zero "chave nova na tag sem confirmacao recusa"; assert_eq "" "$(cat "$LOG")" "sem chamadas ao docker"
printf 'sim\nsim\n' >"$TMPT/dig-sim"; vr "$R" v1.1.0 "$TMPT/t-novo.env" "$TMPT/dig-sim"; assert_rc_diferente_de_zero "'sim' recusa"
printf '%s\n' "$FP2" >"$TMPT/dig-fp"; vr "$R" v1.1.0 "$TMPT/t-novo.env" "$TMPT/dig-fp"; assert_rc 0 "chave nova: so o fingerprint muda, so o fingerprint e digitado (cosign.pub guardado igual)"

# cosign.pub com sha novo na tag: exige confirmacao; a REVOGADA nunca e aceita sem ela
mkdir -p "$TMPT/revogada"; cp "$RAIZ/trust/cosign.pub" "$TMPT/revogada/ok.pub"
cat >"$TMPT/revogada/cosign.pub" <<'PEM'
-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE7ZhoWYqV2Se3TxzTrblfPTli+kge
lJPKNmd5Xb4Yt9zF2I+MInkWGrosDaceD62SqjsVU3yzVBkahRHN56su9g==
-----END PUBLIC KEY-----
PEM
assert_eq "$COSIGN_PUB_REVOGADA_SHA256" "$(sha256sum "$TMPT/revogada/cosign.pub" | cut -d' ' -f1)" "controle: o PEM do teste e a chave revogada"
R2="$TMPT/r2"; repo_novo "$R2"
COSIGN_PUB_ARQ="$TMPT/revogada/cosign.pub" faz_tag "$R2" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
vr "$R2" v1.0.0 "$TMPT/t-novo.env"; assert_rc_diferente_de_zero "cosign.pub da tag com sha novo recusa sem confirmacao"; assert_eq "" "$(cat "$LOG")" "sem chamadas ao docker"

# trust.env malformado nao vale (e nao vira confianca por engano)
printf 'TRUST_SIGNER_FP=%s\n' "$FP1" >"$TMPT/t-meio.env"; vr "$R" v1.0.0 "$TMPT/t-meio.env"; assert_rc_diferente_de_zero "trust.env incompleto recusa (sem TTY)"
printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\nOUTRA=1\n' "$FP1" "$PUBSHA" >"$TMPT/t-extra.env"; vr "$R" v1.0.0 "$TMPT/t-extra.env"; assert_rc_diferente_de_zero "chave extra no trust.env recusa"

resumo
