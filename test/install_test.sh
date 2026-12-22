#!/usr/bin/env bash
# install.sh verificar: guarda de shell, localizacao pelo proprio caminho, entradas, limpeza das variaveis de teste (N-3),
# blocos de aviso (TAG-IGNORADA e variavel de teste) no sucesso E na falha. O nucleo e SUBSTITUIDO por um stub numa COPIA da arvore.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

CP="$TMPT/copia"; cp -a "$RAIZ" "$CP"; rm -rf -- "$CP/.git"
cat >"$CP/bin/verificar-release" <<'STUB'
#!/usr/bin/env bash
# stub do nucleo: mostra se as variaveis de teste chegaram (DEFINIDAS, mesmo vazias) e emite os avisos pedidos
printf 'ITESTE=%s TENTRADA=%s\n' "${INSTALADOR_TESTE+definida}" "${TRUST_ENTRADA+definida}"
printf '%s\n' "$@" >"${STUB_ARGS:?}"
[[ -z ${STUB_ERR-} ]] || printf '%b\n' "$STUB_ERR" >&2
exit "${STUB_RC:-0}"
STUB
chmod 755 "$CP/bin/verificar-release"
IS() { run env "$@"; } # nome curto
BASE=(--tag v1.0.0 --perfil hml --namespace exemplo-ns --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo)
inst() { run env STUB_ARGS="$TMPT/args" "$@" bash "$CP/install.sh" verificar "${BASE[@]}"; }

# ---- guarda de shell (L-7): sh nao roda; pipe nao roda; sem subcomando nao roda ----
run sh "$RAIZ/install.sh" verificar "${BASE[@]}"; assert_rc 2 "sh recusa"; assert_contem "$RUN_OUT" 'exige o bash' "mensagem clara"
if command -v dash >/dev/null; then run dash "$RAIZ/install.sh" verificar; assert_rc 2 "dash recusa antes de qualquer construcao do bash"; assert_contem "$RUN_OUT" 'exige o bash' "dash: mensagem"; fi
run bash -c 'bash < "$1" ' _ "$RAIZ/install.sh"; assert_rc_diferente_de_zero "lido por pipe/stdin recusa"
run bash -c 'cat "$1" | bash -s verificar' _ "$RAIZ/install.sh"; assert_rc_diferente_de_zero "cat | bash recusa"; assert_contem "$RUN_OUT" 'nao por pipe' "mensagem do pipe"
run bash "$RAIZ/install.sh"; assert_rc 2 "sem subcomando recusa"
run bash "$RAIZ/install.sh" instalar; assert_rc 2 "subcomando desconhecido recusa"
run bash "$RAIZ/install.sh" ajuda; assert_rc 0 "ajuda"; assert_contem "$RUN_OUT" 'bash install.sh verificar' "ajuda mostra o uso"
# lib/ ou bin/ ausentes ao lado do script: recusa (sem cair no PATH)
mkdir -p "$TMPT/solto"; cp "$RAIZ/install.sh" "$TMPT/solto/"; run bash "$TMPT/solto/install.sh" ajuda; assert_rc 2 "sem lib/ e bin/ ao lado: recusa"
mkdir -p "$TMPT/bin-falso"; printf '#!/bin/sh\nexit 0\n' >"$TMPT/bin-falso/verificar-release"; chmod 755 "$TMPT/bin-falso/verificar-release"
run env PATH="$TMPT/bin-falso:$PATH" bash "$TMPT/solto/install.sh" ajuda; assert_rc 2 "um verificar-release no PATH nao substitui o do clone"

