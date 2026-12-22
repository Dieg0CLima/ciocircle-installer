#!/usr/bin/env bash
# Entradas: regex de release (nunca casa o ensaio), HUB_HOST, nomes, digests, valor de arquivo, variavel herdada, lista de TLDs.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
# shellcheck source=lib/verify.sh
source "$RAIZ/lib/verify.sh"

tag_rc() { verify_tag_regex "$1" 2>/dev/null; echo $?; }
for t in v0.0.1 v1.0.0 v1.10.0 v123456789.0.1 v0.0.0; do assert_eq 0 "$(tag_rc "$t")" "tag de release $t passa"; done
for t in v0.0.0-ensaio.1 v0.0.0-ensaio.2 v0.0.0-ensaio v0.0.0-ensaio.99 v0.0.0-ensaio.0 v0.0.0-ensaio2; do assert_eq 2 "$(tag_rc "$t")" "ensaio $t recusado com codigo proprio (mesmo FORA do revogados)"; done
for t in v01.0.0 v1.00.0 v1.0.00 v1.0 v1 1.0.0 V1.0.0 v1.0.0-rc1 v1.0.0x ' v1.0.0' 'v1.0.0 ' v1.0.0. v1234567890.0.0 vx.y.z '' $'v1.0.0\nfoo' $'v1.0.0\n' $'v1.0.0\r' $'\ufeffv1.0.0' $'v1.0.0\u202e' $'v1.0.\u200b0' 'v1.0.0;ls' 'v1.0.0$(ls)'; do assert_eq 1 "$(tag_rc "$t")" "fora do padrao: ${t//[^[:print:]]/?}"; done
run verify_tag_regex v0.0.0-ensaio.1; assert_contem "$RUN_OUT" 'ensaio' "mensagem propria do ensaio"

# HUB_HOST (tabela fixa, a mesma do web: paridade em hosts_paridade_test.sh)
host_rc() { input_hub_host "$1" 2>/dev/null; echo $?; }
for h in $'hub.exemplo.com\n' $'hub.exemplo.com\nx' $'hub.exemplo.com\r' $'hub.exemplo.\u202ecom' $'hub.exemplo.\u200bcom' 'hub.exemplo.com$(id)' "hub.exemplo.com'" 'hub.exemplo.com"' 'hub.exemplo.com;' 'hub.exemplo.com/..' 'hub.exemplo.com ' ''; do
  assert_eq 1 "$(host_rc "$h")" "HUB_HOST hostil recusado: ${h//[^[:print:]]/?}"
done
run input_hub_host 'localhost'; assert_contem "$RUN_OUT" HUB_HOST "recusa cita o NOME do campo"; assert_nao_contem "$RUN_OUT" 'localhost' "e nunca o valor"

# lista de TLDs: a do codigo = o arquivo = a constante literal (mutantes: tirar um TLD, arquivo sem newline/ordem trocada)
assert_eq "$TLDS_SHA256" "$(sha256sum "$RAIZ/tlds-reservados.txt" | cut -d' ' -f1)" "sha256 de tlds-reservados.txt"
assert_eq "$(cat "$RAIZ/tlds-reservados.txt")" "$(printf '%s\n' "${TLDS_RESERVADOS[@]}")" "a lista do codigo e igual ao arquivo (mesma ordem)"
assert_eq 'localhost local internal lan invalid' "${TLDS_RESERVADOS[*]}" "lista canonica"
assert_eq 0 "$(tail -c1 "$RAIZ/tlds-reservados.txt" | od -An -c | grep -c '\\n' | awk '{print ($1==1)?0:1}')" "o arquivo termina com newline"

