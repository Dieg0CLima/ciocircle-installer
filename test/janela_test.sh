#!/usr/bin/env bash
# F1, install.sh janela: ordem login < verificar < pull < logout, mesmo --config em tudo, ambiente e PATH limpos, restos recusados, falhas fecham a janela.
# Tudo com stubs estritos (test/stubs-f), sem rede, sem root. NADA aqui prova o ensaio real (B-FV-1): so a execucao real prova o docker de verdade.
set -uo pipefail
# shellcheck source=test/helpers_f.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers_f.sh"
f1_monta
linha() { grep -n -m1 -- "$1" "$LOG" | cut -d: -f1; }   # numero da 1a linha do log que casa
cfgs() { sed -n "s/^chamada sub=$1 cfg=//p" "$LOG"; }
limpo() { assert_eq "" "$(so_dir "$SRV/home/.docker")" "$1: home/.docker vazio (credencial e diretorio da janela apagados)"; }
nada() { assert_eq 0 "$(grep -c '^chamada' "$LOG")" "$1: nenhuma chamada ao docker"; }
reset() { : >"$LOG"; }

# ---- caminho feliz ----
jan; assert_rc 0 "janela completa"; assert_contem "$RUN_OUT" 'ok: janela fechada; 2 imagem' "mensagem final"
L1=$(linha 'sub=login'); L2=$(linha '^verificar'); L3=$(linha 'sub=pull'); L5=$(linha 'sub=logout'); L6=$(linha 'sub=image')
assert_eq 1 "$(( L1 < L2 && L2 < L3 && L3 < L5 && L5 < L6 ? 1 : 0 ))" "ordem: login < verificar < pull < logout < conferencia dos RepoDigests"
assert_eq 2 "$(cfgs pull | wc -l)" "dois pulls (api e web-hml no perfil hml)"
N=$( { cfgs login; cfgs pull; cfgs logout; sed -n 's/^verificar cfg=//p' "$LOG"; } | sort -u | wc -l )
assert_eq 1 "$N" "C-F1-1: login, verificar, pull e logout usam O MESMO --config DIR"
assert_eq 1 "$([[ $(cfgs login) == "$SRV"/home/.docker/janela.* ]] && echo 1 || echo 0)" "o DIR e novo, sob home/.docker"
assert_eq 1 "$([[ $(cfgs image | sort -u | wc -l) == 1 && $(cfgs image | head -1) != "$SRV"/* ]] && echo 1 || echo 0)" "a conferencia usa so um diretorio de apoio, nunca o da credencial nem ~/.docker"
assert_eq 0 "$(grep -c 'ambiente-vazou\|FORMA-IMPREVISTA\|CREDENCIAL-CHAMADA\|verificar-recebeu' "$LOG")" "nenhuma DOCKER_*/COMPOSE_*/INSTALADOR_* chegou ao cliente; formas todas esperadas"
assert_eq 1 "$(grep -c 'login-token-confere' "$LOG")" "o stub recebeu o token certo pela entrada padrao"
limpo "feliz"; assert_eq "verificado.env " "$(so_dir "$SRV/saida/s1")" "saida so tem verificado.env"
assert_eq 600 "$(stat -c %a "$SRV/saida/s1/verificado.env")" "verificado.env 0600"
assert_eq 2 "$(grep -c '^args pull ghcr.io/exemplo-ns/ciocircle-[a-z-]*@sha256:[0-9a-f]\{64\}$' "$LOG")" "os 2 pulls sao por DIGEST (ghcr.io/<ns>/<pacote>@sha256:...), nunca por tag"
assert_eq 1 "$(grep -c '^args login ghcr.io -u conta-maquina --password-stdin$' "$LOG")" "login so com --password-stdin (nenhum valor em argv)"
# o PATH do cliente: um diretorio so (sem ':'), temporario, sem ajudante de credenciais; o diretorio sumiu
P="$(sed -n 's/^path //p' "$LOG" | sort -u)"
assert_eq 1 "$([[ $P != *:* && $P != "$STUBS" ]] && echo 1 || echo 0)" "C-F1-1 (Vigia): PATH do cliente e UM diretorio proprio, sem o PATH do chamador"
assert_eq 1 "$([[ ! -e $P ]] && echo 1 || echo 0)" "o diretorio de apoio do PATH foi removido"
assert_arquivo "$STUBS/docker-credential-fake" "controle positivo: o ajudante de credenciais de mentira EXISTE no PATH do chamador (e nunca foi chamado)"
# varredura da sentinela (argv do stub nao a tem; arquivos, logs e o servidor todo)
assert_eq 0 "$(grep -rlF "$SENTINELA_SEGREDO" "$SRV" "$LOG" 2>/dev/null | wc -l)" "L-F-4: a sentinela nao esta em /srv nem no log do stub"

