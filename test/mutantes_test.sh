#!/usr/bin/env bash
# 72 mutantes: cada um e uma copia TEMPORARIA do repositorio com UMA falha plantada; o teste que protege tem de REPROVAR.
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
V=lib/verify.sh; I=lib/input.sh; VR=bin/verificar-release; UV=bin/ultima-versao
TV=verify_tag_real_test.sh; TS=verify_slots_test.sh; TI=input_test.sh; TU=ultima_versao_test.sh; TT=trust_guardado_test.sh; TD=digests_parser_test.sh; TH=higiene_test.sh; TP=hosts_paridade_test.sh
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
m12() { mut $V '[[ $fp == "$TRUST_FP" && $pubsha == "$TRUST_PUB_SHA" ]] && return 0' '[[ $pubsha == "$TRUST_PUB_SHA" ]] && return 0'; }
m13() { mut $V '[[ $fp == "$TRUST_FP" && $pubsha == "$TRUST_PUB_SHA" ]] && return 0' '[[ $fp == "$TRUST_FP" ]] && return 0'; }
m14() { mut $V 'trust_abrir_entrada || return 1' 'trust_abrir_entrada || return 0'; }
m15() { mut $V '[[ $fp == "$TRUST_FP" && $pubsha' '[[ ${fp:0:7} == "${TRUST_FP:0:7}" && $pubsha'; }
m16() { mut $V 'VERIFY_FP=${BASH_REMATCH[2]}' 'VERIFY_FP=${BASH_REMATCH[1]}'; }
m17() { mut $VR 'objeto_da_tag "$repo" "$tag" "releases/$tag.digests" >"$TMP/digests"' 'cat "$repo/releases/$tag.digests" >"$TMP/digests"'; }
m18() { mut $V 'conteudo="$(objeto_da_tag "${1-}" "${2-}" releases/revogados.txt 2>/dev/null &&' 'conteudo="$(cat "${1-}/releases/revogados.txt" 2>/dev/null &&'; }
m19() { mut $V 'done <<<"$tags"' 'done <<<""'; }
m20() { mut $V '  docker run --rm --read-only' '  true --rm --read-only'; }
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
m37() { mut $VR "slots='API_DIGEST,WEB_HML_DIGEST'" "slots='API_DIGEST,WEB_DIGEST'" && mut $VR "*,WEB_DIGEST,*) erro 'o perfil hml nunca verifica o slot WEB_DIGEST'; exit 2 ;; esac" '*) : ;; esac' && mut $VR "[[ \$slots == API_DIGEST,WEB_HML_DIGEST || \$slots == WEB_HML_DIGEST,API_DIGEST ]] || { erro 'o perfil hml exige exatamente os slots API_DIGEST e WEB_HML_DIGEST'; exit 2; }" ':'; }
m38() { mut $VR "[[ -n \${DIG[WEB_HML_DIGEST]+x} && -n \${DIG[WEB_SHA]+x} ]] || { erro 'WEB_HML_DIGEST e WEB_SHA sao obrigatorios no perfil hml'; exit 1; }" 'if [[ -z ${DIG[WEB_HML_DIGEST]+x} ]]; then slots=API_DIGEST; fi' && mut $VR 'for slot in API_DIGEST WEB_HML_DIGEST; do' 'for slot in API_DIGEST; do' && mut $VR '"WEB_HML_DIGEST=${DIG[WEB_HML_DIGEST]}"' '"WEB_HML_DIGEST=${DIG[WEB_HML_DIGEST]:-}"' && mut $VR '== "${DIG[WEB_HML_DIGEST]}" ]]; then' '== "${DIG[WEB_HML_DIGEST]:-}" ]]; then'; }
m39() { mut $VR "if [[ -n \${DIG[WEB_DIGEST]+x} && \${DIG[WEB_DIGEST]} == \"\${DIG[WEB_HML_DIGEST]}\" ]]; then erro 'WEB_HML_DIGEST igual a WEB_DIGEST'; exit 1; fi" ':'; }
m40() { mut $VR "*,WEB_DIGEST,*) erro 'o perfil hml nunca verifica o slot WEB_DIGEST'; exit 2 ;; esac" '*) : ;; esac' && mut $VR "[[ \$slots == API_DIGEST,WEB_HML_DIGEST || \$slots == WEB_HML_DIGEST,API_DIGEST ]] || { erro 'o perfil hml exige exatamente os slots API_DIGEST e WEB_HML_DIGEST'; exit 2; }" ':'; }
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
m66() { mut $VR '# --- ETAPA 3' 'if (( gravar == 1 )); then trust_gravar "$trustenv" "$VERIFY_FP" "$pubsha"; fi
# --- ETAPA 3'; }
m67() { mut $V '[[ ${INSTALADOR_TESTE-} == 1 && -n ${TRUST_ENTRADA-} ]]' '[[ -n ${TRUST_ENTRADA-} ]]' && mut $VR '[[ ${INSTALADOR_TESTE-} == 1 ]] || unset TRUST_ENTRADA' ':'; }
m68() { mut $V '-e $dir/verificado.env || -L $dir/verificado.env ]]' '-e $dir/nao-existe ]]'; }
m69() { mut $V "|| { erro 'falha ao listar as tags'; return 1; }" '|| true'; }
m70() { mut $V '--security-opt no-new-privileges ' ''; }
m71() { mut $V '--pids-limit 64 ' ''; }
m72() { mut $V '[[ -e $tmp || -L $tmp || -e $dir/verificado.env' '[[ -e $dir/verificado.env' && mut $V '( set -C; umask 077; : >"$tmp" )' '( umask 077; printf "" >"$tmp" )'; }

roda M01 $TV m01; roda M02 $TV m02; roda M03 $TI m03; roda M04 $TI m04; roda M05 $TI m05; roda M06 $TI m06; roda M07 $TI m07
roda M08 $TU m08; roda M09 $TU m09; roda M10 $TU m10; roda M11 $TT m11; roda M12 $TT m12; roda M13 $TT m13; roda M14 $TV m14
roda M15 $TV m15; roda M16 $TS m16; roda M17 $TS m17; roda M18 $TS m18; roda M19 $TS m19; roda M20 $TS m20; roda M21 $TS m21
roda M22 $TS m22; roda M23 $TS m23; roda M24 $TS m24; roda M25 $TS m25; roda M26 $TS m26; roda M27 $TS m27; roda M28 $TS m28
roda M29 $TD m29; roda M30 $TD m30; roda M31 $TS m31; roda M32 $TS m32; roda M33 $TS m33; roda M34 $TD m34; roda M35 $TD m35
roda M36 $TD m36; roda M37 $TS m37; roda M38 $TS m38; roda M39 $TS m39; roda M40 $TS m40; roda M41 $TS m41; roda M42 $TD m42
roda M43 $TI m43; roda M44 $TI m44; roda M45 $TI m45; roda M46 $TI m46; roda M47 $TI m47; roda M48 $TI m48; roda M49 $TP m49
roda M50 $TT m50; roda M51 $TT m51; roda M52 $TT m52; roda M53 $TH m53; roda M54 $TH m54; roda M55 $TS m55; roda M56 $TS m56
roda M57 $TS m57; roda M58 $TV m58; roda M59 $TS m59; roda M60 $TS m60; roda M61 $TS m61; roda M62 $TV m62; roda M63 $TD m63

roda M64 $TS m64; roda M65 $TS m65; roda M66 $TS m66; roda M67 $TS m67; roda M68 $TS m68; roda M69 $TU m69; roda M70 $TS m70; roda M71 $TS m71; roda M72 $TS m72

assert_eq 72 "$N" "72 mutantes executados"
assert_eq 72 "$MORTOS" "72 mortos"
assert_eq 0 "$VIVOS" "0 sobreviventes"
assert_eq 0 "$SEM_ALVO" "0 mutantes sem alvo"
assert_eq "$ANTES" "$(hash_arvore)" "a arvore real ficou intacta (hash antes = depois)"
printf 'MUTANTES: %d executados, %d mortos, %d sobreviveram, %d sem alvo\n' "$N" "$MORTOS" "$VIVOS" "$SEM_ALVO"
resumo