# ---- entradas validadas ANTES do nucleo (o stub grava os args: arquivo ausente = nucleo nao rodou) ----
nucleo_nao_rodou() { assert_sem_arquivo "$TMPT/args" "$1: o nucleo NAO foi chamado"; }
rm -f "$TMPT/args"
for t in v0.0.0-ensaio.1 v01.0.0 'v1.0.0;ls' $'v1.0.0\nx' ''; do rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --tag "$t" --perfil hml --namespace exemplo-ns --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo; assert_rc_diferente_de_zero "tag '${t//[^[:print:]]/?}' recusada"; nucleo_nao_rodou "tag"; done
for pf in dev HML '' 'hml;ls' ' prod' prod\ x; do rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --tag v1.0.0 --perfil "$pf" --namespace exemplo-ns --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo; assert_rc_diferente_de_zero "perfil '${pf:0:8}' recusado"; nucleo_nao_rodou "perfil"; done
for ns in 'Ex' 'a b' '$(id)' '' ; do rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --tag v1.0.0 --perfil hml --namespace "$ns" --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo; assert_rc_diferente_de_zero "namespace '${ns:0:8}' recusado"; nucleo_nao_rodou "namespace"; done
for c in 'rel' '/tmp/../x' '/tmp/a b' '/tmp/$(id)' "/tmp/a'b" '/tmp/a;b'; do rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --tag v1.0.0 --perfil hml --namespace exemplo-ns --docker-config "$c" --saida /tmp/saida --repo /tmp/repo; assert_rc_diferente_de_zero "caminho '${c:0:10}' recusado"; nucleo_nao_rodou "caminho"; done
run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --foo; assert_rc 2 "argumento desconhecido"
rm -f "$TMPT/args"; inst; assert_rc 0 "entradas validas chamam o nucleo"; assert_arquivo "$TMPT/args" "nucleo chamado"
assert_contem "$(tr '\n' ' ' <"$TMPT/args")" '--perfil hml' "perfil repassado"
for pf in hml prod; do rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar --tag v1.0.0 --perfil $pf --namespace exemplo-ns --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo; assert_rc 0 "perfil $pf aceito"; done

# ---- N-3: INSTALADOR_TESTE e TRUST_ENTRADA NAO chegam ao nucleo: NAO DEFINIDAS (definida inclui '' e 0) ----
inst; assert_eq 'ITESTE= TENTRADA=' "$(grep '^ITESTE=' <<<"$RUN_OUT")" "sem as variaveis: nao definidas no nucleo"
for v in 1 0 ''; do
  inst INSTALADOR_TESTE="$v" TRUST_ENTRADA="$v"
  assert_eq 'ITESTE= TENTRADA=' "$(grep '^ITESTE=' <<<"$RUN_OUT")" "com valor '$v' (definidas) o nucleo as recebe NAO DEFINIDAS"
done
inst INSTALADOR_TESTE=1; assert_eq 'ITESTE= TENTRADA=' "$(grep '^ITESTE=' <<<"$RUN_OUT")" "so INSTALADOR_TESTE definida: nao chega"
inst TRUST_ENTRADA=/tmp/x; assert_eq 'ITESTE= TENTRADA=' "$(grep '^ITESTE=' <<<"$RUN_OUT")" "so TRUST_ENTRADA definida: nao chega"

# ---- N-3 (2): aviso EM DESTAQUE se INSTALADOR_TESTE definida (inclusive vazia ou 0); 2x (inicio e fim); nunca o valor ----
conta_aviso() { grep -c 'variavel de TESTE definida' <<<"$RUN_OUT"; }
inst; assert_eq 0 "$(conta_aviso)" "sem a variavel: nenhum aviso"
for v in 1 0 ''; do inst INSTALADOR_TESTE="$v"; assert_eq 2 "$(conta_aviso)" "variavel definida como '$v': aviso 2x (inicio e fim)"; done
inst INSTALADOR_TESTE="$SENTINELA_SEGREDO"; assert_nao_contem "$RUN_OUT" "$SENTINELA_SEGREDO" "o valor da variavel nunca e impresso"
inst STUB_RC=3 INSTALADOR_TESTE=1; assert_rc 3 "o codigo do nucleo e preservado"; assert_eq 2 "$(conta_aviso)" "aviso tambem na FALHA"

# ---- L-1b: bloco TAG-IGNORADA no sucesso E na falha, 1x por tag, so nomes validados, sem repassar o resto do stderr no bloco ----
ERR='aviso: TAG-IGNORADA v1.1.0\naviso: TAG-IGNORADA v1.1.0\naviso: TAG-IGNORADA v1.2.0\naviso: TAG-IGNORADA v9.9.9;rm\naviso: TAG-IGNORADA $(id)\naviso: TAG-IGNORADA v0.0.0-ensaio.1\naviso: TAG-IGNORADA \naviso: outra coisa SEGREDO-NO-STDERR\nTAG-IGNORADA v3.0.0'
bloco() { sed -n '/^# ATENCAO: tag(s)/,/^####/p' <<<"$RUN_OUT"; }
inst STUB_ERR="$ERR"; assert_rc 0 "sucesso"
assert_eq 2 "$(bloco | grep -c '^#   v')" "bloco do sucesso: 2 tags (1x cada)"
assert_contem "$(bloco)" 'v1.1.0' "v1.1.0 no bloco"; assert_contem "$(bloco)" 'v1.2.0' "v1.2.0 no bloco"
for ruim in 'v9.9.9' '$(id)' 'ensaio' 'SEGREDO' 'v3.0.0' 'rm'; do assert_nao_contem "$(bloco)" "$ruim" "o bloco nao traz '$ruim'"; done
inst STUB_ERR="$ERR" STUB_RC=1; assert_rc 1 "falha"; assert_eq 2 "$(bloco | grep -c '^#   v')" "bloco tambem na FALHA"
inst STUB_ERR='aviso: outra coisa'; assert_eq 0 "$(bloco | grep -c .)" "sem tag ignorada: sem bloco"

