#!/usr/bin/env bash
# fatia E2: protecao do AMBIENTE do preparar (bash -p, PATH fixo, env -i, lista branca, funcao exportada) e varreduras estaticas. Sem root; recusa EUID 0.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
if [[ $EUID == 0 ]]; then printf 'erro: a suite do preparar nao roda como root\n' >&2; exit 2; fi
CL="$TMPT/clone"; cp -a "$RAIZ" "$CL"; rm -rf "$CL/.git"; chmod -R go-w "$CL"
# ---- funcao pura da lista branca (R-9), com uid 0 e 1000 ----
# shellcheck disable=SC1090
source <(sed -n '/^preparar_lista_branca() {/,/^}/p' "$CL/install.sh")
L1000="$(preparar_lista_branca 1000 1 xterm-256color INSTALADOR_A=1 FORA=2 INSTALADOR_B=x)"
assert_eq "PATH=/usr/sbin:/usr/bin:/sbin:/bin
LANG=C
LC_ALL=C
HOME=/root
TERM=xterm-256color
INSTALADOR_A=1
INSTALADOR_B=x" "$L1000" "uid 1000 + TESTE=1: lista branca exata, so ganchos INSTALADOR_*"
L0="$(preparar_lista_branca 0 1 xterm INSTALADOR_A=1)"; assert_nao_contem "$L0" INSTALADOR "uid 0: NENHUM gancho passa, mesmo com TESTE=1"
assert_nao_contem "$(preparar_lista_branca 1000 0 xterm INSTALADOR_A=1)" INSTALADOR "TESTE diferente de 1: nenhum gancho"
assert_nao_contem "$(preparar_lista_branca 1000 '' xterm INSTALADOR_A=1)" INSTALADOR "TESTE vazio: nenhum gancho"
assert_contem "$(preparar_lista_branca 0 '' 'a b' )" 'TERM=dumb' "TERM com espaco vira dumb"
assert_contem "$(preparar_lista_branca 0 '' '$(id)')" 'TERM=dumb' "TERM com metacaractere vira dumb"
assert_contem "$(preparar_lista_branca 0 '' "$(printf 'x%.0s' $(seq 41))")" 'TERM=dumb' "TERM longa demais vira dumb"
assert_contem "$(preparar_lista_branca 0 '' '')" 'TERM=dumb' "TERM vazio vira dumb"
assert_eq "PATH=/usr/sbin:/usr/bin:/sbin:/bin
LANG=C
LC_ALL=C
HOME=/root
TERM=dumb" "$(preparar_lista_branca 0 1 'a b' INSTALADOR_X=1)" "controle: uid 0 = 4 fixas + TERM, nada mais"

