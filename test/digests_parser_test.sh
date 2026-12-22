#!/usr/bin/env bash
# Parser FECHADO de releases/<tag>.digests: as 5 chaves que o CI imprime no resumo (B-4), nada alem.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
# shellcheck source=lib/verify.sh
source "$RAIZ/lib/verify.sh"

pf() { printf '%b' "$1" >"$TMPT/dig.txt"; digests_parse "$TMPT/dig.txt" 2>/dev/null; }
OK="API_SHA=$SHA_API\nAPI_DIGEST=$D_API\nWEB_SHA=$SHA_WEB\nWEB_DIGEST=$D_WEB\nWEB_HML_DIGEST=$D_HML\n"
pf "$OK"; assert_eq 0 $? "o bloco copiado do resumo do CI passa (5 chaves)"
assert_eq "$D_HML" "${DIG[WEB_HML_DIGEST]}" "valor lido"
pf "# comentario\n\n$OK"; assert_eq 0 $? "comentario e linha vazia passam"
pf "${OK%\\n}"; assert_eq 0 $? "ultima linha sem newline passa"
pf "API_SHA=$SHA_API\nAPI_DIGEST=$D_API\n"; assert_eq 0 $? "so a API passa no parser (as regras do perfil sao do verificar-release)"
pf "${OK}WEB_HML_SHA=$SHA_WEB\n"; assert_eq 1 $? "WEB_HML_SHA nao existe no CI: chave desconhecida recusa"
pf "${OK}FOO=bar\n"; assert_eq 1 $? "linha desconhecida recusa"
pf "${OK}API_DIGEST=$D_API\n"; assert_eq 1 $? "chave repetida recusa"
pf "$OK\r\n"; assert_eq 1 $? "CRLF recusa"
pf "\xef\xbb\xbf$OK"; assert_eq 1 $? "BOM recusa"
pf "API_SHA=$SHA_API\0\nAPI_DIGEST=$D_API\n"; assert_eq 1 $? "NUL recusa"
pf "API_DIGEST=\"$D_API\"\n"; assert_eq 1 $? "aspas recusam"
pf "API_DIGEST=$D_API ;ls\n"; assert_eq 1 $? "ponto e virgula recusa"
pf "API_DIGEST=\$(ls)\n"; assert_eq 1 $? "substituicao de comando recusa"
pf "API_DIGEST=sha256:abc\n"; assert_eq 1 $? "digest curto recusa"
pf "API_DIGEST=latest\n"; assert_eq 1 $? "tag de imagem recusa"
pf "API_SHA=${SHA_API:0:39}\n"; assert_eq 1 $? "sha curto recusa"
pf "api_digest=$D_API\n"; assert_eq 1 $? "chave em minusculas recusa"
pf " API_DIGEST=$D_API\n"; assert_eq 1 $? "espaco antes da chave recusa"
digests_parse "$TMPT/inexistente" 2>/dev/null; assert_eq 1 $? "arquivo ausente recusa"

# revogados: igualdade EXATA de linha, comentario ignorado, linha invalida recusa o arquivo
printf '# x\n%s\n\n' "$D_API" >"$TMPT/rev"
assert_eq "$D_API" "$(revogados_ler "$TMPT/rev")" "revogados lidos"
printf '%s extra\n' "$D_API" >"$TMPT/rev2"; revogados_ler "$TMPT/rev2" >/dev/null 2>&1; assert_eq 1 $? "linha com sufixo recusa o arquivo"
printf 'latest\n' >"$TMPT/rev3"; revogados_ler "$TMPT/rev3" >/dev/null 2>&1; assert_eq 1 $? "linha que nao e digest recusa"

# paridade de flags com os workflows (N-1): so "-a sha=" e acrescentado; fixtures com a origem anotada
for fx in api web; do
  assert_contem "$(cat "$RAIZ/test/fixtures/workflow-$fx-verify.txt")" "origem" "fixture $fx anota a origem"
