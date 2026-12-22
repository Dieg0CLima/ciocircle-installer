#!/usr/bin/env bash
# verify-tag REAL: git e ssh-keygen verdadeiros, chaves DESCARTAVEIS em mktemp, HOME/gitconfig/agent isolados (S-1, L-C-2).
# Nunca a chave do PO, nunca ~/.ssh, nunca o agent. Se faltar ssh-keygen o teste FALHA (0 skips).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
command -v ssh-keygen >/dev/null || { echo 'FALHA: ssh-keygen ausente' >&2; exit 1; }

# ---- isolamento provado (mutante: o teste le o gitconfig/agent do usuario) ----
export SSH_AUTH_SOCK=/tmp/agente-que-nao-pode-ser-usado
run iso printenv HOME;                  assert_eq "$ISO_HOME" "$RUN_OUT" "HOME isolado"
run iso printenv GIT_CONFIG_GLOBAL;     assert_eq /dev/null "$RUN_OUT" "GIT_CONFIG_GLOBAL=/dev/null"
run iso printenv GIT_CONFIG_NOSYSTEM;   assert_eq 1 "$RUN_OUT" "GIT_CONFIG_NOSYSTEM=1"
run iso printenv SSH_AUTH_SOCK;         assert_rc_diferente_de_zero "SSH_AUTH_SOCK desfeito"

# ---- chaves e repositorio ----
CH="$TMPT/chaves"
chave_nova "$CH" k1; chave_nova "$CH" k2
signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
signers_de "$CH/k2.pub" ciocircle-release >"$TMPT/sig2"   # MESMO principal, outra chave
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"
REPO="$TMPT/repo"; repo_novo "$REPO"
faz_tag "$REPO" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$REPO" v1.0.1 "$CH/k2" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"                       # assinada por OUTRA chave, signers = k1
faz_tag "$REPO" v1.0.2 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev" outro-tagger@example.test  # e-mail diferente, chave certa
iso git -C "$REPO" tag v1.0.3                                                              # tag LEVE
faz_tag "$REPO" v1.0.4 "$CH/k2" "$TMPT/sig2" "$TMPT/dig" "$TMPT/rev"                       # signers da tag com k2 (chave nova, mesmo principal)
iso git -C "$REPO" update-ref refs/tags/v1.2.0 "$(iso git -C "$REPO" rev-parse refs/tags/v1.0.0)"   # REPLAY: ref v1.2.0 -> objeto assinado de v1.0.0

vt() { run iso bash -c 'source "$1/lib/verify.sh"; verify_git_tag "$2" "$3" "$4" && printf "%s|%s\n" "$VERIFY_FP" "$VERIFY_PRINCIPAL"' _ "$RAIZ" "$REPO" "$1" "$2"; }

FP1="$(fp_da_chave "$CH/k1")"; FP2="$(fp_da_chave "$CH/k2")"
vt v1.0.0 "$TMPT/sig1"; assert_rc 0 "tag boa passa";                                   assert_eq "$FP1|ciocircle-release" "$RUN_OUT" "fingerprint e principal reais (S-2)"
vt v1.0.2 "$TMPT/sig1"; assert_rc 0 "tagger com e-mail diferente e chave certa passa"; assert_eq "$FP1|ciocircle-release" "$RUN_OUT" "o e-mail do tagger nao importa"
vt v1.0.1 "$TMPT/sig1"; assert_rc_diferente_de_zero "chave OUTRA reprova"
vt v1.0.3 "$TMPT/sig1"; assert_rc_diferente_de_zero "tag leve reprova";                assert_contem "$RUN_OUT" 'nao e anotada' "mensagem da tag leve"
vt v1.2.0 "$TMPT/sig1"; assert_rc_diferente_de_zero "REPLAY: ref v1.2.0 -> objeto de v1.0.0 reprova (G-1)"; assert_contem "$RUN_OUT" 'cabecalho' "mensagem do replay"
vt v9.9.9 "$TMPT/sig1"; assert_rc_diferente_de_zero "tag inexistente reprova"
vt v1.0.4 "$TMPT/sig2"; assert_rc 0 "assinada por k2 com signers k2 passa no verify-tag";  assert_eq "$FP2|ciocircle-release" "$RUN_OUT" "mesmo principal, OUTRA chave: o fingerprint distingue (nao o nome)"