# ---- ambiente REAL: o processo que roda o preparar enxerga so a lista branca ----
FER="$TMPT/fer"; mkdir -p "$FER"; chmod 755 "$TMPT"
# o stub de getent despeja o ambiente do processo que o chamou (o preparar reexecutado) num arquivo e depois falha de proposito (nada e escrito)
cat >"$FER/getent" <<STUB
#!/bin/bash
/usr/bin/env >"$TMPT/env.visto"; declare -Fx >"$TMPT/fx.visto"; p=\$PPID; while [[ \$p -gt 1 ]] && ! tr '\\0' ' ' <"/proc/\$p/cmdline" | grep -q 'install.sh preparar'; do p=\$(awk '/^PPid:/ {print \$2}' "/proc/\$p/status"); done; while q=\$(awk '/^PPid:/ {print \$2}' "/proc/\$p/status"); tr '\\0' ' ' <"/proc/\$q/cmdline" | grep -q 'install.sh preparar'; do p=\$q; done; printf '%s\n' "\$p" >>"$TMPT/exec.log"; exit 2
STUB
chmod 755 "$FER/getent"
amb() { rm -f "$TMPT/env.visto" "$TMPT/fx.visto" "$TMPT/exec.log"; run env -i PATH=/usr/bin:/bin INSTALADOR_TESTE=1 "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_PREFIXO_ETC=$TMPT/e" "INSTALADOR_PREFIXO_SRV=$TMPT/s" "INSTALADOR_PAIS_ATE=$CL" "INSTALADOR_UID_RAIZ=$(id -u)" INSTALADOR_EUID_TESTE=0 "$@" /bin/bash -p "$CL/install.sh" preparar; }
BASHENVF="$TMPT/bashenv"; printf 'echo BASHENV-RODOU >>"%s/marca"\n' "$TMPT" >"$BASHENVF"
amb LD_PRELOAD=/nao/existe BASH_ENV="$BASHENVF" PROMPT_COMMAND='echo PC >>"$TMPT/marca"' SHELLOPTS=posix IFS=x CDPATH=/tmp GLOBIGNORE='*' LD_LIBRARY_PATH=/x PYTHONPATH=/x HUB_SEGREDO="$SENTINELA_SEGREDO"
if [[ -f $TMPT/env.visto ]]; then
  NOMES="$(grep -Eo '^[A-Za-z_][A-Za-z0-9_]*=' "$TMPT/env.visto" | grep -Ev '^(PWD|SHLVL|OLDPWD|_)=' | sort | tr '\n' ' ')"
  assert_eq "HOME= INSTALADOR_EUID_TESTE= INSTALADOR_FERRAMENTAS= INSTALADOR_PAIS_ATE= INSTALADOR_PREFIXO_ETC= INSTALADOR_PREFIXO_SRV= INSTALADOR_REEXEC= INSTALADOR_TESTE= INSTALADOR_UID_RAIZ= LANG= LC_ALL= PATH= TERM= " "$NOMES" "o processo reexecutado ve EXATAMENTE a lista branca (nomes)"
  assert_eq 0 "$(grep -Ec '^(LD_PRELOAD|BASH_ENV|PROMPT_COMMAND|SHELLOPTS|IFS|CDPATH|GLOBIGNORE|LD_LIBRARY_PATH|PYTHONPATH|HUB_SEGREDO)=' "$TMPT/env.visto")" "variaveis hostis NAO chegam"
  assert_eq 1 "$(grep -c '^HOME=/root$' "$TMPT/env.visto")" "HOME=/root"; assert_eq 1 "$(grep -c "^PATH=$FER:/usr/sbin:/usr/bin:/sbin:/bin\$" "$TMPT/env.visto")" "PATH fixo (so o gancho de ferramentas de teste vem antes)"
  assert_eq 1 "$(grep -c '^LC_ALL=C$' "$TMPT/env.visto")" "LC_ALL=C"; assert_eq 1 "$(grep -c '^INSTALADOR_REEXEC=1$' "$TMPT/env.visto")" "marca valendo 1"
  assert_eq "" "$(cat "$TMPT/fx.visto")" "nenhuma funcao exportada no processo reexecutado"
  assert_eq 1 "$(sort -u "$TMPT/exec.log" | wc -l | tr -d ' ')" "o preparar roda UMA vez (um so processo chama o getent)"
