#!/usr/bin/env bash
# Higiene estatica do repositorio: sem eval/curl/wget/${!/source de variavel/set -x, sem invisiveis, sem e-mail, sem hex longo desconhecido,
# arquivos executaveis certos, tamanhos, bash -n, sentinela nunca impresso (S-6).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
mapfile -t ARQS < <(find install.sh lib bin test -type f \( -name '*.sh' -o -path 'bin/*' -o -path 'test/stubs/*' \) | sort)
assert_eq 1 "$([[ ${#ARQS[@]} -ge 15 ]] && echo 1 || echo 0)" "ha scripts suficientes para varrer (${#ARQS[@]})"
CODIGO=(install.sh lib/*.sh bin/*)
# listas EXATAS (grep -Fx): so estas linhas inteiras ficam fora do varredor; qualquer variacao (ex.: 'recusa_xtrace; set -x') continua pega
XT_PERMITIDAS="$TMPT/xt.perm"; ARROBAS_PERMITIDAS="$TMPT/arr.perm"
printf '%s\n' 'if [[ $- == *x* || ${SHELLOPTS-} == *xtrace* || -n ${BASH_XTRACEFD+x} ]]; then' '  echo '\''erro: rastro (xtrace) ligado: recusado, ele imprimiria valores de segredos (tire bash -x, SHELLOPTS=xtrace e BASH_XTRACEFD)'\'' >&2' '# recusa_xtrace : o rastro (xtrace) imprimiria os valores dos segredos. "set +x" interno nao basta (o rastro ja ligado imprime as linhas' '# anteriores e BASH_XTRACEFD/SHELLOPTS o redirecionam), entao RECUSA: $- com x, SHELLOPTS com xtrace ou BASH_XTRACEFD definida (mesmo vazia).' 'recusa_xtrace() {' '  if [[ $- == *x* || ${SHELLOPTS-} == *xtrace* || -n ${BASH_XTRACEFD+x} ]]; then' '    erro '\''rastro (xtrace) ligado: recusado, ele imprimiria valores de segredos (tire bash -x, SHELLOPTS=xtrace e BASH_XTRACEFD)'\''' '  recusa_xtrace || return 2' >"$XT_PERMITIDAS"
printf '%s\n' 'lib/segvalores.sh:SEG_ALFABETO_LINHA='\''^[A-Za-z0-9 +/=._:@,<>-]*$'\''' 'lib/segvalores.sh:  for x in "${SEG_PLACEHOLDERS[@]}"; do [[ $m != "$x" ]] || return 0; done' 'lib/segvalores.sh:seg_modelo_url() { printf '\''postgres://%s:%s@%s:5432/%s%s'\'' "$SEG_APP_DB_USER" "$2" "$SEG_DB_HOST" "$SEG_DB_BASE" "$1"; }' 'lib/segvalores.sh:    opmail) [[ $v =~ ^([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+|[A-Za-z0-9._-]+( [A-Za-z0-9._-]+)* <[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+>)$ ]] && ! seg_placeholder "$v" ;;' 'lib/segvalores.sh:    opemails) [[ $v =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+(,[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+)*$ ]] && ! seg_placeholder "$v" ;;' 'lib/segvalores.sh:seg_mail_endereco_ok() { [[ ${1-} =~ ^[a-z0-9][a-z0-9._+-]{0,63}@ciocircle\.com\.br$ ]]; }' >"$ARROBAS_PERMITIDAS"

for f in "${ARQS[@]}"; do run bash -n "$f"; assert_rc 0 "bash -n $f"; done
# conta_compose TEXTO : ocorrencias de "docker [opcoes globais] compose" que NAO sao exatamente "docker compose version". As opcoes sao tokens que comecam com
# '-' (com valor opcional) e NUNCA contem ; & | (a regex nao atravessa separadores); prosa ("o docker usa o compose") nao casa.
RE_DC='docker([[:space:]]+-[^[:space:];&|]+([[:space:]]+[^-[:space:];&|][^[:space:];&|]*)?)*[[:space:]]+compose([^[:alnum:]_-]|$)'
conta_compose() { echo $(( $(grep -oE "$RE_DC" <<<"$1" | wc -l) - $(grep -oE 'docker[[:space:]]+compose[[:space:]]+version([^[:alnum:]_-]|$)' <<<"$1" | wc -l) )); }
# controles POSITIVOS (a regex pega o furo) e NEGATIVOS (sem falso positivo)
assert_eq 0 "$(conta_compose 'docker compose version >/dev/null 2>&1')" "controle: docker compose version e permitido"
assert_eq 1 "$(conta_compose 'docker compose version; docker compose ps')" "controle C-0: ; com duas ocorrencias na linha"
assert_eq 1 "$(conta_compose 'docker compose version && docker compose ps')" "controle C-0: &&"
assert_eq 1 "$(conta_compose 'docker compose version || docker compose ps')" "controle C-0: ||"
assert_eq 1 "$(conta_compose 'docker compose version | docker compose ps')" "controle C-0: pipe"
assert_eq 1 "$(conta_compose 'docker compose ps')" "controle: outro subcomando"
assert_eq 1 "$(conta_compose 'docker --context x compose ps')" "controle L-EQ-4: --context x"
assert_eq 1 "$(conta_compose 'docker --context x --host y compose ps')" "controle L-EQ-7: varias opcoes globais"
assert_eq 1 "$(conta_compose 'docker --log-level=debug -H unix:///x compose version')" "controle: opcoes globais ate com version fora da lista branca exata"
assert_eq 2 "$(conta_compose 'docker compose ps; docker --context x compose up')" "controle: duas ocorrencias fora da lista"
assert_eq 0 "$(conta_compose '# o docker usa o compose do plugin (prosa)')" "sem falso positivo: prosa com as duas palavras"
assert_eq 0 "$(conta_compose 'erro: plugin compose do docker ausente')" "sem falso positivo: mensagem com a ordem inversa"
assert_eq 0 "$(conta_compose 'docker pull x; echo compose')" "sem falso positivo: compose em outro comando"

# L-E2T-5: une, com UM espaco, a linha cujo fim e uma barra REAL (barra final nao precedida de outra barra) com a seguinte (espacos iniciais da seguinte descartados)
juntar_continuacoes() { sed -e ':a' -e '/\(^\|[^\\]\)\\$/{N;s/[[:space:]]*\\\n[[:space:]]*/ /;ta' -e '}' "$1"; }
conta_arquivo() { conta_compose "$(juntar_continuacoes "$1")"; }
FIX="$TMPT/continuacao.fix"
printf 'docker \\\ncompose ps\n' >"$FIX"; assert_eq 1 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (a): docker + continuacao + compose ps e pego"
printf 'docker --context x \\\ncompose up\n' >"$FIX"; assert_eq 1 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (b): --context x + continuacao e pego"
printf 'docker pull x \\\necho compose\n' >"$FIX"; assert_eq 0 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (c): sem falso positivo (docker pull + echo compose)"
printf 'docker \\\n  --context x \\\n  compose ps\n' >"$FIX"; assert_eq 1 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (d): DUAS continuacoes em sequencia (3 linhas) e pego"
printf 'docker compose \\\nversion\n' >"$FIX"; assert_eq 0 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (e): docker compose + continuacao + version continua permitido"
printf 'docker compose version \\\necho ok\n' >"$FIX"; assert_eq 0 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (f): docker compose version com continuacao permitida e 0"
printf 'docker x \\\\\ncompose ps\n' >"$FIX"; assert_eq 0 "$(conta_arquivo "$FIX")" "controle L-E2T-5 (g): barra DUPLA no fim NAO e continuacao"
assert_arquivo lib/janela.sh "a F1 existe: lib/janela.sh (renomear a janela deixaria a guarda muda)"
for f in "${CODIGO[@]}"; do
  assert_eq 0 "$(grep -Ec '(^|[^[:alnum:]_])eval[[:space:]]' "$f")" "$f: sem eval"
  assert_eq 0 "$(grep -Fxv -e "  prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2 -o \"\$tmp/docker.asc\" https://download.docker.com/linux/ubuntu/gpg || rc=\$?" "$f" | grep -Ec '(^|[^[:alnum:]_-])(curl|wget)([[:space:]]|$)')" "$f: sem curl/wget (unica excecao: a linha INTEIRA do download da chave oficial da Docker, L-12 da fatia A)"
  assert_eq 0 "$(grep -Ec '\$\{![A-Za-z_]' "$f")" "$f: sem indirecao \${!var}"
  # fatia E: as linhas que RECUSAM o rastro (xtrace ligado) citam SHELLOPTS/BASH_XTRACEFD de proposito; qualquer outro uso continua proibido
  assert_eq 0 "$(grep -Fxv -f "$XT_PERMITIDAS" "$f" | grep -Ec '(^|[[:space:];])set[[:space:]]+-[a-zA-Z]*x|set[[:space:]]+-o[[:space:]]+xtrace|BASH_XTRACEFD')" "$f: sem xtrace"
  # fatia E: "docker compose version" (so cliente, sem daemon) e permitido no preflight; compose up/pull/etc continuam proibidos
  assert_eq 0 "$(grep -Ec 'docker[[:space:]]+(pull|login|logout|push|build)' "$f")" "$f: nao chama pull/login/logout/push/build"
  # F1: o cliente docker so e chamado por lib/janela.sh, pela porta unica (jdocker/jcmd), com subcomando LITERAL (login, logout, pull, image inspect)
  if [[ $f == lib/janela.sh ]]; then
    JCH="$(grep -Ev '^[[:space:]]*#|^(jdocker|jcmd)\(\)' "$f" | grep -oE '(^|[^[:alnum:]_])(jdocker|jcmd)[[:space:]]+[^[:space:](]' | wc -l | tr -d ' ')"
    JLIT="$(grep -Ev '^[[:space:]]*#|^(jdocker|jcmd)\(\)' "$f" | grep -oE '(^|[^[:alnum:]_])(jdocker|jcmd)[[:space:]]+"\$[A-Z_]+"[[:space:]]+(login|logout|pull|image[[:space:]]+inspect)([[:space:]]|$)' | wc -l | tr -d ' ')"
    assert_eq 4 "$JLIT" "$f: 4 OCORRENCIAS de chamada ao cliente, todas com subcomando LITERAL (login, logout, pull, image inspect)"
    assert_eq "$JLIT" "$JCH" "$f: nenhuma ocorrencia com subcomando em variavel, concatenado ou fora da lista (nem dois verbos na mesma linha)"
    assert_eq 1 "$(grep -c '^jdocker()' "$f")" "$f: uma unica definicao de jdocker"
    assert_eq 1 "$(grep -c '^jcmd()' "$f")" "$f: uma unica definicao de jcmd"
    assert_eq 1 "$(grep -c 'JAN_BIN/docker" --config' "$f")" "$f: o cliente e executado em um unico lugar (porta unica)"
  else
    assert_eq 0 "$(grep -Ec '(^|[^[:alnum:]_])(jdocker|jcmd)([[:space:]]|\(|$)' "$f")" "$f: nao usa a porta do cliente docker (so lib/janela.sh pode)"
  fi
  # LISTA BRANCA: o unico "docker compose" permitido e "docker compose version"; qualquer outro subcomando ou opcoes globais entre docker e compose
  # (--context x, --host y ...) contam (L-EQ-4/L-EQ-7), por SEGMENTO: a regex nunca atravessa ; & | (C-0, achado da Balanca)
  assert_eq 0 "$(conta_arquivo "$f")" "$f: so 'docker compose version' (lista branca; continuacoes de linha unidas)"