# ---- ancora guardada x confirmacao digitada (C-1, L-C-3, N-4) ----
PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
tc() { run setsid -w env INSTALADOR_TESTE=1 bash -c 'source "$1/lib/verify.sh"; trust_conferir "$2" "$3" "$4"' _ "$RAIZ" "$1" "$2" "$3"; }
escreve_trust "$TMPT/trust.env" "$FP1" "$PUBSHA"
tc "$TMPT/trust.env" "$FP1" "$PUBSHA";       assert_rc 0 "guardado igual passa sem pergunta"
rm -f "$TMPT/trust-ausente.env"
tc "$TMPT/trust-ausente.env" "$FP1" "$PUBSHA"; assert_rc_diferente_de_zero "sem trust.env e SEM terminal recusa (nunca confia na primeira vez em silencio)"
assert_contem "$RUN_OUT" 'sem terminal' "mensagem sem terminal"
tc "$TMPT/trust.env" "$FP2" "$PUBSHA";       assert_rc_diferente_de_zero "fingerprint novo sem confirmacao recusa"
tc "$TMPT/trust.env" "$FP1" "$(printf 'f%.0s' $(seq 64))"; assert_rc_diferente_de_zero "cosign.pub com sha novo sem confirmacao recusa"
printf '%s\n%s\n' "$FP2" "$PUBSHA" >"$TMPT/dig1"
INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig1" tc "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"; assert_rc 0 "1a instalacao com o valor COMPLETO digitado passa (fingerprint e sha)"
printf 'sim\nsim\n' >"$TMPT/dig2"
INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig2" tc "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"; assert_rc_diferente_de_zero "'sim' NAO passa"
printf '%s\n%s\n' "${FP2:0:20}" "$PUBSHA" >"$TMPT/dig3"
INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig3" tc "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"; assert_rc_diferente_de_zero "fingerprint PARCIAL nao passa"
printf '%s\n%s\n' "$FP2" "${PUBSHA:0:20}" >"$TMPT/dig4"
INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig4" tc "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"; assert_rc_diferente_de_zero "sha parcial do cosign.pub nao passa"
printf '%s\n%s\n' "$FP1" "$PUBSHA" >"$TMPT/dig5"
INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig5" tc "$TMPT/trust.env" "$FP2" "$PUBSHA"; assert_rc_diferente_de_zero "mudanca de chave com a confirmacao do valor ANTIGO recusa"

# ---- L-C-SC1/D-4: o PRINCIPAL tambem e conferido (ancora = fingerprint; principal = coerencia) ----
K1="$(cut -d' ' -f1,2 "$CH/k1.pub")"
printf 'outro namespaces="git" %s\n' "$K1" >"$TMPT/sig-outro"
printf 'outro namespaces="git" %s\nciocircle-release namespaces="git" %s\n' "$K1" "$K1" >"$TMPT/sig-2p-outro-primeiro"
printf 'ciocircle-release namespaces="git" %s\noutro namespaces="git" %s\n' "$K1" "$K1" >"$TMPT/sig-2p-certo-primeiro"
vt v1.0.0 "$TMPT/sig-outro";               assert_rc_diferente_de_zero "mesma chave guardada, principal 'outro' recusa"; assert_contem "$RUN_OUT" 'principal' "mensagem do principal"
vt v1.0.0 "$TMPT/sig-2p-outro-primeiro";   assert_rc_diferente_de_zero "mesma chave em 2 principais: o PRIMEIRO casa ('outro') e recusa"
vt v1.0.0 "$TMPT/sig-2p-certo-primeiro";   assert_rc 0 "mesma chave em 2 principais com ciocircle-release primeiro passa"
run iso bash -c 'source "$1/lib/verify.sh"; verify_git_tag "$2" v1.0.0 "$3"; printf "[%s]" "$VERIFY_FP"' _ "$RAIZ" "$REPO" "$TMPT/sig-outro"
assert_contem "$RUN_OUT" '[]' "principal recusado ZERA o fingerprint (nunca sobra valor de uma tag recusada)"
# principal VAZIO / saida crua: git de mentira que so imprime a linha de verificacao
mkdir -p "$TMPT/sg"
cat >"$TMPT/sg/git" <<'GIT'
#!/usr/bin/env bash
case "$*" in
  *cat-file\ -t*) echo tag ;;
  *cat-file\ tag*) printf 'object x\ntype commit\ntag v1.0.0\n\nmsg\n' ;;
  *verify-tag*) printf '%s\n' "$FAKE_VT" ;;
