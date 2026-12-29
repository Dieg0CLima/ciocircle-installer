#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2015,SC1003
# fatia A2, mutantes de SUPER_ADMIN_EMAILS (lib/segvalores.sh), das 2 linhas do Mailpit (lib/segredos.sh), da tabela (lib/segleitura.sh) e do render nginx
# (lib/render.sh + templates/nginx/hub.conf.template). Cada mutante altera UM arquivo, roda segredos_superadmin_test.sh + render_test.sh e tem de FALHAR; controle antes/depois
# verde e sha256 dos alvos conferido no fim. NUNCA interromper com a arvore mutada (copias limpas em $BAK).
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -A BAK=()
ALVOS=(lib/segvalores.sh lib/segredos.sh lib/segleitura.sh lib/render.sh templates/nginx/hub.conf.template lib/preflight.sh test/higiene_test.sh)
SHA0="$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)"
for a in "${ALVOS[@]}"; do BAK[$a]="$(mktemp)"; cp -p "$RAIZ/$a" "${BAK[$a]}"; done
restaura() { local a; for a in "${ALVOS[@]}"; do cp -p "${BAK[$a]}" "$RAIZ/$a"; done; }
trap restaura EXIT
roda() { timeout 280 bash "$RAIZ/test/segredos_superadmin_test.sh" >/dev/null 2>&1 && timeout 120 bash "$RAIZ/test/render_test.sh" >/dev/null 2>&1; }
falhas=0
roda || { echo "CONTROLE ANTES: FALHOU"; exit 1; }; echo "controle antes: verde"
mutante() { # NOME ARQUIVO ANTIGO NOVO [ANTIGO2 NOVO2] (as trocas valem JUNTAS)
  python3 - "$RAIZ/$2" "${@:3}" <<'PY' || { echo "$1: PADRAO NAO ENCONTRADO"; falhas=$((falhas + 1)); restaura; return; }
import sys
p=sys.argv[1]; pares=sys.argv[2:]; s=open(p).read()
for a,b in zip(pares[0::2],pares[1::2]):
    if s.count(a)!=1: sys.exit(1)
    s=s.replace(a,b,1)
open(p,'w').write(s)
PY
  if roda; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  restaura
}
V=lib/segvalores.sh; S=lib/segredos.sh; T=lib/segleitura.sh; R=lib/render.sh; N=templates/nginx/hub.conf.template
# A03/A08/A09/A12 (guardas antecipadas de +tag, elemento vazio, nao-ASCII e so-virgulas) foram RETIRADAS: sao mutantes EQUIVALENTES. O formato estrito
# ^[a-z0-9._%-]+ARROBA[a-z0-9-]+(\.[a-z0-9-]+)*$ ja recusa +, elemento vazio e qualquer byte nao-ASCII (LC_ALL=C), e a contagem minima recusa a lista so de
# virgulas: o resultado (rc) e identico com ou sem a guarda; so muda o ponto de saida. Os vetores .tsv continuam provando as 4 regras; o mutante abaixo ataca o formato.
mutante A03r-aceita-mais-tag-guarda-e-formato $V '[[ $p != *+* ]] || return 1' 'true' '[a-z0-9._%-]+${at}[a-z0-9-]+' '[a-z0-9._%+-]+${at}[a-z0-9-]+'
mutante A01-aceita-1-email $V '(( n >= SEG_SA_MIN )) || return 1' 'true'
mutante A02-aceita-4-ou-mais $V '(( n <= SEG_SA_MAX )) || return 1' 'true'
mutante A04-aceita-duplicado $V '[[ ${v[i]} != "${v[j]}" ]] || return 1' 'true'
mutante A05-sem-dominio-placeholder $V 'd=${e##*"$at"}; ! seg_sa_dominio_placeholder "$d" || return 1;' 'true;'
mutante A06-tld-local-fora $V 'SEG_SA_TLDS=(test example invalid localhost local)' 'SEG_SA_TLDS=(test example invalid localhost)'
mutante A07-dominio-por-sufixo-de-texto $V '$d == *".$p"' '$d == *"$p"'
mutante A10-sem-normalizar-caixa $V 'e=${p,,}' 'e=$p'
mutante A11-sem-formato-estrito $V '[[ $e =~ ^[a-z0-9._%-]+${at}[a-z0-9-]+(\.[a-z0-9-]+)*$ ]] || return 1' 'true'
mutante A13-dominio-example-org-fora $V 'SEG_SA_DOMINIOS=(example.com example.net example.org exemplo.com.br corp.dev)' 'SEG_SA_DOMINIOS=(example.com example.net exemplo.com.br corp.dev)'
mutante A14-tabela-volta-para-opemails $T "'api.env|SUPER_ADMIN_EMAILS|superadmin|0|" "'api.env|SUPER_ADMIN_EMAILS|opemails|0|"
mutante A15-mailpit-tambem-em-prod $S '$SEG_PERFIL == hml && ${SEG_EMAIL_MODO-} == mailpit ]]; then out+=' '${SEG_EMAIL_MODO-} != nunca ]]; then out+=' '  if [[ $SEG_PERFIL == prod ]]; then' '  if false; then'
mutante A16-mailpit-host-errado $S 'MAIL_SANDBOX_SMTP_HOST=mailpit' 'MAIL_SANDBOX_SMTP_HOST=localhost'
mutante A17-mailpit-porta-errada $S 'MAIL_SANDBOX_SMTP_PORT=1025' 'MAIL_SANDBOX_SMTP_PORT=25'
mutante A18-render-prod-mantem-linhas $R "prod) awk '/^[[:space:]]*#HML / { next } { print }'" "prod) awk '/^[[:space:]]*#HML / { sub(/#HML /, \"\"); print; next } { print }'"
mutante A19-render-hml-nao-tira-prefixo $R '{ sub(/#HML /, ""); print; next }' '{ print; next }'
mutante A20-render-perfil-desconhecido-vira-prod $R '    *) erro '"'"'render: perfil invalido (use hml ou prod)'"'"'; return 1 ;;' '    *) awk '"'"'/^[[:space:]]*#HML / { next } { print }'"'"' "$entrada" ;;'
mutante A21-render-grava-por-link $R "[[ ! -L \$dest ]] || { erro 'render: destino e link (recusado)'; return 1; }" ':'
mutante A22-template-sem-always-no-80 $N '  #HML add_header X-Robots-Tag "noindex, nofollow" always;
  location ^~ /.well-known/acme-challenge/' '  #HML add_header X-Robots-Tag "noindex, nofollow";
  location ^~ /.well-known/acme-challenge/'
