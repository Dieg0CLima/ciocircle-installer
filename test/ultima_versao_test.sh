#!/usr/bin/env bash
# bin/ultima-versao: ordem NUMERICA, ensaio e tags fora do padrao ignorados, maior tag invalida FALHA (sem volta silenciosa).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

CH="$TMPT/chaves"; chave_nova "$CH" k1; chave_nova "$CH" k2
signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
signers_de "$CH/k2.pub" ciocircle-release >"$TMPT/sig2"
FP1="$(fp_da_chave "$CH/k1")"
PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
escreve_trust "$TMPT/trust.env" "$FP1" "$PUBSHA"
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"
uv() { run iso "$RAIZ/bin/ultima-versao" --repo "$1" --trust-env "$TMPT/trust.env" "${@:2}"; }

R="$TMPT/r"; repo_novo "$R"
for t in v1.2.0 v1.10.0 v1.9.0 v0.0.0-ensaio.1 v0.0.0-ensaio.2 v2.0.0-rc1 v10 vx.y.z; do faz_tag "$R" "$t" "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"; done
uv "$R"; assert_rc 0 "lista"; assert_eq v1.10.0 "$RUN_OUT" "ordem numerica: v1.10.0 > v1.9.0 (nao lexical); ensaio e rc ignorados"
uv "$R" --verificar; assert_rc 0 "maior tag verifica"; assert_eq v1.10.0 "$RUN_OUT" "maior verificada"

R2="$TMPT/r2"; repo_novo "$R2"
for t in v0.0.0-ensaio.1 v0.0.0-ensaio.9; do faz_tag "$R2" "$t" "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"; done
uv "$R2"; assert_rc_diferente_de_zero "so ensaio: nenhuma release"
R3="$TMPT/r3"; repo_novo "$R3"; iso git -C "$R3" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m x
uv "$R3"; assert_rc_diferente_de_zero "sem tags"

# maior tag com assinatura de OUTRA chave: FALHA, nao volta para a anterior (S-5)
R4="$TMPT/r4"; repo_novo "$R4"
faz_tag "$R4" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$R4" v1.1.0 "$CH/k2" "$TMPT/sig2" "$TMPT/dig" "$TMPT/rev"
uv "$R4"; assert_rc 0 "sem --verificar so lista"; assert_eq v1.1.0 "$RUN_OUT" "lista a maior"
uv "$R4" --verificar; assert_rc_diferente_de_zero "maior com chave nao guardada FALHA (sem fallback para v1.0.0)"; assert_nao_contem "$RUN_OUT" 'v1.0.0' "nunca sugere a anterior"
R5="$TMPT/r5"; repo_novo "$R5"
faz_tag "$R5" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
iso git -C "$R5" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m y; iso git -C "$R5" tag v1.1.0
uv "$R5" --verificar; assert_rc_diferente_de_zero "maior tag LEVE falha"
uv "$R5" --verificar --trust-env "$TMPT/ausente.env"; assert_rc_diferente_de_zero "sem trust.env falha"

# so o comando rodado no repo: argumento desconhecido e caminho invalido
run iso "$RAIZ/bin/ultima-versao" --foo; assert_rc 2 "argumento desconhecido"
run iso "$RAIZ/bin/ultima-versao" --repo 'rel/../x'; assert_rc 2 "caminho invalido"

# erro do git ao listar tags e ERRO (nunca lista vazia calada)
run bash -c 'source "$1/lib/verify.sh"; tags_de_release "$2"' _ "$RAIZ" "$TMPT/nao-e-repo"; assert_rc_diferente_de_zero "tags_de_release em diretorio sem repositorio falha"

# L-C-SC1: a MAIOR tag assinada com principal diferente tambem falha em ultima-versao --verificar
printf 'outro namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$CH/k1.pub")" >"$TMPT/sig-outro"
R7="$TMPT/r7"; repo_novo "$R7"
faz_tag "$R7" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$R7" v1.1.0 "$CH/k1" "$TMPT/sig-outro" "$TMPT/dig" "$TMPT/rev"
uv "$R7" --verificar; assert_rc_diferente_de_zero "maior tag com principal diferente falha (sem fallback)"

resumo