esac
GIT
chmod 755 "$TMPT/sg/git"
FP43="SHA256:$(printf 'A%.0s' $(seq 43))"
fakevt() { run env PATH="$TMPT/sg:$PATH" FAKE_VT="$1" bash -c 'source "$1/lib/verify.sh"; verify_git_tag /x v1.0.0 /y && printf "%s|%s" "$VERIFY_FP" "$VERIFY_PRINCIPAL"' _ "$RAIZ"; }
fakevt "Good \"git\" signature for ciocircle-release with ED25519 key $FP43"; assert_rc 0 "controle: saida bem formada passa"; assert_eq "$FP43|ciocircle-release" "$RUN_OUT" "fp e principal vem da saida"
fakevt "Good \"git\" signature for  with ED25519 key $FP43";              assert_rc_diferente_de_zero "principal VAZIO recusa"
fakevt "Good \"git\" signature with ED25519 key $FP43";                   assert_rc_diferente_de_zero "sem 'for <principal>' recusa"
fakevt "Good \"git\" signature for outro with ED25519 key $FP43";         assert_rc_diferente_de_zero "principal diferente recusa"
fakevt "lixo $FP43 ciocircle-release";                                     assert_rc_diferente_de_zero "saida crua com fp e principal fora do formato recusa"
fakevt "Good \"git\" signature for ciocircle-release-x with ED25519 key $FP43"; assert_rc_diferente_de_zero "principal com sufixo recusa (igualdade exata)"

# ---- M-D-2: o prompt e o aviso da confirmacao vao para o TERMINAL (aqui: arquivo TRUST_SAIDA), nunca para o stderr; sem o valor esperado ----
printf '%s\n%s\n' "$FP2" "$PUBSHA" >"$TMPT/dig-p"; : >"$TMPT/tela"
run setsid -w env INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig-p" TRUST_SAIDA="$TMPT/tela" bash -c 'source "$1/lib/verify.sh"; trust_conferir "$2" "$3" "$4"' _ "$RAIZ" "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"
assert_rc 0 "confirmacao com terminal de teste passa"
assert_contem "$(cat "$TMPT/tela")" 'Digite o valor COMPLETO de fingerprint da chave de tags' "o prompt do fingerprint aparece NO TERMINAL"
assert_contem "$(cat "$TMPT/tela")" 'Digite o valor COMPLETO de sha256 do cosign.pub' "o prompt do sha256 aparece no terminal"
assert_contem "$(cat "$TMPT/tela")" 'primeira instalacao exige confirmacao digitada' "o aviso da 1a instalacao aparece no terminal"
assert_nao_contem "$(cat "$TMPT/tela")" "$FP2" "o terminal NAO mostra o fingerprint esperado"
assert_nao_contem "$(cat "$TMPT/tela")" "$PUBSHA" "o terminal NAO mostra o sha256 esperado"
assert_nao_contem "$RUN_OUT" 'Digite' "o prompt NAO sai pelo stderr (o install.sh o capturaria e o operador nao veria)"
assert_nao_contem "$RUN_OUT" 'primeira instalacao' "o aviso NAO sai pelo stderr"
# em producao (sem INSTALADOR_TESTE=1) o gancho TRUST_SAIDA/TRUST_ENTRADA e ignorado: sem terminal recusa e nada vai para o arquivo
: >"$TMPT/tela2"
run setsid -w env TRUST_ENTRADA="$TMPT/dig-p" TRUST_SAIDA="$TMPT/tela2" bash -c 'source "$1/lib/verify.sh"; trust_conferir "$2" "$3" "$4"' _ "$RAIZ" "$TMPT/trust-ausente.env" "$FP2" "$PUBSHA"
assert_rc_diferente_de_zero "sem INSTALADOR_TESTE=1 os ganchos de terminal sao ignorados (sem TTY recusa)"; assert_eq "" "$(cat "$TMPT/tela2")" "nada escrito no gancho de saida em producao"

resumo