else assert_eq 1 0 "o stub de getent nao foi chamado (o preparar nao chegou a fase A)"; fi
assert_sem_arquivo "$TMPT/marca" "BASH_ENV e PROMPT_COMMAND NAO rodaram (bash -p + env -i)"
# Balanca (rc 2->1): com o clone ACEITO pela conferencia previa (UID_RAIZ = meu uid, pais ate o clone) e SEM o gancho de euid, o fluxo INTEIRO chega a recusa de root (rc 2)
run env -i PATH=/usr/bin:/bin INSTALADOR_TESTE=1 "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_PREFIXO_ETC=$TMPT/e" "INSTALADOR_PREFIXO_SRV=$TMPT/s" "INSTALADOR_PAIS_ATE=$CL" "INSTALADOR_UID_RAIZ=$(id -u)" /bin/bash -p "$CL/install.sh" preparar
assert_rc 2 "clone aceito + usuario comum: a recusa de root (rc 2) segue valendo depois da conferencia previa"; assert_contem "$RUN_OUT" 'root de verdade' "... com a mensagem 'root de verdade'"; assert_nao_contem "$RUN_OUT" 'precisa ser do root' "... e NAO a da conferencia previa"
# funcao exportada hostil (export -f de comandos que o preparar usa) nao chega
amb BASH_FUNC_id%%='() { echo PWNED >"'"$TMPT"'/pwned"; }' BASH_FUNC_install%%='() { echo PWNED >"'"$TMPT"'/pwned"; }' BASH_FUNC_printf%%='() { echo PWNED >"'"$TMPT"'/pwned"; }' BASH_FUNC_env%%='() { echo PWNED >"'"$TMPT"'/pwned"; }'
assert_sem_arquivo "$TMPT/pwned" "funcao exportada (id/install/printf/env) nunca executa"
assert_eq "" "$(cat "$TMPT/fx.visto" 2>/dev/null)" "e nao ha funcao exportada na 2a passada"
# marca: 0 e lixo reexecutam; marca 1 + ambiente sujo recusa (R-8)
rm -f "$TMPT/exec.log"; amb INSTALADOR_REEXEC=0; assert_eq 1 "$(sort -u "$TMPT/exec.log" 2>/dev/null | wc -l | tr -d ' ')" "marca 0: reexecuta (1 execucao)"
rm -f "$TMPT/exec.log"; amb INSTALADOR_REEXEC=xyz; assert_eq 1 "$(sort -u "$TMPT/exec.log" 2>/dev/null | wc -l | tr -d ' ')" "marca lixo: reexecuta"
run env -i PATH=/usr/bin:/bin INSTALADOR_REEXEC=1 LD_PRELOAD=/x INSTALADOR_TESTE=1 /bin/bash -p "$CL/install.sh" preparar --reexecutado
assert_rc 2 "R-8: marca + ambiente sujo: recusa (sem reexecutar)"; assert_contem "$RUN_OUT" 'fora da lista branca' "R-8: mensagem"
run env -i PATH=/usr/bin:/bin /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_rc 1 "so o argumento interno sem a marca nao pula a protecao (reexecuta e chega a conferencia previa do clone, que recusa: clone nao e do root)"; assert_contem "$RUN_OUT" 'precisa ser do root' "... e a recusa e a da conferencia previa (passou pela reexecucao), nao a do ambiente"
# 2a passada com o ambiente EXATO da lista branca: controle (segue ate a recusa de root) e, com UMA funcao exportada, recusa o ambiente (R-8)
LB=(PATH=/usr/sbin:/usr/bin:/sbin:/bin LANG=C LC_ALL=C HOME=/root TERM=dumb INSTALADOR_REEXEC=1)
run env -i "${LB[@]}" /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_rc 1 "controle: ambiente exato passa a verificacao"; assert_contem "$RUN_OUT" 'precisa ser do root' "controle: segue ate a conferencia previa do clone (depois do ambiente)"
run env -i "${LB[@]}" 'BASH_FUNC_x%%=() { :; }' /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_rc 2 "R-8: funcao exportada na 2a passada: recusa"; assert_contem "$RUN_OUT" 'fora da lista branca' "R-8: mensagem (funcao exportada)"
run env -i "${LB[@]}" EXTRA=1 /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_contem "$RUN_OUT" 'fora da lista branca' "R-8: variavel a mais"
run env -i "${LB[@]/HOME=\/root/HOME=\/tmp}" /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_contem "$RUN_OUT" 'fora da lista branca' "R-8: valor diferente (HOME)"
run env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LANG=C HOME=/root TERM=dumb INSTALADOR_REEXEC=1 /bin/bash -p "$CL/install.sh" preparar --reexecutado; assert_contem "$RUN_OUT" 'fora da lista branca' "R-8: variavel a menos (LC_ALL)"
# xtrace: o preparar recusa (rc 2) e nao imprime valores
run env -i PATH=/usr/bin:/bin /bin/bash -px "$CL/install.sh" preparar; assert_contem "$RUN_OUT" 'rastro (xtrace)' "xtrace: recusado"; assert_nao_contem "$RUN_OUT" 'root de verdade' "xtrace: o preparar PARA (nao segue ate a checagem de root)"
# ---- preparar_euid_valido (pura): so root de verdade (uid E euid 0); o gancho so vale em teste com uid real != 0 ----
# shellcheck disable=SC1090
source <(sed -n '/^preparar_euid_valido() {/,/^}/p' "$CL/lib/preparar.sh")
ev() { preparar_euid_valido "$@" && echo 1 || echo 0; }
assert_eq 1 "$(ev 0 0 '' '')" "euid: uid 0 e euid 0 vale"; assert_eq 0 "$(ev 0 1000 '' '')" "euid: uid 0 com euid 1000 recusa"; assert_eq 0 "$(ev 1000 0 '' '')" "euid: uid 1000 com euid 0 recusa"
assert_eq 0 "$(ev 1000 1000 '' '')" "euid: comum recusa"; assert_eq 1 "$(ev 1000 1000 1 0)" "euid: gancho de teste (uid != 0, TESTE=1) vale"
assert_eq 0 "$(ev 1000 1000 '' 0)" "euid: gancho sem TESTE recusa"; assert_eq 0 "$(ev 0 1000 1 0)" "euid: uid real 0: o gancho e IGNORADO"; assert_eq 0 "$(ev 0 1 1 0)" "euid: uid 0, euid 1: o gancho e ignorado"
# ---- cada gancho de prep_ganchos exige, NA MESMA LINHA, INSTALADOR_TESTE=1 e uid real != 0 ----
GAN="$(sed -n '/^prep_ganchos() {/,/^}/p' "$CL/lib/preparar.sh" | grep -E '\$\{INSTALADOR_[A-Z_]+-')"
assert_eq 1 "$([[ -n $GAN ]] && echo 1 || echo 0)" "ha ganchos em prep_ganchos"
assert_eq 0 "$(grep -vc 'INSTALADOR_TESTE-} == 1 && $UID != 0 &&' <<<"$GAN")" "todo gancho tem a guarda (TESTE=1 e uid real != 0) na mesma linha"
# sem -p: recusa (nao reexecuta)
run env -i PATH=/usr/bin:/bin /bin/bash "$CL/install.sh" preparar; assert_rc 2 "sem bash -p: recusa"; assert_contem "$RUN_OUT" 'modo privilegiado' "mensagem do -p"
run env -i PATH=/usr/bin:/bin /bin/bash -p -c 'cd "$1" && bash -p install.sh preparar' _ "$CL"; assert_rc 2 "caminho relativo: recusa"; assert_contem "$RUN_OUT" 'ABSOLUTO' "mensagem do caminho"
# TERM sujo e validado antes de entrar no ambiente
amb 'TERM=a b;c'; assert_eq 1 "$(grep -c '^TERM=dumb$' "$TMPT/env.visto" 2>/dev/null)" "TERM invalido vira dumb no processo reexecutado"
amb TERM=xterm-256color; assert_eq 1 "$(grep -c '^TERM=xterm-256color$' "$TMPT/env.visto" 2>/dev/null)" "TERM valido passa"
# hook com uid real != 0 so vale com INSTALADOR_TESTE=1: sem ele o gancho NAO chega ao processo reexecutado
rm -f "$TMPT/env.visto"; run env -i PATH=/usr/bin:/bin "INSTALADOR_FERRAMENTAS=$FER" INSTALADOR_PREFIXO_ETC=/x /bin/bash -p "$CL/install.sh" preparar
assert_sem_arquivo "$TMPT/env.visto" "producao: o stub de ferramentas nao vale (getent do sistema)"

