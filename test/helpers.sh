# shellcheck shell=bash
# Helpers dos testes (bash puro, sem rede). Cada arquivo *_test.sh faz source deste e termina com "resumo".
# shellcheck source=test/constantes.sh
RAIZ="${INSTALADOR_RAIZ:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$RAIZ/test/constantes.sh"
export LC_ALL=C
# Fatia E: a ancora trust.env e de ROOT por padrao; nos testes ela pertence a quem roda (o gancho so vale com INSTALADOR_TESTE=1).
export INSTALADOR_UID_ANCORA
INSTALADOR_UID_ANCORA="$(id -u)"
export SENTINELA_SEGREDO='SENTINELA-7f3a91c2d4e58b60'
N_ASSERT=0
N_FALHA=0
TMPT="$(mktemp -d)"
trap 'rm -rf -- "$TMPT"' EXIT
ISO_HOME="$TMPT/home"
mkdir -p "$ISO_HOME"

falha() { N_FALHA=$((N_FALHA + 1)); printf 'FALHA (%s): %s\n' "${FUNCNAME[1]:-?}" "$*" >&2; }
afirma() { N_ASSERT=$((N_ASSERT + 1)); }

assert_eq() { afirma; [[ $1 == "$2" ]] || falha "$3 (esperado '$1', veio '$2')"; }
assert_rc() { afirma; [[ $1 == "$RUN_RC" ]] || falha "$2 (rc esperado $1, veio $RUN_RC; saida: ${RUN_OUT:0:300})"; }
assert_rc_diferente_de_zero() { afirma; [[ $RUN_RC != 0 ]] || falha "$1 (deveria reprovar; saida: ${RUN_OUT:0:300})"; }
assert_contem() { afirma; [[ $1 == *"$2"* ]] || falha "$3 (nao contem '$2' em '${1:0:300}')"; }
assert_nao_contem() { afirma; [[ $1 != *"$2"* ]] || falha "$3 (contem '$2')"; }
assert_arquivo() { afirma; [[ -e $1 ]] || falha "$2 (arquivo ausente: $1)"; }
assert_sem_arquivo() { afirma; [[ ! -e $1 && ! -L $1 ]] || falha "$2 (arquivo existe: $1)"; }

# Fatia E: a ancora trust.env e de root por padrao; os testes a tem como de quem roda, e isso so vale com INSTALADOR_TESTE=1 (iso o define;
# os testes de PRODUCAO tiram a variavel com env -u).
# Isolamento (S-1): HOME temporario, sem gitconfig global/sistema, sem agent, sem prompt.
iso() { env -u SSH_AUTH_SOCK INSTALADOR_TESTE=1 HOME="$ISO_HOME" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 "$@"; }

# run COMANDO...: guarda saida (stdout+stderr) em RUN_OUT e o codigo em RUN_RC; varre o SENTINELA a cada chamada (S-6).
contem_sentinela() { [[ $1 == *"$SENTINELA_SEGREDO"* ]]; }
run() {
  RUN_OUT="$("$@" 2>&1 </dev/null)" && RUN_RC=0 || RUN_RC=$?
  afirma
  if contem_sentinela "$RUN_OUT"; then falha "SENTINELA impresso na saida"; fi
}

resumo() {
  printf '%s: %d asserções, %d falhas\n' "$(basename "$0")" "$N_ASSERT" "$N_FALHA"
  [[ $N_FALHA -eq 0 ]]
}

# ---- fixtures de repositorio com chaves DESCARTAVEIS (nunca a chave do PO, nunca ~/.ssh, nunca o agent) ----
SHA_API=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
SHA_WEB=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
D_API="sha256:$(printf '1%.0s' $(seq 64))"
D_WEB="sha256:$(printf '2%.0s' $(seq 64))"
D_HML="sha256:$(printf '3%.0s' $(seq 64))"

chave_nova() { # DIR NOME : cria DIR/NOME (privada, sem senha) e DIR/NOME.pub
  mkdir -p "$1"
  ssh-keygen -q -t ed25519 -N '' -C descartavel -f "$1/$2" >/dev/null
}
signers_de() { # PUB PRINCIPAL : linha de allowed_signers
  printf '%s namespaces="git" %s\n' "$2" "$(cut -d' ' -f1,2 "$1")"
}
digests_ok() {
  printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_WEB" "$D_HML"
}
repo_novo() { # DIR
  mkdir -p "$1"
  iso git -C "$1" init -q -b main
}
# faz_tag REPO TAG CHAVE_PRIVADA ALLOWED_SIGNERS_ARQ DIGESTS_ARQ REVOGADOS_ARQ [EMAIL_TAGGER]
faz_tag() {
  local repo=$1 tag=$2 chave=$3 sig=$4 dig=$5 rev=$6 email=${7:-tagger@example.test}
  # rev "-" = tag SEM releases/revogados.txt
  mkdir -p "$repo/trust" "$repo/releases"
  cp "$sig" "$repo/trust/allowed_signers"
  cp "${COSIGN_PUB_ARQ:-$RAIZ/trust/cosign.pub}" "$repo/trust/cosign.pub"
  cp "$dig" "$repo/releases/$tag.digests"
  if [[ $rev != - ]]; then cp "$rev" "$repo/releases/revogados.txt"; else rm -f -- "$repo/releases/revogados.txt"; fi
  iso git -C "$repo" add -A
  iso git -C "$repo" -c user.name=t -c user.email=t@example.test commit -q -m "release $tag"
  iso env GIT_COMMITTER_EMAIL="$email" git -C "$repo" -c user.name=t -c gpg.format=ssh -c "user.signingkey=$chave" tag -s -m "release $tag" "$tag"
}
fp_da_chave() { ssh-keygen -lf "$1.pub" | cut -d' ' -f2; }
escreve_trust() { printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\n' "$2" "$3" >"$1"; chmod 600 "$1"; }