mutante A23-template-sem-robots-txt $N '  #HML location = /robots.txt { default_type text/plain; return 200 "User-agent: *\nDisallow: /\n"; }
' ''
mutante A24-add_header-em-location $N 'location = /up { proxy_pass http://hub_api; }' 'location = /up { add_header X-Teste 1; proxy_pass http://hub_api; }'
mutante A25-robots-allow $N 'Disallow: /\n' 'Disallow:\n'
# ---- mutantes de MODO/CONTAGEM do test/patch_modos_test.sh (L-12 #6): cada um roda o teste numa COPIA da arvore; o teste TEM de falhar ----
modos_roda() { timeout 280 bash "$1/test/patch_modos_test.sh" >/dev/null 2>&1; }
modos_copia() { local d; d="$(mktemp -d)"; cp -a "$RAIZ/." "$d/"; rm -rf "$d/.git"; printf '%s' "$d"; }
# ---- MODO DE E-MAIL EXPLICITO (E-M9) e hex longo (M7-7): cada ramo tem o seu mutante ----
P=lib/preflight.sh; H=test/higiene_test.sh
mutante E01-modo-valido-aceita-qualquer $V 'seg_email_modo_valido() { [[ ${1-} == mailpit || ${1-} == real ]]; }' 'seg_email_modo_valido() { [[ -n ${1-} ]]; }'
mutante E02-estado-ilegivel-aceito $T 'if (( rc != 0 )) || [[ ${#E[@]} -ne 1 ]] || ! seg_email_modo_valido "${E[EMAIL_MODO]-}"; then' 'if false; then'
mutante E03-estado-ilegivel-vira-real $T $'    return 1\n  fi\n  # shellcheck disable=SC2034  # lida por lib/segredos.sh\n' $'    SEG_EMAIL_GRAVADO=real; return 0\n  fi\n  # shellcheck disable=SC2034  # lida por lib/segredos.sh\n'
mutante E04-checagem-do-par-fora-do-seg_operador $T '  seg_email_par A || rc=1' '  :'
mutante E05-real-escreve-mailpit $S '$SEG_PERFIL == hml && ${SEG_EMAIL_MODO-} == mailpit ]]' '$SEG_PERFIL == hml ]]'
mutante E06-mailpit-nunca-escreve $S '${SEG_EMAIL_MODO-} == mailpit ]]; then out+=' '${SEG_EMAIL_MODO-} == nunca ]]; then out+='
mutante E07-troca-sem-confirmacao $S 'seg_email_confirmar || return 1; fi' ':; fi'
mutante E08-confirmacao-aceita-qualquer $S "[[ \$c == 'EMAIL REAL' ]] ||" 'true ||'
mutante E09-confirmacao-so-na-troca-inexistente $S '[[ $SEG_EMAIL_FLAG == real && $base != real ]]' '[[ $SEG_EMAIL_FLAG == nunca ]]'
mutante E10-producao-aceita-flag $S "[[ -z \$SEG_EMAIL_FLAG ]] || { erro 'email: --email nao existe em producao" "true || { erro 'email: --email nao existe em producao"
mutante E11-ignora-modo-gravado $S 'base=${SEG_EMAIL_GRAVADO:-mailpit}' 'base=mailpit'
mutante E12-real-sem-recusa-por-nome-do-sandbox $T 'if [[ -n $v ]]; then erro "INVALIDA: api.env: $k (modo de e-mail REAL' 'if false; then erro "INVALIDA: api.env: $k (modo de e-mail REAL'
mutante E13-real-so-sandbox-nao-a-lista-inteira $T '[[ " ${SEG_MAIL_EXCLUIDAS[*]} " == *" $k "* ]]' '[[ $k == MAIL_SANDBOX_SMTP_HOST || $k == MAIL_SANDBOX_SMTP_PORT ]]'
mutante E14-mailpit-aceita-MAIL_REAL $T 'if [[ $k == MAIL_REAL_* ]]; then erro' 'if false; then erro'
mutante E15-real-sem-bloco-passa $T '|| ${SEG_EMAIL_MODO-} == real ) ]]' ') ]]'
mutante E16-flag-invalida-aceita $P 'seg_email_modo_valido "$SEG_EMAIL_FLAG" || {' 'true || {'
mutante E17-saida-mostra-valor $T 'if [[ -n $v ]]; then erro "INVALIDA: api.env: $k (modo de e-mail REAL: REMOVA' 'if [[ -n $v ]]; then erro "INVALIDA: api.env: $k=$v (modo de e-mail REAL: REMOVA'
mutante E18-estado-gravado-antes-da-mistura $S $'    mistura)\n      for a in' $'    mistura)\n      seg_email_persistir\n      for a in'
mutante E19-estado-nunca-persistido-no-conjunto-novo $S $'      seg_escrever_todos || return 1\n      seg_email_persistir || return 1 ;;' $'      seg_escrever_todos || return 1 ;;'
mutante G02-email-entrada-sem-uid $S '== 1 && $UID != 0 && -n ${INSTALADOR_EMAIL_ENTRADA-}' '== 1 && -n ${INSTALADOR_EMAIL_ENTRADA-}'
mutante G07-apos-abrir-sem-uid $T '== 1 && $UID != 0 && -x ${INSTALADOR_APOS_ABRIR-}' '== 1 && -x ${INSTALADOR_APOS_ABRIR-}'
mutante E20-mailpit-sem-linha-do-sandbox-passa $T "  if [[ \$SEG_EMAIL_MODO == mailpit ]]; then" "  if false; then"
mutante E21-mailpit-so-confere-o-host $T "[[ \${_ap[MAIL_SANDBOX_SMTP_PORT]-} == 1025 ]] ||" 'true ||'
mutante G05-limite-254-removido $V '(( ${#e} <= 254 )) || return 1' ':'
mutante G06-limite-254-vira-255 $V '(( ${#e} <= 254 )) || return 1' '(( ${#e} <= 255 )) || return 1'
mutante G01-ferramentas-segleitura-sem-uid $T '== 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-}' '== 1 && -n ${INSTALADOR_FERRAMENTAS-}'
mutante H01-hex-sem-ancora-final $H '|0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef)$'"'" '|0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef)'"'"
mutante H02-hex-sem-ancora-inicial $H "grep -Ev ':(b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31" "grep -Ev '(b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31"
mutante H03-hex-excecao-larga $H '|0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef)$' '|0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef|[0-9a-f]{64})$'
MC="$(modos_copia)"; modos_roda "$MC" && echo "controle (modos) antes: verde" || { echo "CONTROLE (MODOS) ANTES: FALHOU"; falhas=$((falhas + 1)); }; rm -rf "$MC"
mutante_modo() { # NOME ACAO ARQUIVO : acao = semx | maisx | omite
  local d; d="$(modos_copia)"
  case $2 in semx) chmod -x "$d/$3" ;; maisx) chmod +x "$d/$3" ;; omite) rm -f -- "$d/$3" ;; esac
  if modos_roda "$d"; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  rm -rf "$d"
}
for f in test/segredos_superadmin_test.sh test/render_test.sh test/certificado_test.sh test/mutantes_a2_test.sh test/mutantes_a2b_test.sh; do mutante_modo "M-semx-${f##*/}" semx "$f"; done
mutante_modo M-certificado-com-x maisx lib/certificado.sh
mutante_modo M-render-com-x maisx lib/render.sh
mutante_modo M-template-com-x maisx templates/nginx/hub.conf.template
mutante_modo M-tsv-com-x maisx test/fixtures/superadmin-emails-casos.tsv
for f in lib/render.sh lib/certificado.sh templates/nginx/hub.conf.template test/fixtures/superadmin-emails-casos.tsv test/segredos_superadmin_test.sh test/render_test.sh test/certificado_test.sh test/mutantes_a2_test.sh test/mutantes_a2b_test.sh; do mutante_modo "M-omite-${f##*/}" omite "$f"; done
MC="$(modos_copia)"; modos_roda "$MC" && echo "controle (modos) depois: verde" || { echo "CONTROLE (MODOS) DEPOIS: FALHOU"; falhas=$((falhas + 1)); }; rm -rf "$MC"
roda || { echo "CONTROLE DEPOIS: FALHOU"; falhas=$((falhas + 1)); } && echo "controle depois: verde"
[[ "$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)" == "$SHA0" ]] || { echo "ARVORE ALTERADA"; falhas=$((falhas + 1)); }
echo "mutantes: $falhas sobrevivente(s)/erro(s)"
[[ $falhas -eq 0 ]]
