#!/usr/bin/env bash
# 111 mutantes (112 antes da fatia E; o m66 saiu): cada um e uma copia TEMPORARIA do repositorio com UMA falha plantada; o teste que protege tem de REPROVAR.
# Mutante que sobrevive = teste cego = falha. A arvore real nunca e alterada (hash conferido antes e depois).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1

hash_arvore() { (find lib bin test trust releases -type f -print0; printf '%s\0' README.md .gitignore tlds-reservados.txt) | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1; }
ANTES="$(hash_arvore)"
MORTOS=0; VIVOS=0; N=0; SEM_ALVO=0
CP=

# mut ARQUIVO DE PARA : troca a 1a ocorrencia (MUT_TODAS=1 troca todas) dentro da COPIA; sem alvo = falha do proprio teste
mut() {
  local f="$CP/$1" c
  c="$(cat "$f"; printf x)"; c=${c%x}
  [[ $c == *"$2"* ]] || { SEM_ALVO=$((SEM_ALVO + 1)); falha "mutante $ID sem alvo em $1"; return 1; }
  if [[ ${MUT_TODAS:-0} == 1 ]]; then c=${c//"$2"/"$3"}; else c=${c/"$2"/"$3"}; fi
  printf '%s' "$c" >"$f"
}
# roda ID TESTE FUNCAO_DO_MUTANTE
roda() {
  ID=$1; local teste=$2 fn=$3 saida
  N=$((N + 1))
  CP="$TMPT/m.$N"; cp -a "$RAIZ" "$CP"; rm -rf -- "$CP/.git"
  if ! "$fn"; then VIVOS=$((VIVOS + 1)); return; fi
  saida="$(cd "$CP" && INSTALADOR_RAIZ="$CP" timeout 300 bash "test/$teste" 2>&1)"; local rc=$?
  afirma
  if (( rc != 0 )); then MORTOS=$((MORTOS + 1)); else VIVOS=$((VIVOS + 1)); falha "SOBREVIVEU $ID ($teste): ${saida: -200}"; fi
}

REGEX_OLD="'^v(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})\$'"
V=lib/verify.sh; I=lib/input.sh; VR=bin/verificar-release; UV=bin/ultima-versao; IN=install.sh
TV=verify_tag_real_test.sh; TS=verify_slots_test.sh; TI=input_test.sh; TU=ultima_versao_test.sh; TT=trust_guardado_test.sh; TD=digests_parser_test.sh; TH=higiene_test.sh; TP=hosts_paridade_test.sh; TN=install_test.sh
GIT_VT='saida="$(git -C "$repo" -c gpg.format=ssh -c "gpg.ssh.allowedSignersFile=$signers" verify-tag "refs/tags/$tag" 2>&1)" ||'
STUB_VT="saida='for ciocircle-release with ED25519 key SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'; true ||"

m01() { mut $V "$GIT_VT" "$STUB_VT"; }
m02() { mut $V "$GIT_VT" "$STUB_VT" && mut $V "  [[ \$tipo == tag ]] || { erro 'a tag nao e anotada'; return 1; }" ':' && mut $V "  [[ \${#nomes[@]} -eq 1 && \${nomes[0]} == \"\$tag\" ]] || { erro 'cabecalho tag difere da tag pedida'; return 1; }" ':'; }
m03() { mut $V "$REGEX_OLD" "'^v(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})\\.(0|[1-9][0-9]{0,8})(-ensaio\\.[0-9]+)?\$'" && mut $V 'if [[ $tag =~ $VERIFY_ENSAIO_RE ]]; then' 'if false; then'; }
m04() { mut $V '\.(0|[1-9][0-9]{0,8})$'"'" '(\.(0|[1-9][0-9]{0,8}))?$'"'"; }
m05() { mut $V "VERIFY_TAG_RE='^v(" "VERIFY_TAG_RE='v("; }
m06() { MUT_TODAS=1 mut $V '(0|[1-9][0-9]{0,8})' '([0-9]{1,9})'; }
m07() { MUT_TODAS=1 mut $V '{0,8}' '{0,}'; }
m08() { mut $V 'sort -k1,1nr -k2,2nr -k3,3nr' 'sort -k4,4r'; }
m09() { mut $V 'if verify_tag_regex "$tag" 2>/dev/null && [[ $tag =~ $VERIFY_TAG_RE ]]; then' 'if true; then'; }
m10() { mut $UV '|| { erro "a maior tag ($maior) nao verifica: nao ha volta para a anterior"; exit 1; }' '|| { read -r _ _ _ maior <<<"${lista[1]:-}"; }' && mut $UV '  [[ $VERIFY_FP == "$TRUST_FP" ]] || { erro "a maior tag ($maior) foi assinada por chave nao guardada"; exit 1; }' '  :'; }
m11() { mut $VR 'trust_conferir "$trustenv" "$VERIFY_FP" "$pubsha" || exit 1' ':'; }
m12() { mut $V 'if [[ $fp == "$TRUST_FP" && $pubsha == "$TRUST_PUB_SHA" ]]; then TRUST_GUARDADA=1; return 0; fi' 'if [[ $pubsha == "$TRUST_PUB_SHA" ]]; then TRUST_GUARDADA=1; return 0; fi'; }
m13() { mut $V 'if [[ $fp == "$TRUST_FP" && $pubsha == "$TRUST_PUB_SHA" ]]; then TRUST_GUARDADA=1; return 0; fi' 'if [[ $fp == "$TRUST_FP" ]]; then TRUST_GUARDADA=1; return 0; fi'; }
m14() { mut $V 'trust_abrir_entrada || { erro "$motivo"; return 1; }' 'trust_abrir_entrada || { erro "$motivo"; return 0; }'; }
m15() { mut $V '[[ $fp == "$TRUST_FP" && $pubsha' '[[ ${fp:0:7} == "${TRUST_FP:0:7}" && $pubsha'; }
m16() { mut $V 'VERIFY_FP=${BASH_REMATCH[2]}' 'VERIFY_FP=${BASH_REMATCH[1]}'; }
m17() { mut $VR 'objeto_da_tag "$repo" "$tag" "releases/$tag.digests" >"$TMP/digests"' 'cat "$repo/releases/$tag.digests" >"$TMP/digests"'; }
m18() { mut $V 'conteudo="$(objeto_da_tag "${1-}" "${2-}" releases/revogados.txt 2>/dev/null &&' 'conteudo="$(cat "${1-}/releases/revogados.txt" 2>/dev/null &&'; }
m19() { mut $V 'done <<<"$tags"' 'done <<<""'; }
m20() { mut $V 'docker --context default run --rm' 'true --context default run --rm'; }
m21() { mut $V 'verify --key /cosign.pub --insecure-ignore-tlog=true' 'verify --insecure-ignore-tlog=true'; }
m22() { mut $V ' -a "tag=$tag"' ''; }
m23() { mut $V '-a "tag=$tag"' '-a "tag=v0.0.1"'; }
m24() { mut $V ' -a "componente=$SLOT_COMPONENTE"' ''; }
m25() { mut $V 'API_DIGEST) SLOT_AMBIENTE=release SLOT_COMPONENTE=api' 'API_DIGEST) SLOT_AMBIENTE=release SLOT_COMPONENTE=web'; }
m26() { mut $V ' -a "sha=$sha"' ''; }
m27() { mut $VR '"${DIG[$slot]}" "${DIG[$SLOT_SHAKEY]}"' '"${DIG[$slot]}" "${DIG[WEB_SHA]}"'; }
m28() { mut $V '"ghcr.io/$ns/$SLOT_PACOTE@$digest"' '"ghcr.io/$ns/$SLOT_PACOTE:$tag"'; }
m29() { mut $V '  input_digest "$digest" DIGEST || return 1' ':'; }
m30() { mut $V "  [[ \$img =~ @sha256:[0-9a-f]{64}\$ ]] || { erro 'imagem do cosign sem digest'; return 1; }" ':'; }
m31() { mut $V '-v "$cfg:/root/.docker:ro"' '-v "$cfg:/root/.docker"'; }
m32() { mut $V '--cap-drop ALL ' ''; }
m33() { mut $VR '# --- ETAPA 6' 'docker pull "ghcr.io/$ns/ciocircle-api@${DIG[API_DIGEST]}" >/dev/null 2>&1 || true
# --- ETAPA 6'; }
m34() { mut $V 'verify --key /cosign.pub --insecure-ignore-tlog=true' 'verify --key /cosign.pub --insecure-ignore-tlog=false'; }
m35() { mut $V '      *) erro "chave desconhecida em digests: $chave"; return 1 ;;' '      *) : ;;'; }
m36() { mut $V '    [[ -z ${DIG[$chave]+x} ]] || { erro "chave repetida em digests: $chave"; return 1; }' '    :'; }
m37() { mut $VR $'hml) esperados=\'API_DIGEST,WEB_HML_DIGEST\' ;;' $'hml) esperados=\'API_DIGEST,WEB_DIGEST\' ;;' && mut $VR $'if [[ $perfil == hml ]]; then case ",$slots," in *,WEB_DIGEST,*) erro \'o perfil hml nunca verifica o slot WEB_DIGEST\'; exit 2 ;; esac; fi' ':' && mut $VR $'[[ $slots == "$esperados" || $slots == "${esperados#*,},${esperados%,*}" ]] ||' '[[ true ]] ||'; }
m38() { mut $VR $'[[ -n ${DIG[WEB_HML_DIGEST]+x} && -n ${DIG[WEB_SHA]+x} ]] ||' $'if [[ -z ${DIG[WEB_HML_DIGEST]+x} ]]; then slots=API_DIGEST; fi; [[ true ]] ||' && mut $VR $'for slot in API_DIGEST "$webslot"; do' $'for slot in API_DIGEST; do' && mut $VR $'"$webslot=${DIG[$webslot]}"' $'"$webslot=${DIG[$webslot]:-}"' && mut $VR $'== "${DIG[WEB_HML_DIGEST]}" ]]; then erro' $'== "${DIG[WEB_HML_DIGEST]:-}" ]]; then erro'; }
m39() { mut $VR "if [[ -n \${DIG[WEB_DIGEST]+x} && \${DIG[WEB_DIGEST]} == \"\${DIG[WEB_HML_DIGEST]}\" ]]; then erro 'WEB_HML_DIGEST igual a WEB_DIGEST'; exit 1; fi" ':'; }
m40() { mut $VR $'if [[ $perfil == hml ]]; then case ",$slots," in *,WEB_DIGEST,*) erro \'o perfil hml nunca verifica o slot WEB_DIGEST\'; exit 2 ;; esac; fi' ':' && mut $VR $'[[ $slots == "$esperados" || $slots == "${esperados#*,},${esperados%,*}" ]] ||' '[[ true ]] ||'; }
m41() { mut $VR '[[ ${DIG[$slot]} != "$r" ]] ||' '[[ ${DIG[$slot]} != "$r" || 1 ]] ||'; }
m42() { mut $V "  if grep -q \$'\\r' \"\$f\"; then erro 'digests com CR'; return 1; fi" '  :' && mut $V '[[ $primeiro != efbbbf ]] || { erro '"'digests com BOM'"'; return 1; }' ':'; }
m43() { mut $V '[[ $tag =~ $VERIFY_TAG_RE ]] || { erro' '[[ ${tag%%$'"'\\n'"'*} =~ $VERIFY_TAG_RE ]] || { erro'; }
m44() { mut $I '(( ${#rotulos[@]} >= 2 ))' '(( ${#rotulos[@]} >= 1 ))' && mut $I '[[ $tld =~ ^[a-z]{2,}$ ]]' '[[ $tld =~ ^[a-z0-9]+$ ]]' && mut $I 'TLDS_RESERVADOS=(localhost local internal lan invalid)' 'TLDS_RESERVADOS=(nenhum)'; }
m45() { mut $I 'TLDS_RESERVADOS=(localhost local internal lan invalid)' 'TLDS_RESERVADOS=(localhost local internal lan)'; }
m46() { mut tlds-reservados.txt $'local\ninternal' $'internal\nlocal'; }
m47() { mut $I '[[ $c =~ ^/[A-Za-z0-9._/-]+$ ]]' '[[ $c =~ ^/.+$ ]]' && mut $I '  [[ $c != *..* ]] || { input_recusa "${2:-CAMINHO}"; return 1; }' ':'; }
m48() { mut $I 'input_hub_host "${HUB_HOST:-}" || return 1' '[[ -n ${HUB_HOST:-} ]] || input_hub_host "${HUB_HOST:-}" || return 1'; }
m49() { mut $I '{0,61}' '{0,}'; }
m50() { printf '%s\n' '-----BEGIN PUBLIC KEY-----' 'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE7ZhoWYqV2Se3TxzTrblfPTli+kge' 'lJPKNmd5Xb4Yt9zF2I+MInkWGrosDaceD62SqjsVU3yzVBkahRHN56su9g==' '-----END PUBLIC KEY-----' >"$CP/trust/cosign.pub"; }
m51() { printf '%s\n' 'ciocircle-release namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExINZp2XmiQq8yD5L0DoAQm50Tpbws9EljolKaqu/Ra' >"$CP/trust/allowed_signers"; [[ $(sha256sum "$CP/trust/allowed_signers" | cut -d' ' -f1) == "$ALLOWED_SIGNERS_REVOGADO_SHA256" ]] || { falha "m51: a reconstrucao da revogada nao bate o sha"; return 1; }; }
m52() { printf '\n' >>"$CP/trust/allowed_signers"; }
m53() { mut lib/common.sh "erro() { printf 'erro: %s\\n' \"\$*\" >&2; }" "erro() { printf 'erro: %s %s\\n' \"\$*\" \"\$SENTINELA_SEGREDO\" >&2; }"; }
m54() { mut $VR 'set -euo pipefail' 'set -euxo pipefail'; }
m55() { mut $V '  mv -T -- "$tmp" "$dir/verificado.env" || { rm -f -- "$tmp"; return 1; }' '  cp "$tmp" "$dir/verificado.env"; rm -f -- "$tmp"' && mut $V '-e $dir/verificado.env || -L $dir/verificado.env ]]' '-e $dir/nao-existe ]]'; }
m56() { mut $V '( set -C; umask 077; : >"$tmp" )' '( set -C; : >"$tmp" )' && mut $V '  chmod 600 "$tmp"
  for par' '  for par' && mut $VR 'umask 077' ':'; }
m57() { mut $V '( set -C; umask 077; : >"$tmp" )' '( umask 077; : >"$tmp" )' && mut $V '[[ -e $tmp || -L $tmp || -e $dir/verificado.env' '[[ -e $dir/verificado.env'; }
m58() { mut $V "  [[ \${#nomes[@]} -eq 1 && \${nomes[0]} == \"\$tag\" ]] || { erro 'cabecalho tag difere da tag pedida'; return 1; }" ':'; }
m59() { mut $V '&& verify_git_tag "$repo" "$cand" "$tmp/sigs" 2>/dev/null && [[ $VERIFY_FP == "$fp" ]]; then' '; then'; }
m60() { mut $VR 'verify_tag_regex "$tag" || rc=$?' ':'; }
m61() { mut $VR 'for slot in ${slots//,/ }; do' 'verificado_gravar "$saida" "TAG=$tag" "API_SHA=${DIG[API_SHA]}" "API_DIGEST=${DIG[API_DIGEST]}" "WEB_SHA=${DIG[WEB_SHA]}" "WEB_HML_DIGEST=${DIG[WEB_HML_DIGEST]}"
for slot in ${slots//,/ }; do'; }
m62() { mut $V '[[ $digitado == "$2" ]] ||' '[[ $2 == *"$digitado"* ]] ||'; }
m63() { mut $V '  input_sha40 "$sha" SHA || return 1' ':'; }

m64() { mut $V 'if ! saida="$(revogados_ler "$tmpr")"; then rm -f -- "$tmpr"; erro "revogados.txt da tag ${2-} com linha invalida"; return 1; fi' 'saida="$(revogados_ler "$tmpr")" || true'; }
m65() { mut $V '2>/dev/null && printf x)"' '2>/dev/null; printf x)"'; }
# --- ETAPA 3'; }
m67() { mut $V '[[ ${INSTALADOR_TESTE-} == 1 && -n ${TRUST_ENTRADA-} ]]' '[[ -n ${TRUST_ENTRADA-} ]]' && mut $VR '[[ ${INSTALADOR_TESTE-} == 1 ]] || unset TRUST_ENTRADA' ':'; }
m68() { mut $V '-e $dir/verificado.env || -L $dir/verificado.env ]]' '-e $dir/nao-existe ]]'; }
m69() { mut $V "|| { erro 'falha ao listar as tags'; return 1; }" '|| true'; }
m70() { mut $V '--security-opt no-new-privileges ' ''; }
m71() { mut $V '--pids-limit 64 ' ''; }
m72() { mut $V '[[ -e $tmp || -L $tmp || -e $dir/verificado.env' '[[ -e $dir/verificado.env' && mut $V '( set -C; umask 077; : >"$tmp" )' '( umask 077; printf "" >"$tmp" )'; }

m73() { mut $V 'if [[ -z $VERIFY_PRINCIPAL || $VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" ]]; then' 'if false; then'; }
m74() { mut $V '$VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" ]]; then' '$VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO"* ]]; then'; }
m75() { mut $V '([A-Za-z0-9._-]+)\ with' '([A-Za-z0-9._-]*)\ with' && mut $V 'if [[ -z $VERIFY_PRINCIPAL || $VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" ]]; then' 'if [[ $VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" && -n $VERIFY_PRINCIPAL ]]; then'; }
m76() { mut $V '|| { erro '"'saida do verify-tag sem fingerprint'"'; return 1; }' '|| true' && mut $V 'VERIFY_FP=${BASH_REMATCH[2]}' 'VERIFY_FP=$saida' && mut $V 'if [[ -z $VERIFY_PRINCIPAL || $VERIFY_PRINCIPAL != "$PRINCIPAL_ESPERADO" ]]; then' 'if false; then'; }
m77() { mut $V '[[ $nome == DOCKER_* ]] || continue' '[[ $nome == DOCKER_HOST || $nome == DOCKER_CONTEXT ]] || continue'; }
m78() { mut $V 'DOCKER_LIMPAR+=(-u "$nome")' ':'; }
m79() { mut $V 'docker --context default run' 'docker run'; }
m80() { mut $V '[[ $nome =~ ^DOCKER_[A-Z0-9_]+$ ]] ||' '[[ true ]] ||'; }
m81() { mut $V '[[ $nome == DOCKER_* ]] || continue' '[[ $nome == DOCKER_* && $nome != DOCKER_CONFIG ]] || continue'; }
m82() { mut $V 'if [[ $cand =~ $VERIFY_TAG_RE ]]; then aviso "TAG-IGNORADA $cand"; fi' 'aviso "TAG-IGNORADA $cand"'; }
m83() { mut $IN 'verify_tag_regex "$nome" 2>/dev/null || continue' ':'; }
m84() { mut $IN 'trap finalizar EXIT' ':' && mut $IN 'exit "$rc"' 'if (( rc == 0 )); then finalizar; fi; exit "$rc"'; }
m85() { mut $IN '[[ -z ${VISTAS[$nome]+x} ]] || continue' ':'; }
m86() { mut $IN 'env -u INSTALADOR_TESTE -u TRUST_ENTRADA' 'env -u TRUST_ENTRADA'; }
m87() { mut $IN 'env -u INSTALADOR_TESTE -u TRUST_ENTRADA' 'env -u INSTALADOR_TESTE'; }
m88() { mut $IN 'if [[ -n ${INSTALADOR_TESTE+x} ]]; then' 'if false; then'; }
m89() { mut $IN 'if [[ -n ${INSTALADOR_TESTE+x} ]]; then' 'if [[ -n ${INSTALADOR_TESTE-} ]]; then'; }
m90() { printf '\nUse TRUST_ENTRADA para testes.\n' >>"$CP/README.md"; }
m91() { mut $IN 'if [ -z "${BASH_VERSION:-}" ]; then' 'if false; then'; }
m92() { mut $IN '"$AQUI/bin/verificar-release" "${args[@]}"' 'verificar-release "${args[@]}"'; }
m93() { mut $VR 'if [[ -e $saida/verificado.env || -L $saida/verificado.env || -e $saida/.verificado.tmp || -L $saida/.verificado.tmp ]]; then' 'if false; then'; }
m94() { mut $VR $'prod) esperados=\'API_DIGEST,WEB_DIGEST\' ;;' $'prod) esperados=\'API_DIGEST,WEB_HML_DIGEST\' ;;' && mut $VR $'if [[ $perfil == prod ]]; then case ",$slots," in *,WEB_HML_DIGEST,*) erro \'o perfil prod nunca verifica o slot WEB_HML_DIGEST\'; exit 2 ;; esac; fi' ':'; }
m95() { mut $VR $'if [[ $perfil == prod ]]; then case ",$slots," in *,WEB_HML_DIGEST,*) erro \'o perfil prod nunca verifica o slot WEB_HML_DIGEST\'; exit 2 ;; esac; fi' ':' && mut $VR $'[[ $slots == "$esperados" || $slots == "${esperados#*,},${esperados%,*}" ]] ||' '[[ true ]] ||'; }
m96() { mut $VR $'[[ $(stat -c \'%a %u\' "$cfg") == "700 $(id -u)" ]] ||' '[[ true ]] ||'; }
m97() { mut $IN $'case $perfil in hml|prod) ;; *) erro \'perfil invalido (use hml ou prod)\'; exit 2 ;; esac' 'case $perfil in *) ;; esac'; }
m98() { mut $VR "  *) erro 'perfil invalido (use hml ou prod)'; exit 2 ;;" "  *) esperados='API_DIGEST,WEB_HML_DIGEST' ;;"; }
m99() { mut $IN 'verify_tag_regex "$tag" || rc=$?' ':'; }

m100() { mut $V $'  printf \'Digite o valor COMPLETO de %s (vindo do canal do PO): \' "$1" >&8' $'  printf \'Digite o valor COMPLETO de %s (vindo do canal do PO): \' "$1" >&2'; }
m101() { mut $V $'(vindo do canal do PO): \' "$1" >&8' $'(vindo do canal do PO, esperado %s): \' "$1" "$2" >&8'; }
m102() { mut $V '  trust_dizer "ATENCAO: $motivo"' '  aviso "ATENCAO: $motivo"'; }
m103() { mut $V '[[ ${INSTALADOR_TESTE-} == 1 && -n ${TRUST_ENTRADA-} ]]; then fonte=$TRUST_ENTRADA; saida=${TRUST_SAIDA:-/dev/null}' '[[ -n ${TRUST_ENTRADA-} ]]; then fonte=$TRUST_ENTRADA; saida=${TRUST_SAIDA:-/dev/null}'; }
m104() { mut $IN 'trap finalizar EXIT
aviso_teste' ':'  && mut $IN '# aviso do arquivo de confianca (so diferente do padrao), ANTES das validacoes e de novo no fim
aviso_trust' 'aviso_trust' && mut $IN 'case $perfil in hml|prod) ;; *) erro '"'"'perfil invalido (use hml ou prod)'"'"'; exit 2 ;; esac' 'case $perfil in hml|prod) ;; *) erro '"'"'perfil invalido (use hml ou prod)'"'"'; exit 2 ;; esac
trap finalizar EXIT; aviso_teste'; }
m106() { mut $IN '  if [[ ${trustenv-} != "$TRUST_PADRAO" ]]; then' '  if false; then'; }
m107() { mut $IN '  aviso_trust
  rm -f -- "$ERRF"' '  rm -f -- "$ERRF"'; }
m108() { mut $IN 'if [[ $1 == --* && $1 != --gravar-trust ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi' ':'; }
m109() { mut $VR 'if [[ $1 == --* && $1 != --gravar-trust ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi' ':'; }
m110() { mut $UV 'if [[ $1 == --* && $1 != --verificar ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; exit 2; }; fi' ':'; }
m111() { mut $V $'erro "variavel DOCKER_* com nome invalido: $(printf \'%q\' "$nome") (so o nome e citado)"' $'erro "variavel DOCKER_* com nome invalido: $kv"'; }
m112() { printf "\n  imagem-cosign: use --imagem-cosign x\n" >>"$CP/install.sh"; }
m113() { mut $IN 'args=(--repo "$repo" --tag "$tag" --perfil "$perfil" --namespace "$ns" --docker-config "$cfg" --saida "$saida" --trust-env "$trustenv")' 'args=(--repo "$repo" --tag "$tag" --perfil "$perfil" --namespace "$ns" --docker-config "$cfg" --saida "$saida" --trust-env "$trustenv" --imagem-cosign "${IMAGEM_COSIGN:-$COSIGN_IMAGEM_PADRAO}")'; }

roda M01 $TV m01; roda M02 $TV m02; roda M03 $TI m03; roda M04 $TI m04; roda M05 $TI m05; roda M06 $TI m06; roda M07 $TI m07
roda M08 $TU m08; roda M09 $TU m09; roda M10 $TU m10; roda M11 $TT m11; roda M12 $TT m12; roda M13 $TT m13; roda M14 $TV m14
roda M15 $TV m15; roda M16 $TS m16; roda M17 $TS m17; roda M18 $TS m18; roda M19 $TS m19; roda M20 $TS m20; roda M21 $TS m21
roda M22 $TS m22; roda M23 $TS m23; roda M24 $TS m24; roda M25 $TS m25; roda M26 $TS m26; roda M27 $TS m27; roda M28 $TS m28
roda M29 $TD m29; roda M30 $TD m30; roda M31 $TS m31; roda M32 $TS m32; roda M33 $TS m33; roda M34 $TD m34; roda M35 $TD m35
roda M36 $TD m36; roda M37 $TS m37; roda M38 $TS m38; roda M39 $TS m39; roda M40 $TS m40; roda M41 $TS m41; roda M42 $TD m42
roda M43 $TI m43; roda M44 $TI m44; roda M45 $TI m45; roda M46 $TI m46; roda M47 $TI m47; roda M48 $TI m48; roda M49 $TP m49
roda M50 $TT m50; roda M51 $TT m51; roda M52 $TT m52; roda M53 $TH m53; roda M54 $TH m54; roda M55 $TS m55; roda M56 $TS m56
roda M57 $TS m57; roda M58 $TV m58; roda M59 $TS m59; roda M60 $TS m60; roda M61 $TS m61; roda M62 $TV m62; roda M63 $TD m63

roda M64 $TS m64; roda M65 $TS m65; roda M67 $TS m67; roda M68 $TS m68; roda M69 $TU m69; roda M70 $TS m70; roda M71 $TS m71; roda M72 $TS m72
roda M73 $TV m73; roda M74 $TV m74; roda M75 $TV m75; roda M76 $TV m76; roda M77 $TS m77; roda M78 $TS m78; roda M79 $TS m79; roda M80 $TS m80; roda M81 $TS m81; roda M82 $TS m82; roda M83 $TN m83; roda M84 $TN m84; roda M85 $TN m85; roda M86 $TN m86; roda M87 $TN m87; roda M88 $TN m88; roda M89 $TN m89; roda M90 $TH m90; roda M91 $TN m91; roda M92 $TN m92; roda M93 $TS m93; roda M94 $TS m94; roda M95 $TS m95; roda M96 $TS m96; roda M97 $TN m97; roda M98 $TS m98; roda M99 $TN m99

roda M100 $TV m100; roda M101 $TV m101; roda M102 $TV m102; roda M103 $TV m103; roda M104 $TN m104; roda M106 $TN m106; roda M107 $TN m107; roda M108 $TN m108; roda M109 $TN m109; roda M110 $TN m110; roda M111 $TS m111; roda M112 $TN m112; roda M113 $TN m113

assert_eq 111 "$N" "111 mutantes executados (112 menos o m66: o verificar nao grava mais a ancora; os mutantes do erro orientador estao em mutantes_e_test.sh)"
assert_eq 111 "$MORTOS" "111 mortos"
assert_eq 0 "$VIVOS" "0 sobreviventes"
assert_eq 0 "$SEM_ALVO" "0 mutantes sem alvo"
assert_eq "$ANTES" "$(hash_arvore)" "a arvore real ficou intacta (hash antes = depois)"
printf 'MUTANTES: %d executados, %d mortos, %d sobreviveram, %d sem alvo\n' "$N" "$MORTOS" "$VIVOS" "$SEM_ALVO"
resumo
