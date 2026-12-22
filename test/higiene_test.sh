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

for f in "${ARQS[@]}"; do run bash -n "$f"; assert_rc 0 "bash -n $f"; done
for f in "${CODIGO[@]}"; do
  assert_eq 0 "$(grep -Ec '(^|[^[:alnum:]_])eval[[:space:]]' "$f")" "$f: sem eval"
  assert_eq 0 "$(grep -Ec '(^|[^[:alnum:]_-])(curl|wget)([[:space:]]|$)' "$f")" "$f: sem curl/wget"
  assert_eq 0 "$(grep -Ec '\$\{![A-Za-z_]' "$f")" "$f: sem indirecao \${!var}"
  assert_eq 0 "$(grep -Ec '(^|[[:space:];])set[[:space:]]+-[a-zA-Z]*x|set[[:space:]]+-o[[:space:]]+xtrace|BASH_XTRACEFD' "$f")" "$f: sem xtrace"
  assert_eq 0 "$(grep -Ec 'docker[[:space:]]+(pull|login|logout|push|build|compose)' "$f")" "$f: nao chama pull/login/logout/push/build"
done
# invisiveis em UTF-8 (bytes) em qualquer arquivo versionavel
INV="$(LC_ALL=C grep -rlP '\xE2\x80[\x8B-\x8F\xA8-\xAE]|\xE2\x81[\xA0-\xA4]|\xEF\xBB\xBF|\xC2\xA0' lib bin test README.md releases .gitignore tlds-reservados.txt trust 2>/dev/null | tr '\n' ' ')"
assert_eq "" "$INV" "nenhum caractere invisivel/bidi/BOM/NBSP (bytes)"
# arroba so em "docker pull ...@digest" (aqui: imagens "@sha256") e e-mail de teste
ARROBAS="$(grep -rn '@' lib bin README.md releases .gitignore | grep -Ev '@sha256|@\$digest|@\$D_|"\$\{?@\}?"|\$@|\[@\]|\$\{\*?@\}' | tr '\n' ';')"
assert_eq "" "$ARROBAS" "arrobas fora de @digest/@ do bash"
assert_eq "" "$(grep -rnE '[A-Za-z0-9._-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' lib bin README.md releases | tr '\n' ';')" "nenhum e-mail em codigo/docs de producao"
# hex >= 32 so nas constantes conhecidas (digest tem prefixo sha256:, cosign image conhecida)
HEX="$(grep -rnoE '[0-9a-f]{32,}' lib bin README.md releases tlds-reservados.txt | grep -Ev 'b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31' | tr '\n' ';')"
assert_eq "" "$HEX" "hex longo so a imagem do cosign por digest"
# modos no indice/arvore
for f in install.sh bin/verificar-release bin/ultima-versao test/run.sh test/stubs/docker test/stubs/cosign test/*_test.sh; do assert_eq 1 "$([[ -x $f ]] && echo 1 || echo 0)" "$f executavel"; done
for f in lib/common.sh lib/input.sh lib/verify.sh test/helpers.sh test/constantes.sh; do assert_eq 0 "$([[ -x $f ]] && echo 1 || echo 0)" "$f NAO executavel (biblioteca)"; done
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