done
base_api="$(sed -n 's/^V="\(.*\)"$/\1/p' "$RAIZ/test/fixtures/workflow-api-verify.txt")"
base_web="$(sed -n 's/^V="\(.*\)"$/\1/p' "$RAIZ/test/fixtures/workflow-web-verify.txt")"
assert_eq "$base_api" "$base_web" "as flags base sao as mesmas nos dois workflows"
assert_eq '--key /cosign.pub --insecure-ignore-tlog=true' "$base_api" "flags base"
linha_instalador() { # SLOT -> linha de flags do instalador sem a parte do docker
  local log="$TMPT/p.log"; : >"$log"
  STUB_LOG="$log" PATH="$RAIZ/test/stubs:$PATH" verify_slot "$1" "$2" "$3" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns >/dev/null 2>&1
  sed -n 's/.* verify \(.*\) ghcr\.io.*/\1/p' "$log"
}
esperado_api="$base_api -a ambiente=release -a componente=api -a tag=v1.0.0"
esperado_hml="$base_api -a ambiente=homologacao -a componente=web-hml -a tag=v1.0.0"
assert_eq "$esperado_api -a sha=$SHA_API" "$(linha_instalador API_DIGEST "$D_API" "$SHA_API")" "API: flags do workflow + SO -a sha"
assert_eq "$esperado_hml -a sha=$SHA_WEB" "$(linha_instalador WEB_HML_DIGEST "$D_HML" "$SHA_WEB")" "web-hml: flags do workflow + SO -a sha"
for linha in "cv verify \$V -a ambiente=release -a componente=api -a \"tag=\${TAG}\"" ; do assert_contem "$(cat "$RAIZ/test/fixtures/workflow-api-verify.txt")" "$linha" "a fixture da API e a linha do workflow"; done
assert_contem "$(cat "$RAIZ/test/fixtures/workflow-web-verify.txt")" 'componente=web-hml -a "tag=${TAG}"' "a fixture do web traz o web-hml"

# CR so no comentario tambem recusa (a regra vale para o arquivo inteiro)
pf "# comentario\r\n$OK"; assert_eq 1 $? "CR em linha de comentario recusa"

# verify_slot: cada entrada e validada ANTES de chamar o conteiner (stub registra qualquer chamada)
LOGV="$TMPT/vs.log"
vs() { : >"$LOGV"; STUB_LOG="$LOGV" PATH="$RAIZ/test/stubs:$PATH" verify_slot "$@" >/dev/null 2>&1; echo $?; }
IMG_OK='ghcr.io/sigstore/cosign/cosign@sha256:b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31'
assert_eq 0 "$(vs API_DIGEST "$D_API" "$SHA_API" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns "$IMG_OK")" "verify_slot com entradas validas passa"
assert_eq 1 "$(vs API_DIGEST 'sha256:abc' "$SHA_API" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns)" "digest malformado recusa"
assert_eq "" "$(cat "$LOGV")" "digest malformado: nenhuma chamada ao conteiner"
assert_eq 1 "$(vs API_DIGEST "$D_API" "${SHA_API:0:39}" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns)" "sha curto recusa (-a sha= so com 40 hex)"
assert_eq "" "$(cat "$LOGV")" "sha curto: nenhuma chamada"
assert_eq 1 "$(vs API_DIGEST "$D_API" 'xyz; ls' v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns)" "sha com injecao recusa"
assert_eq 1 "$(vs API_DIGEST "$D_API" "$SHA_API" 'v1.0.0 -a x=y' /tmp/x/cosign.pub /tmp/cfg exemplo-ns)" "tag com espaco recusa"
assert_eq 1 "$(vs API_DIGEST "$D_API" "$SHA_API" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns 'ghcr.io/sigstore/cosign/cosign:v2.4.1')" "imagem do cosign por TAG recusa"
assert_eq "" "$(cat "$LOGV")" "imagem por tag: nenhuma chamada"
assert_eq 1 "$(vs OUTRO_DIGEST "$D_API" "$SHA_API" v1.0.0 /tmp/x/cosign.pub /tmp/cfg exemplo-ns)" "slot desconhecido recusa"
assert_eq 1 "$(vs API_DIGEST "$D_API" "$SHA_API" v1.0.0 /tmp/x/cosign.pub /tmp/cfg 'Ex Ns')" "namespace invalido recusa"

resumo