# ---- R-10: ordem estatica: nada externo antes do reexec no ramo preparar ----
RAMO="$(sed -n '/^if \[\[ ${1-} == preparar \]\]; then/,/builtin exec/p' install.sh)"
assert_contem "$RAMO" 'builtin exec /usr/bin/env -i' "o ramo termina no exec com env -i"
ANTES="$(sed -n '/^if \[\[ ${1-} == preparar \]\]; then/,/builtin exec/p' install.sh | sed '$d' | sed "s/'[^']*'//g")"
assert_eq 0 "$(grep -Ec '(^|[^[:alnum:]_/-])(realpath|readlink|id|dirname|basename|cat|stat|grep|sed|awk|sort|env|git|docker|date|mktemp|ls|cp|mv|rm|install)([[:space:]]|$)' <<<"$ANTES")" "R-10: nenhum comando externo antes do reexec (so builtins)"
assert_eq 0 "$(grep -Ec '\$\(id|`id' <<<"$ANTES")" "R-10: nunca id -u (usa EUID/UID)"
assert_eq 2 "$(grep -n '\$- == \*p\*' <<<"$ANTES" | cut -d: -f1 | head -1)" "o teste do -p e a 1a linha do ramo"
assert_eq 3 "$(grep -n 'PATH=/usr/sbin' <<<"$ANTES" | cut -d: -f1 | head -1)" "o PATH e fixado logo apos o teste do -p"
# ---- L-E2P-2: trust_gravar nunca sobrescreve (mv -T -n) e nao deixa temporario ----
G2="$TMPT/g2"; mkdir -p "$G2"; printf 'ORIGINAL\n' >"$G2/trust.env"; chmod 644 "$G2/trust.env"
run env INSTALADOR_TESTE=1 INSTALADOR_UID_ANCORA="$(id -u)" bash -c 'source "$1/lib/verify.sh"; trust_gravar "$2" "$3" "$4"' _ "$RAIZ" "$G2/trust.env" "SHA256:x" "abc"
assert_rc_diferente_de_zero "trust_gravar sobre arquivo existente: recusa (mv -n)"; assert_eq 'ORIGINAL' "$(cat "$G2/trust.env")" "o arquivo existente NAO foi sobrescrito"
assert_eq 1 "$(find "$G2" -mindepth 1 | wc -l | tr -d ' ')" "sem temporario residual apos a recusa do mv -n"
# ---- prep_clone_ok ISOLADO (camada COMPLETA; a conferencia previa do install.sh recusa antes nos testes de fluxo, entao as camadas daqui so se provam por chamada direta) ----
# erro de processo: v3 mostrou E20/E21/E23/E24 (mutantes do E2 v1) sobrevivendo depois que a v2 pos a conferencia previa na frente
pco() { run env INSTALADOR_TESTE=1 "INSTALADOR_UID_RAIZ=$(id -u)" "$@" bash -c 'source "$1/lib/preparar.sh"; prep_ganchos; PREP_DIF=(); prep_clone_ok "$2"; rc=$?; printf "%s\n" "${PREP_DIF[@]}"; exit "$rc"' _ "$CL" "$CL"; }
pco INSTALADOR_PAIS_ATE="$CL"; assert_rc 0 "prep_clone_ok isolado: controle positivo (clone do dono certo, pais ate o clone)"; assert_eq "" "$RUN_OUT" "controle: nenhuma diferenca"
pco INSTALADOR_PAIS_ATE="$CL" INSTALADOR_PREFIXO_SRV="$TMPT"; assert_rc 1 "prep_clone_ok isolado: clone sob /srv/ciocircle (prefixo de teste): recusa"; assert_contem "$RUN_OUT" 'nunca executa codigo' "isolado: mensagem do /srv"
chmod 666 "$CL/lib/verify.sh"; pco INSTALADOR_PAIS_ATE="$CL"; assert_rc 1 "prep_clone_ok isolado: lib/verify.sh (fora dos 4 da conferencia previa) gravavel por outros: recusa"; assert_contem "$RUN_OUT" 'lib/verify.sh precisa ser do root' "isolado: cita o arquivo e o modo"; chmod 644 "$CL/lib/verify.sh"
chmod 775 "$TMPT"; pco INSTALADOR_PAIS_ATE="$TMPT"; assert_rc 1 "prep_clone_ok isolado: pasta PAI gravavel por grupo (subida alem do clone): recusa"; assert_contem "$RUN_OUT" "o diretorio $TMPT precisa" "isolado: cita o pai"; chmod 755 "$TMPT"
pco INSTALADOR_PAIS_ATE="$CL" INSTALADOR_UID_RAIZ=0; assert_rc 1 "prep_clone_ok isolado: dono diferente do root (uid 0 injetado): recusa"; assert_contem "$RUN_OUT" "o diretorio $CL/lib precisa ser do root" "isolado: o dono da pasta lib/ e conferido (mensagem da pasta)"
pco INSTALADOR_PAIS_ATE="$CL"; assert_rc 0 "prep_clone_ok isolado: controle positivo DEPOIS (nada ficou alterado)"
resumo