done
# invisiveis em UTF-8 (bytes) em qualquer arquivo versionavel
INV="$(LC_ALL=C grep -rlP '\xE2\x80[\x8B-\x8F\xA8-\xAE]|\xE2\x81[\xA0-\xA4]|\xEF\xBB\xBF|\xC2\xA0' lib bin test README.md releases .gitignore tlds-reservados.txt trust 2>/dev/null | tr '\n' ' ')"
assert_eq "" "$INV" "nenhum caractere invisivel/bidi/BOM/NBSP (bytes)"
# arroba so em "docker pull ...@digest" (aqui: imagens "@sha256") e e-mail de teste
ARROBAS="$(grep -rH '@' lib bin README.md releases .gitignore | grep -Fvx -f "$ARROBAS_PERMITIDAS" | grep -Ev '@sha256|@\$digest|@\$D_|"\$\{?@\}?"|\$@|\[@\]|\$\{\*?@\}' | tr '\n' ';')"
assert_eq "" "$ARROBAS" "arrobas fora de @digest/@ do bash"
assert_eq "" "$(grep -rnE '[A-Za-z0-9._-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' lib bin README.md releases | tr '\n' ';')" "nenhum e-mail em codigo/docs de producao"
# hex >= 32 so nas constantes conhecidas (digest tem prefixo sha256:, cosign image conhecida)
HEX="$(grep -rnoE '[0-9a-f]{32,}' lib bin README.md releases tlds-reservados.txt | grep -Ev ':(b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31|c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d|0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef)$' | tr '\n' ';')"
assert_eq "" "$HEX" "hex longo so a imagem do cosign por digest"
# modos no indice/arvore
for f in install.sh bin/verificar-release bin/ultima-versao test/run.sh test/stubs/docker test/stubs/cosign test/*_test.sh; do assert_eq 1 "$([[ -x $f ]] && echo 1 || echo 0)" "$f executavel"; done
for f in lib/preflight.sh lib/segleitura.sh lib/segredos.sh lib/segvalores.sh lib/common.sh lib/input.sh lib/verify.sh lib/ancora.sh lib/preparar.sh test/helpers.sh test/constantes.sh; do assert_eq 0 "$([[ -x $f ]] && echo 1 || echo 0)" "$f NAO executavel (biblioteca)"; done
# tamanho
for f in test/*_test.sh; do
  max=300; [[ $f == test/mutantes_test.sh ]] && max=450
  assert_eq 1 "$([[ $(wc -l <"$f") -le $max ]] && echo 1 || echo 0)" "$f dentro do limite de $max linhas"
done
# .gitignore protege o que importa
for p in env/segredo.env verificado.env trust.env x.pem; do
  run git check-ignore -q "$p"; assert_rc 0 ".gitignore cobre $p"
done
run git check-ignore -q env/exemplo.env.example; assert_rc 1 "exemplo .env.example NAO e ignorado"
# S-6: sentinela exportada nunca aparece nas saidas de erro e sucesso do verificar-release (varrido a cada run) e nao ha xtrace
run iso env SENTINELA_SEGREDO="$SENTINELA_SEGREDO" "$RAIZ/bin/verificar-release" --repo /nao/existe --tag v1.0.0 --perfil hml --namespace "$SENTINELA_SEGREDO" --docker-config /x --saida /y
assert_rc_diferente_de_zero "entrada invalida recusa"; assert_nao_contem "$RUN_OUT" "$SENTINELA_SEGREDO" "valor invalido NUNCA e ecoado (so o nome do campo)"
run iso env HUB_HOST="$SENTINELA_SEGREDO" bash -c 'source "$1/lib/input.sh"; input_validar_ambiente' _ "$RAIZ"
assert_rc_diferente_de_zero "HUB_HOST invalido"; assert_nao_contem "$RUN_OUT" "$SENTINELA_SEGREDO" "HUB_HOST invalido nao e ecoado"
run iso env SENTINELA_SEGREDO="$SENTINELA_SEGREDO" bash -x -c 'echo ok' ; assert_contem "$RUN_OUT" ok "controle: xtrace externo existe"

# N-3 (3): as variaveis de TESTE nao sao documentadas (README, releases/README e --ajuda); nem pelo nome
for f in README.md releases/README.md; do
  assert_eq 0 "$(grep -c -E 'INSTALADOR_TESTE|TRUST_ENTRADA' "$f")" "$f nao documenta as variaveis de teste"
done
run bash install.sh ajuda; assert_nao_contem "$RUN_OUT" INSTALADOR_TESTE "ajuda nao cita INSTALADOR_TESTE"; assert_nao_contem "$RUN_OUT" TRUST_ENTRADA "ajuda nao cita TRUST_ENTRADA"
run bash install.sh --ajuda; assert_nao_contem "$RUN_OUT" INSTALADOR_TESTE "--ajuda nao cita INSTALADOR_TESTE"
# nada sugere baixar e executar direto (README e ajuda)
assert_eq 0 "$(grep -c -i -E 'curl|wget|\| *(ba)?sh' README.md)" "README nao sugere curl|sh"
assert_contem "$(cat README.md)" 'git fetch --tags' "README traz o limite de frescor (git fetch --tags)"
assert_contem "$(cat README.md)" 'TAG-IGNORADA' "README explica o aviso TAG-IGNORADA"
assert_contem "$(cat README.md)" 'clone raso' "README diz que clone raso nao vale"
# a limpeza de DOCKER_* e o --context default estao no codigo do docker run (leitura estatica)
assert_contem "$(cat lib/verify.sh)" 'docker --context default run' "docker run fixa --context default"
assert_contem "$(cat lib/verify.sh)" '^DOCKER_[A-Z0-9_]+$' "nomes DOCKER_* validados antes de virarem argumento"

resumo