# nomes, digest, sha
run input_nome_ghcr exemplo-ns NS; assert_rc 0 "namespace valido"
for n in Exemplo -abc 'a/b' 'a b' '' "$(printf 'a%.0s' $(seq 41))" $'a\nb'; do run input_nome_ghcr "$n" NS; assert_rc_diferente_de_zero "namespace invalido '${n:0:12}'"; done
run input_digest "$D_API"; assert_rc 0 "digest valido"
for d in latest "sha256:abc" "sha256:$(printf 'g%.0s' $(seq 64))" "sha1:$(printf '1%.0s' $(seq 64))" "$D_API " " $D_API" "${D_API}0" "ghcr.io/x@$D_API"; do run input_digest "$d"; assert_rc_diferente_de_zero "digest invalido '${d:0:20}'"; done
run input_sha40 "$SHA_API"; assert_rc 0 "sha valido"
run input_sha40 "${SHA_API:0:39}"; assert_rc_diferente_de_zero "sha curto"
run input_sha40 "${SHA_API^^}"; assert_rc_diferente_de_zero "sha em maiusculas"

# valor de arquivo: NUL, CR, BOM, mais de uma linha, vazio; ultima linha sem newline e aceita
vf() { printf '%b' "$1" >"$TMPT/vf"; run input_arquivo_valor "$TMPT/vf" CAMPO; }
vf 'hub.exemplo.com\n'; assert_rc 0 "valor com newline final"; input_arquivo_valor "$TMPT/vf" CAMPO; assert_eq hub.exemplo.com "$INPUT_VALOR" "valor lido"
vf 'hub.exemplo.com'; assert_rc 0 "ultima linha sem newline aceita"
vf 'hub.exemplo.com\r\n'; assert_rc_diferente_de_zero "CRLF recusado"
vf '\xef\xbb\xbfhub.exemplo.com\n'; assert_rc_diferente_de_zero "BOM recusado"
vf 'hub\0.exemplo.com\n'; assert_rc_diferente_de_zero "NUL recusado"
vf 'a\nb\n'; assert_rc_diferente_de_zero "duas linhas recusadas"
vf 'a\nb'; assert_rc_diferente_de_zero "duas linhas sem newline final recusadas"
vf ''; assert_rc_diferente_de_zero "vazio recusado"

# variavel HERDADA do ambiente nao pula a validacao (L-7)
run env HUB_HOST=localhost GHCR_NAMESPACE=exemplo-ns GHCR_USUARIO=exemplo-ns bash -c 'source "$1/lib/input.sh"; input_validar_ambiente' _ "$RAIZ"
assert_rc_diferente_de_zero "HUB_HOST=localhost herdado e recusado"
run env HUB_HOST=hub.exemplo.com GHCR_NAMESPACE=exemplo-ns GHCR_USUARIO=exemplo-ns bash -c 'source "$1/lib/input.sh"; input_validar_ambiente' _ "$RAIZ"
assert_rc 0 "ambiente herdado valido passa"
run env HUB_HOST=hub.exemplo.com GHCR_NAMESPACE='a b' GHCR_USUARIO=exemplo-ns bash -c 'source "$1/lib/input.sh"; input_validar_ambiente' _ "$RAIZ"
assert_rc_diferente_de_zero "NAMESPACE herdado invalido e recusado"

# caminhos e anotacoes: nada de $(), aspas, ;, .., espaco, quebra de linha ou caminho relativo
for c in '/tmp/ok-1/a.b' '/x'; do run input_caminho "$c"; assert_rc 0 "caminho bom $c"; done
for c in '/tmp/$(id)' '/tmp/a;b' "/tmp/a'b" '/tmp/a"b' '/tmp/a b' '/tmp/../etc' '/tmp/a..b' 'rel/ativo' '' '/' $'/tmp/a\nb' '/tmp/a`id`' '/tmp/a|b' '/tmp/a&b' '/tmp/a>b'; do
  run input_caminho "$c"; assert_rc_diferente_de_zero "caminho recusado '${c//[^[:print:]]/?}'"
done
for a in v1.0.0 v1.2.3 ok_1-2.x; do run input_anotacao "$a"; assert_rc 0 "anotacao boa $a"; done
for a in 'a b' 'a"b' 'a;b' 'a/b' '' "$(printf 'a%.0s' $(seq 65))" $'a\nb' 'a$b'; do run input_anotacao "$a"; assert_rc_diferente_de_zero "anotacao recusada '${a:0:10}'"; done

resumo