# ---- Vigia C-D1: --imagem-cosign NAO existe no install.sh (so no bin/ para o roteiro) ----
rm -f "$TMPT/args"; run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar "${BASE[@]}" --imagem-cosign 'x@sha256:0'; assert_rc 2 "--imagem-cosign recusada pelo install.sh"; assert_contem "$RUN_OUT" 'argumento desconhecido' "mensagem"; nucleo_nao_rodou "imagem-cosign"
assert_eq 0 "$(grep -c 'imagem-cosign' "$RAIZ/install.sh")" "o install.sh nem cita --imagem-cosign"
# ---- Vigia C-D1: bloco ATENCAO (inicio e fim) quando --trust-env difere do padrao ----
conta_trust() { grep -c 'DIFERE do padrao' <<<"$RUN_OUT"; }
inst; assert_eq 0 "$(conta_trust)" "trust-env padrao: sem bloco"
run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar "${BASE[@]}" --trust-env /etc/ciocircle/trust.env; assert_eq 0 "$(conta_trust)" "trust-env igual ao padrao (explicito): sem bloco"
run env STUB_ARGS="$TMPT/args" bash "$CP/install.sh" verificar "${BASE[@]}" --trust-env /tmp/outro-trust.env; assert_rc 0 "trust-env diferente roda"; assert_eq 2 "$(conta_trust)" "trust-env diferente: bloco no INICIO e no FIM"
run env STUB_ARGS="$TMPT/args" STUB_RC=1 bash "$CP/install.sh" verificar "${BASE[@]}" --trust-env /tmp/outro-trust.env; assert_eq 2 "$(conta_trust)" "tambem na falha"
assert_contem "$(cat "$RAIZ/README.md")" 'trust-env' "README cita o --trust-env diferente do padrao"
# ---- Vigia L-D1: opcao sem valor = mensagem clara ----
for o in --tag --perfil --namespace --docker-config --saida --repo --trust-env; do
  run bash "$CP/install.sh" verificar "${BASE[@]/#/}" "$o"; assert_rc 2 "install.sh: $o sem valor"; assert_contem "$RUN_OUT" "a opcao $o exige um valor" "mensagem clara para $o"; assert_nao_contem "$RUN_OUT" 'unbound' "sem 'unbound variable' ($o)"
done
run bash "$RAIZ/bin/verificar-release" --tag; assert_rc 2 "verificar-release: opcao sem valor"; assert_contem "$RUN_OUT" 'exige um valor' "mensagem clara (bin)"
run bash "$RAIZ/bin/ultima-versao" --repo; assert_rc 2 "ultima-versao: opcao sem valor"; assert_contem "$RUN_OUT" 'exige um valor' "mensagem clara (ultima-versao)"
# ---- Lupa L-D-1: o aviso da variavel de teste aparece (2x) MESMO numa recusa de entrada ----
run env STUB_ARGS="$TMPT/args" INSTALADOR_TESTE=1 bash "$CP/install.sh" verificar --tag 'v1.0.0;ls' --perfil hml --namespace exemplo-ns --docker-config /tmp/cfg --saida /tmp/saida --repo /tmp/repo
assert_rc_diferente_de_zero "tag invalida recusada"; assert_eq 2 "$(conta_aviso)" "aviso de INSTALADOR_TESTE 2x tambem na recusa de entrada"
run env STUB_ARGS="$TMPT/args" INSTALADOR_TESTE=1 bash "$CP/install.sh" verificar --foo
assert_eq 2 "$(conta_aviso)" "aviso 2x tambem em argumento desconhecido"

resumo
