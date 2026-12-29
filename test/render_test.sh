#!/usr/bin/env bash
# fatia A2 (D188 §4.8): render do nginx por perfil. hml: X-Robots-Tag "noindex, nofollow" com `always` nos DOIS server (80 e 443) + /robots.txt com Disallow: /;
# prod: NENHUMA dessas linhas. Os dois lados sao testados; nenhum location define add_header proprio (perderia o cabecalho e o HSTS).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
T="$RAIZ/templates/nginx/hub.conf.template"
rend() { /bin/bash -c 'source "$1/lib/render.sh"; render_perfil "$2" "$3"' _ "$RAIZ" "$1" "$2"; }
assert_eq 1 "$([[ -f $T ]] && echo 1 || echo 0)" "template existe"
H="$(rend hml "$T")"; P="$(rend prod "$T")"
nh() { grep -c -F -- "$2" <<<"$1"; }
assert_eq 2 "$(nh "$H" 'add_header X-Robots-Tag "noindex, nofollow" always;')" "hml: cabecalho nos 2 server (80 e 443), com always"
assert_eq 1 "$(nh "$H" 'location = /robots.txt')" "hml: /robots.txt"
assert_eq 1 "$(nh "$H" 'Disallow: /')" "hml: Disallow: /"
assert_eq 0 "$(grep -c -E '^[[:space:]]*#HML ' <<<"$H")" "hml: nenhum prefixo #HML sobra nas linhas"
assert_eq 0 "$(nh "$P" 'X-Robots-Tag')" "prod: sem X-Robots-Tag"
assert_eq 0 "$(nh "$P" 'robots.txt')" "prod: sem /robots.txt"
assert_eq 0 "$(grep -c -E '^[[:space:]]*#HML ' <<<"$P")" "prod: nenhuma linha #HML"
# o resto do arquivo e IDENTICO nos dois perfis (so as linhas #HML diferem): contagem de linhas = base + 3 (hml) e base (prod)
BASE=$(grep -c -v -E '^[[:space:]]*#HML ' "$T")
assert_eq "$BASE" "$(wc -l <<<"$P" | tr -d ' ')" "prod: so as linhas #HML saem"
assert_eq "$((BASE + 3))" "$(wc -l <<<"$H" | tr -d ' ')" "hml: so as 3 linhas #HML entram"
# o cabecalho esta no nivel do server, nunca dentro de location (um add_header proprio de location apagaria o HSTS e este): nenhum location define add_header
assert_eq 0 "$(awk '/^[[:space:]]*#/{next} /^[[:space:]]*location /{l=1} l && /add_header/{n++} /^[[:space:]]*}[[:space:]]*$/{l=0} END{print n+0}' "$T")" "nenhum location define add_header"
assert_eq 1 "$(nh "$H" 'add_header Strict-Transport-Security')" "HSTS continua unico no server"
# perfil desconhecido e arquivo link/ausente: recusa
run /bin/bash -c 'source "$1/lib/render.sh"; render_perfil outro "$2"' _ "$RAIZ" "$T"; assert_rc_diferente_de_zero "perfil desconhecido recusado"
run /bin/bash -c 'source "$1/lib/render.sh"; render_perfil hml /nao/existe' _ "$RAIZ"; assert_rc_diferente_de_zero "template ausente recusado"
ln -s "$T" "$TMPT/lnk"; run /bin/bash -c 'source "$1/lib/render.sh"; render_perfil hml "$2"' _ "$RAIZ" "$TMPT/lnk"; assert_rc_diferente_de_zero "template link recusado"
# render_gravar: atomico, 0644, sem sobrescrever link
mkdir -p "$TMPT/o"; /bin/bash -c 'source "$1/lib/render.sh"; render_gravar hml "$2" "$3"' _ "$RAIZ" "$T" "$TMPT/o/hub.conf"; assert_eq 0 $? "render_gravar ok"
assert_eq 644 "$(stat -c %a "$TMPT/o/hub.conf")" "destino 0644"
assert_eq "$(sha256sum <<<"$H" | cut -c1-64)" "$(sha256sum <"$TMPT/o/hub.conf" | cut -c1-64)" "gravado = renderizado"
assert_eq 0 "$(find "$TMPT/o" -name '.render.*' | wc -l | tr -d ' ')" "nenhum temporario sobra"
ln -s /tmp/alvo-x "$TMPT/o/lnk.conf"; run /bin/bash -c 'source "$1/lib/render.sh"; render_gravar hml "$2" "$3"' _ "$RAIZ" "$T" "$TMPT/o/lnk.conf"; assert_rc_diferente_de_zero "destino link recusado"
assert_eq 0 "$([[ -e /tmp/alvo-x ]] && echo 1 || echo 0)" "nada foi escrito pelo link"
# ---- higiene do hex longo (L-12 #7; Vigia M7-5..7): so os 3 digests de imagem, por IGUALDADE do hex inteiro (a regra e a linha HEX= do proprio higiene_test.sh) ----
assert_ne() { assert_eq 1 "$([[ $1 != "$2" ]] && echo 1 || echo 0)" "$3"; }
HL="$(grep -m1 '^HEX=' "$RAIZ/test/higiene_test.sh")"
hexcheck() { local d; d="$(mktemp -d "$TMPT/hx.XXXXXX")"; mkdir -p "$d/lib" "$d/bin" "$d/releases"; : >"$d/README.md"; : >"$d/tlds-reservados.txt"; printf '%s\n' "$1" >"$d/lib/x.sh"; (cd "$d" && /bin/bash -c "$HL; printf '%s' \"\$HEX\""); }
DG=(b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31 c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d 0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef)
for d in "${DG[@]}"; do
  assert_eq "" "$(hexcheck "IMG=x@sha256:$d")" "digest permitido ${d:0:8}: passa"
  assert_ne "" "$(hexcheck "IMG=x@sha256:${d:0:63}$([[ ${d: -1} == 0 ]] && echo 1 || echo 0)")" "digest ${d:0:8} com o ultimo caractere trocado: reprova"
  assert_ne "" "$(hexcheck "IMG=x@sha256:${d}a")" "digest ${d:0:8} + 1 caractere (contido num hex maior): reprova"
  assert_ne "" "$(hexcheck "IMG=x@sha256:a${d}")" "1 caractere + digest ${d:0:8}: reprova"
  assert_ne "" "$(hexcheck "IMG=x@sha256:${d:0:32}")" "so o prefixo de 32 hex de ${d:0:8}: reprova"