# ---- cadeia da credencial ate o cosign (B da Claude Code): DIR da janela -> --docker-config -> verify_slot -> -v DIR:/root/.docker:ro (so leitura, nada mais do host) ----
assert_eq 1 "$(grep -c -- '--docker-config "$JAN_DIR"' "$CP/lib/janela.sh")" "a janela entrega o DIR da credencial ao verificar-release por --docker-config"
assert_eq 1 "$(grep -cF 'verify_slot "$slot" "${DIG[$slot]}" "${DIG[$SLOT_SHAKEY]}" "$tag" "$TMP/cosign.pub" "$cfg" "$ns" "$imagem"' "$RAIZ/bin/verificar-release")" "o verificar-release (o REAL, nao o stub) passa o --docker-config (cfg) ao verify_slot"
assert_eq 1 "$(grep -c -- '-v "$cfg:/root/.docker:ro" -v "$pub:/cosign.pub:ro"' "$CP/lib/verify.sh")" "o verify_slot monta SO o DIR (somente leitura) em /root/.docker do conteiner do cosign"
assert_eq 2 "$(grep -c '^cosign-mount ' "$LOG")" "o cosign (verify_slot real) recebeu 2 montagens, uma por slot"
assert_eq 1 "$(grep '^cosign-mount ' "$LOG" | sort -u | wc -l)" "as duas montagens sao iguais"
assert_eq 1 "$([[ $(grep '^cosign-mount ' "$LOG" | sort -u) == "cosign-mount $(cfgs login):/root/.docker:ro" ]] && echo 1 || echo 0)" "o cosign monta SO o DIR da janela (o mesmo do login), somente leitura, nunca o config padrao"
# ---- o token fica na memoria e some em todo caminho (harness em processo: JAN_TOK nunca exportada, nunca definida no fim) ----
hx() { local -a amb; mapfile -t amb < <(f1_ambiente); run env "${amb[@]}" "$@" bash -c 'source "$1/lib/verify.sh"; source "$1/lib/janela.sh"; shift; "$@"; rc=$?; printf "TOK=%s EXP=%s\n" "${JAN_TOK+definida}" "$(export -p | grep -c JAN_TOK)"; exit $rc' _ "$CP" servidor_janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/s$((++NS))"; }
for v in "" STUB_LOGIN_FALHA=1 STUB_CREDSTORE=1 STUB_VER_RC=7 STUB_PULL_FALHA=ciocircle-api STUB_LOGOUT_FALHA=1 STUB_INSPECT=vazio; do
  hx $v; assert_contem "$RUN_OUT" 'TOK= EXP=0' "token indefinido e nunca exportado ao fim (${v:-sucesso})"
done

# ---- falhas: a janela fecha e diz o que faltou ----
reset; jan STUB_LOGIN_FALHA=1 STUB_ECO=1; assert_rc 1 "login falho"; limpo "login falho"
assert_nao_contem "$RUN_OUT" "$SENTINELA_SEGREDO" "login falho: a mensagem nao traz o token (o stub o ecoa no stderr)"
assert_eq 0 "$(grep -c 'verificar\|sub=pull' "$LOG")" "login falho: nem verificar nem pull"; assert_eq 1 "$(grep -c 'sub=logout' "$LOG")" "login falho: logout mesmo assim (a janela abriu)"
assert_eq "" "$(so_dir "$SRV/saida/s$NS")" "login falho: a saida nem foi criada"; assert_sem_arquivo "$SRV/saida/s$NS" "login falho: sem saida"
reset; jan STUB_CREDSTORE=1; assert_rc 1 "credencial fora do diretorio (credsStore)"; assert_contem "$RUN_OUT" 'REVOGUE' "manda revogar"; limpo "credsStore"
assert_eq 0 "$(grep -c 'verificar\|sub=pull' "$LOG")" "credsStore: nada alem do login e do logout"
reset; jan STUB_VER_RC=7; assert_rc 1 "verificacao falha"; assert_contem "$RUN_OUT" "a verificacao da release falhou" "verificar falho: a mensagem e a da verificacao (nao a de outro passo)"; limpo "verificar falho"; assert_eq 0 "$(grep -c 'sub=pull' "$LOG")" "verificar falho: nenhum pull"; assert_eq 1 "$(grep -c sub=logout "$LOG")" "verificar falho: logout feito"
reset; jan STUB_PULL_FALHA=ciocircle-web-hml; assert_rc 1 "pull parcial: o 2o falha"; limpo "pull parcial"
assert_contem "$RUN_OUT" 'ciocircle-web-hml falhou' "diz qual faltou"; assert_eq 2 "$(grep -c 'sub=pull' "$LOG")" "o 1o baixou, o 2o falhou"; assert_eq 1 "$(grep -c sub=logout "$LOG")" "logout antes de reportar"
assert_eq 0 "$(grep -c 'sub=image' "$LOG")" "pull parcial: sem conferencia de sucesso"
jan; assert_rc 0 "rodar de novo (saida nova) e idempotente"; limpo "reexecucao"
reset; jan STUB_LOGOUT_FALHA=1; assert_rc 1 "logout falha = ERRO ALTO"; assert_contem "$RUN_OUT" 'ERRO ALTO' "mensagem alta"; assert_nao_contem "$RUN_OUT" 'ok: janela fechada' "S-F1-1: sem sucesso com logout falho"
assert_eq 0 "$(grep -c 'sub=image' "$LOG")" "logout falho: nada e conferido depois"; limpo "logout falho (a credencial foi apagada do mesmo jeito)"
for m in vazio outro trunc prefixo; do reset; jan STUB_INSPECT=$m; assert_rc 1 "C-F1-5: RepoDigests $m recusa"; assert_contem "$RUN_OUT" 'nao confere' "RepoDigests $m: mensagem"; done
reset; jan; assert_rc 0 "controle: RepoDigests com a linha exata (e uma outra) passa"

# ---- entradas e disco: nada e criado antes da hora ----
reset; mkdir "$SRV/saida/ja"
mapfile -t AMB < <(f1_ambiente); mapfile -t SEMTOK < <(f1_ambiente | grep -v "^INSTALADOR_TOKEN_ARQ="); mapfile -t SEMTESTE < <(f1_ambiente | grep -v "^INSTALADOR_TESTE=")
run env "${AMB[@]}" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/ja"; assert_rc 2 "saida existente recusa"; nada "saida existente"
run env "${AMB[@]}" "INSTALADOR_TOKEN_ARQ=$TMPT/nao-existe" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta c --saida "$SRV/saida/z1"; assert_rc 2 "gancho do token sem arquivo"; nada "sem arquivo de token"
for v in 'curto' 'com espaco aqui no meio do token 123' "$(printf 'a%.0s' $(seq 256))" "$(printf 'ab\001cd%.0s' $(seq 6))"; do
  printf '%s\n' "$v" >"$TMPT/tok.ruim"; chmod 600 "$TMPT/tok.ruim"
  run env "${AMB[@]}" "INSTALADOR_TOKEN_ARQ=$TMPT/tok.ruim" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta c --saida "$SRV/saida/z2"
  assert_rc 2 "token de formato invalido recusa"; assert_nao_contem "$RUN_OUT" "${v:0:12}" "token invalido: nada e ecoado"
done
printf '%s\n%s\n' "$SENTINELA_SEGREDO" "segunda-linha-do-arquivo-1234" >"$TMPT/tok.ruim"; run env "${AMB[@]}" "INSTALADOR_TOKEN_ARQ=$TMPT/tok.ruim" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta c --saida "$SRV/saida/z3"; assert_rc 2 "arquivo de token com 2 linhas recusa"
nada "tokens invalidos"; assert_sem_arquivo "$SRV/saida/z2" "token invalido: saida nao criada"; limpo "tokens invalidos"
mv "$ETC/trust.env" "$TMPT/trust.guardado"; jan; assert_rc 2 "sem ancora de confianca"; nada "sem ancora"; chmod 666 "$TMPT/trust.guardado"; cp "$TMPT/trust.guardado" "$ETC/trust.env"; jan; assert_rc 2 "ancora com modo 0666"; nada "ancora com modo errado"
chmod 644 "$ETC/trust.env"; chmod 755 "$SRV/home/.docker"; jan; assert_rc 2 "home/.docker 0755 recusa"; nada "home/.docker aberto"; chmod 700 "$SRV/home/.docker"
# ---- restos de janela anterior (C-F1-4 e C-F1-7) ----
printf '{"auths":{"ghcr.io":{"auth":"AAAA"}}}\n' >"$SRV/home/.docker/config.json"; jan; assert_rc 2 "config.json solto com credencial = resto"
assert_contem "$RUN_OUT" 'REVOGUE' "resto: manda revogar o token"; assert_nao_contem "$RUN_OUT" AAAA "resto: o conteudo nao e ecoado"; nada "resto (arquivo)"; assert_arquivo "$SRV/home/.docker/config.json" "o resto NAO e apagado pela janela"
rm -f "$SRV/home/.docker/config.json"; mkdir "$SRV/home/.docker/janela.ABC123"; jan; assert_rc 2 "diretorio de janela antigo = resto"; assert_contem "$RUN_OUT" 'REVOGUE' "resto (dir): manda revogar"; nada "resto (dir)"
assert_eq "janela.ABC123 " "$(so_dir "$SRV/home/.docker")" "so o resto fica (o diretorio proprio desta tentativa foi removido)"
rmdir "$SRV/home/.docker/janela.ABC123"
# config.json PADRAO do cliente (Vigia, LISTA BRANCA): so passa ausente ou igual a {} ou {"currentContext":"default"} (sem espacos nem quebras); o resto recusa ANTES do login
for c in '{"auths":{}}' '{"credsStore":"x"}' '{"credHelpers":{"ghcr.io":"x"}}' '{"proxies":{"default":{"httpProxy":"http://p"}}}' '{ }' '{"currentContext":"default" }' '{"currentContext":"outro"}' '{"x":1}' 'nao e json' '{"\u0061uths":{}}' '{}{}' ''; do
  printf '%s\n' "$c" >"$SRV/home/.docker/config.json"; jan; assert_rc 2 "config padrao fora da lista branca recusa: '${c:0:28}'"; nada "config padrao '${c:0:12}'"; rm -f "$SRV/home/.docker/config.json"
done
printf '{}\n{"auths":{"ghcr.io":{}}}\n' >"$SRV/home/.docker/config.json"; jan; assert_rc 2 "chave em OUTRA linha recusa (o arquivo nao e igual a {})"; nada "chave em outra linha"; rm -f "$SRV/home/.docker/config.json"
printf '{"auths"\n:{}}\n' >"$SRV/home/.docker/config.json"; jan; assert_rc 2 "chave partida em linhas recusa"; rm -f "$SRV/home/.docker/config.json"
mkdir "$SRV/home/.docker/config.json"; jan; assert_rc 2 "config.json que e diretorio recusa"; rmdir "$SRV/home/.docker/config.json"
printf '{}\n' >"$TMPT/vazio.json"; ln -s "$TMPT/vazio.json" "$SRV/home/.docker/config.json"; jan; assert_rc 2 "config.json que e link recusa"; rm -f "$SRV/home/.docker/config.json"
for c in '{}' '{"currentContext":"default"}'; do printf '%s\n' "$c" >"$SRV/home/.docker/config.json"; jan; assert_rc 0 "controle: config padrao $c passa"; rm -f "$SRV/home/.docker/config.json"; done
jan; assert_rc 0 "controle: config padrao ausente passa"
# ---- HOME tem de ser <srv>/home (C-F1P-1 da Balanca): o run do cosign le $HOME/.docker, a lista branca confere <srv>/home/.docker ----
mkdir -p "$TMPT/outro-home"; ln -s "$SRV/home" "$TMPT/link-home"
for h in "$TMPT/outro-home" "$TMPT" "/" "$TMPT/nao-existe" ""; do
  : >"$LOG"; jan "HOME=$h"; assert_rc 2 "HOME fora de <srv>/home recusa: '${h: -16}'"; assert_contem "$RUN_OUT" 'HOME' "mensagem cita o HOME"
  nada "HOME '${h: -12}'"; assert_eq "" "$(so_dir "$SRV/home/.docker")" "HOME errado: nenhuma janela aberta"
done
: >"$LOG"; mapfile -t amb < <(f1_ambiente | grep -v "^HOME="); run env -u HOME "${amb[@]}" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/s$((++NS))"; assert_rc 2 "HOME indefinido recusa"; nada "HOME indefinido"
: >"$LOG"; jan "HOME=$TMPT/link-home"; assert_rc 0 "controle: HOME que RESOLVE para <srv>/home (link) passa"
assert_eq 700 "$(stat -c %a "$SRV/saida/s$NS")" "a pasta de saida criada pela janela e 0700"
# ---- sem terminal e sem gancho: recusa (nunca le de pipe) ----
run env "${SEMTOK[@]}" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta c --saida "$SRV/saida/z9"; assert_rc 2 "sem terminal e sem gancho"; assert_contem "$RUN_OUT" 'terminal' "mensagem do terminal"
run env "${SEMTESTE[@]}" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta c --saida "$SRV/saida/z9"; assert_rc 2 "sem INSTALADOR_TESTE o gancho nao existe"
run env "${AMB[@]}" bash -c 'source "$1/lib/verify.sh"; source "$1/lib/janela.sh"; unset INSTALADOR_TESTE; janela_token_ler' _ "$CP"; assert_rc 2 "gancho do token IGNORADO fora do teste (cai no terminal e recusa)"; assert_contem "$RUN_OUT" 'terminal' "gancho ignorado: pede terminal"
run env "${AMB[@]}" bash -c 'source "$1/lib/verify.sh"; source "$1/lib/janela.sh"; set -x; janela_token_ler' _ "$CP"; assert_rc 2 "xtrace ligado recusa ANTES de ler (tambem pelo gancho)"
run env "${SEMTOK[@]}" SHELLOPTS=xtrace bash "$CP/install.sh" janela --tag v1.0.0; assert_rc 2 "xtrace herdado recusa"
if command -v script >/dev/null; then
  run env "${SEMTOK[@]}" bash -c '(sleep 1; printf "%s\n" "$1") | script -qec "bash -c \"source $2/lib/verify.sh; source $2/lib/janela.sh; janela_token_ler; echo RC=\\\$? \\\${#JAN_TOK}\"" /dev/null' _ "$SENTINELA_SEGREDO" "$CP"
  assert_contem "$(tr -d '\r' <<<"$RUN_OUT")" 'RC=0 26' "terminal real (script): le o token e valida"
fi
assert_eq 1 "$(grep -c '\[\[ \$EUID != 0 \]\]' "$CP/lib/janela.sh")" "S-F1-2: a janela recusa root por \$EUID (nao id -u)"; assert_eq 1 "$(grep -c '\[\[ \$EUID != 0 \]\]' "$CP/lib/entradas.sh")" "S-F1-2: entradas tambem"
resumo