done
assert_ne "" "$(hexcheck "IMG=x@sha256:$(printf 'd%.0s' $(seq 1 64))")" "um 3o hex de 64 caracteres qualquer: reprova"
assert_eq 1 "$(grep -c -F "@sha256:${DG[1]}" "$RAIZ/lib/certificado.sh")" "certbot: o digest da excecao e o de lib/certificado.sh"
assert_eq 1 "$(grep -c -F "@sha256:${DG[2]}" "$RAIZ/lib/certificado.sh")" "pebble: o digest da excecao e o de lib/certificado.sh"
# A2 v1.1 (Ancora, L-12 #9 + X01-X03): TODO gancho ${INSTALADOR_*-} em lib/ e install.sh (excecoes NOMINAIS ja da main: REEXEC = marcador do proprio instalador; UID_ANCORA, TOKEN_ARQ, EUID_TESTE = contexto root, guarda em outra linha) tem INSTALADOR_TESTE=1 E $UID != 0 NA MESMA linha (comentario ignorado)
semguarda() { awk '{t=$0; gsub(/INSTALADOR_(TESTE|REEXEC|UID_ANCORA|TOKEN_ARQ|EUID_TESTE)/,"",t)} !/^[[:space:]]*#/ && t ~ /\$\{?INSTALADOR_[A-Z_]+/ && !(/UID != 0/ && /INSTALADOR_TESTE-\} == 1/)' "$@" | wc -l | tr -d ' '; }
assert_eq 0 "$(semguarda "$RAIZ"/lib/*.sh "$RAIZ/install.sh")" "ganchos de ferramentas: todos com a guarda de uid na mesma linha"
assert_eq 1 "$(grep -c 'INSTALADOR_FERRAMENTAS' "$RAIZ/lib/segleitura.sh" | head -1 | awk '{print ($1>=1)}')" "o gancho de segleitura.sh existe (varredura nao vazia)"
# shellcheck disable=SC2016
printf '%s\n' 'if [[ ${INSTALADOR_TESTE-} == 1 && -n ${INSTALADOR_FERRAMENTAS-} ]]; then PATH=x; fi' >"$TMPT/g1.sh"
# shellcheck disable=SC2016
printf '%s\n' 'if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-} ]]; then PATH=x; fi' >"$TMPT/g2.sh"
printf '%s\n' '# gancho INSTALADOR_FERRAMENTAS (comentario, ignorado)' >"$TMPT/g3.sh"
# shellcheck disable=SC2016
printf '%s\n' 'if [[ $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-} ]]; then PATH=x; fi' >"$TMPT/g4.sh"
# shellcheck disable=SC2016
printf '%s\n' 'if [[ ${INSTALADOR_TESTE-} == 1 && -n ${INSTALADOR_EMAIL_ENTRADA-} ]]; then c=1; fi' >"$TMPT/g5.sh"
# shellcheck disable=SC2016
printf '%s\n' '[[ ${INSTALADOR_REEXEC-} != 1 ]] && echo reexec' >"$TMPT/g6.sh"
assert_eq 1 "$(semguarda "$TMPT/g1.sh")" "controle: gancho novo SEM a guarda de uid e pego"
assert_eq 0 "$(semguarda "$TMPT/g2.sh")" "controle: gancho com as duas guardas passa"
assert_eq 0 "$(semguarda "$TMPT/g3.sh")" "controle: linha de comentario nao conta"
assert_eq 1 "$(semguarda "$TMPT/g4.sh")" "controle: gancho sem INSTALADOR_TESTE=1 e pego"
assert_eq 1 "$(semguarda "$TMPT/g5.sh")" "controle: gancho de OUTRO nome (EMAIL_ENTRADA) sem a guarda de uid e pego"
assert_eq 0 "$(semguarda "$TMPT/g6.sh")" "controle: o marcador INSTALADOR_REEXEC (nao e gancho de teste) nao conta"
resumo
