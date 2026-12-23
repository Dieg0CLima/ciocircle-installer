#!/usr/bin/env bash
# bin/verificar-release de ponta a ponta com chaves DESCARTAVEIS (git/ssh-keygen reais) e docker/cosign STUBS estritos.
# Chamada EXATA do cosign conferida (L-C-1), ordem de entrada (G-2), slots do hml (M-C-1), revogados (L-C-8) e verificado.env (G-3).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

CH="$TMPT/chaves"; chave_nova "$CH" k1; chave_nova "$CH" k2
signers_de "$CH/k1.pub" ciocircle-release >"$TMPT/sig1"
signers_de "$CH/k2.pub" ciocircle-release >"$TMPT/sig2"
FP1="$(fp_da_chave "$CH/k1")"
PUBSHA="$(sha256sum "$RAIZ/trust/cosign.pub" | cut -d' ' -f1)"
escreve_trust "$TMPT/trust.env" "$FP1" "$PUBSHA"
digests_ok >"$TMPT/dig"; : >"$TMPT/rev"
NS=exemplo-ns
CFG="$TMPT/dockercfg"; mkdir -p "$CFG"; chmod 700 "$CFG"

# vr REPO TAG [args extras...] : roda o verificar-release com os stubs no PATH; LOG limpo; saida em $SAIDA (0700, novo a cada chamada)
vr() {
  local repo=$1 tag=$2; shift 2
  LOG="$TMPT/stub.log"; : >"$LOG"
  SAIDA="$TMPT/saida.$((++CONT))"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
  run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$@" "$RAIZ/bin/verificar-release" \
    --repo "$repo" --tag "$tag" --perfil "${PERFIL:-hml}" --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
}
CONT=0

# ---- cenario feliz: repositorio com UMA tag ----
R1="$TMPT/r1"; repo_novo "$R1"; faz_tag "$R1" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
vr "$R1" v1.0.0
assert_rc 0 "release boa verifica"
mapfile -t CHAMADAS <"$LOG"
assert_eq 2 "${#CHAMADAS[@]}" "exatamente 2 chamadas ao docker (API e WEB_HML), nenhuma outra"
IMG='ghcr.io/sigstore/cosign/cosign@sha256:b03690aa52bfe94054187142fba24dc54137650682810633901767d8a3e15b31'
esperada_api="--context default run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64 --tmpfs /tmp -v $CFG:/root/.docker:ro -v */cosign.pub:/cosign.pub:ro $IMG verify --key /cosign.pub --insecure-ignore-tlog=true -a ambiente=release -a componente=api -a tag=v1.0.0 -a sha=$SHA_API ghcr.io/$NS/ciocircle-api@$D_API"
esperada_hml="--context default run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64 --tmpfs /tmp -v $CFG:/root/.docker:ro -v */cosign.pub:/cosign.pub:ro $IMG verify --key /cosign.pub --insecure-ignore-tlog=true -a ambiente=homologacao -a componente=web-hml -a tag=v1.0.0 -a sha=$SHA_WEB ghcr.io/$NS/ciocircle-web-hml@$D_HML"
# o padrao esperado leva um curinga (caminho temporario do cosign.pub): a comparacao por glob e proposital
# shellcheck disable=SC2053
confere() { [[ $1 == $2 ]]; }
afirma; confere "${CHAMADAS[0]}" "$esperada_api" || falha "chamada EXATA do slot API difere: ${CHAMADAS[0]}"
afirma; confere "${CHAMADAS[1]}" "$esperada_hml" || falha "chamada EXATA do slot WEB_HML difere: ${CHAMADAS[1]}"
assert_nao_contem "$(cat "$LOG")" "$D_WEB" "o digest do WEB_DIGEST (producao) NUNCA e verificado nem usado no perfil hml (M-C-1)"
assert_nao_contem "$(cat "$LOG")" 'docker pull' "sem pull"
assert_nao_contem "$(cat "$LOG")" 'login' "sem login"
assert_nao_contem "$(cat "$LOG")" 'cosign no host' "o cosign do host nunca e chamado"
assert_eq 2 "$(grep -c '^--context default run ' "$LOG")" "as 2 chamadas sao docker run"
# resultado verificado: 0600, conteudo fechado, o parser da fatia D o reaplica
assert_arquivo "$SAIDA/verificado.env" "verificado.env gravado"
assert_eq 600 "$(stat -c '%a' "$SAIDA/verificado.env")" "modo 0600"
assert_eq "$(printf 'TAG=v1.0.0\nAPI_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_HML_DIGEST=%s' "$SHA_API" "$D_API" "$SHA_WEB" "$D_HML")" "$(cat "$SAIDA/verificado.env")" "conteudo exato (sem aspas, nada alem do necessario)"
assert_eq "$(ls -A "$SAIDA")" verificado.env "so o verificado.env fica no diretorio (sem temporario)"
run bash -c 'source "$1/lib/verify.sh"; verificado_parse "$2" && echo "${VER[TAG]} ${VER[API_DIGEST]}"' _ "$RAIZ" "$SAIDA/verificado.env"
assert_rc 0 "verificado_parse aceita o arquivo"; assert_eq "v1.0.0 $D_API" "$RUN_OUT" "parser le tag e digest"
chmod 644 "$SAIDA/verificado.env"; run bash -c 'source "$1/lib/verify.sh"; verificado_parse "$2"' _ "$RAIZ" "$SAIDA/verificado.env"; assert_rc_diferente_de_zero "parser recusa modo diferente de 0600"

# ---- G-2: ordem de entrada; ensaio e entradas invalidas recusados ANTES de git/cosign/rede ----
mkdir -p "$TMPT/stubs-git"
printf '#!/usr/bin/env bash\necho "git: $*" >>"${STUB_LOG:?}"\nexit 97\n' >"$TMPT/stubs-git/git"; chmod 755 "$TMPT/stubs-git/git"
sem_efeito() { # TAG... : nenhuma chamada a git nem docker, rc != 0
  LOG="$TMPT/stub.log"; : >"$LOG"
  run env PATH="$TMPT/stubs-git:$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag "$1" --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$TMPT" --trust-env "$TMPT/trust.env"
  assert_rc_diferente_de_zero "tag '$1' recusada"
  assert_eq "" "$(cat "$LOG")" "tag '$1': nenhuma chamada a git/docker antes da regex"
}
sem_efeito v0.0.0-ensaio.1;      assert_contem "$RUN_OUT" 'ensaio' "mensagem propria do ensaio (mesmo com revogados vazio)"
sem_efeito v0.0.0-ensaio.2
sem_efeito v0.0.0-ensaio
sem_efeito v01.0.0
sem_efeito v1.0
sem_efeito 'v1.0.0-rc1'
sem_efeito $'v1.0.0\nfoo'
sem_efeito v1.0.0x
sem_efeito v1234567890.0.0
sem_efeito ''

# ---- M-C-1: slots do hml ----
novo_cenario() { # NOME TAG DIGESTS_ARQ REV_ARQ -> repositorio com a tag, REPO_C
  REPO_C="$TMPT/c-$1"; repo_novo "$REPO_C"; faz_tag "$REPO_C" "$2" "$CH/k1" "$TMPT/sig1" "$3" "$4"
}
printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_WEB" >"$TMPT/dig-sem-hml"
novo_cenario semhml v1.1.0 "$TMPT/dig-sem-hml" "$TMPT/rev"; vr "$REPO_C" v1.1.0
assert_rc_diferente_de_zero "WEB_HML_DIGEST ausente recusa"; assert_sem_arquivo "$SAIDA/verificado.env" "nada gravado"
printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_WEB" "$D_WEB" >"$TMPT/dig-igual"
novo_cenario igual v1.2.0 "$TMPT/dig-igual" "$TMPT/rev"; vr "$REPO_C" v1.2.0
assert_rc_diferente_de_zero "WEB_HML_DIGEST igual a WEB_DIGEST recusa"; assert_contem "$RUN_OUT" 'igual' "mensagem"
LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/saida.slot"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env" --slots API_DIGEST,WEB_DIGEST
assert_rc_diferente_de_zero "pedido que nomeia o slot WEB_DIGEST recusa"; assert_eq "" "$(cat "$LOG")" "sem nenhuma chamada"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env" --slots API_DIGEST
assert_rc_diferente_de_zero "lista de slots incompleta recusa"

# ---- falha de cosign em UM slot: nada gravado, diretorio limpo (G-3) ----
vr "$R1" v1.0.0 env STUB_FALHA=ciocircle-web-hml
assert_rc_diferente_de_zero "falha no 2o slot recusa"
assert_sem_arquivo "$SAIDA/verificado.env" "verificado.env NAO existe quando o ultimo slot falha"
assert_eq "" "$(ls -A "$SAIDA")" "diretorio de saida limpo"
vr "$R1" v1.0.0 env STUB_FALHA=ciocircle-api
assert_rc_diferente_de_zero "falha no 1o slot recusa"; assert_sem_arquivo "$SAIDA/verificado.env" "nada gravado"

# ---- link simbolico plantado: o resultado nao segue link (N-2) ----
LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/saida.link"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
echo VITIMA >"$TMPT/vitima"; ln -s "$TMPT/vitima" "$SAIDA/.verificado.tmp"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
assert_rc_diferente_de_zero "temporario plantado como link recusa"; assert_eq VITIMA "$(cat "$TMPT/vitima")" "o arquivo da vitima NAO foi tocado"
rm -f "$SAIDA/.verificado.tmp"; ln -s "$TMPT/vitima" "$SAIDA/verificado.env"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
assert_rc_diferente_de_zero "verificado.env plantado como link recusa (S-C-1)"
assert_eq VITIMA "$(cat "$TMPT/vitima")" "destino plantado como link: a vitima fica intacta"
# umask frouxa: o modo continua 0600
SAIDA="$TMPT/saida.umask"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"; LOG="$TMPT/stub.log"; : >"$LOG"
run iso bash -c 'umask 000; exec env PATH="$1/test/stubs:$PATH" STUB_LOG="$2" "$1/bin/verificar-release" --repo "$3" --tag v1.0.0 --perfil hml --namespace "$4" --docker-config "$5" --saida "$6" --trust-env "$7"' _ "$RAIZ" "$LOG" "$R1" "$NS" "$CFG" "$SAIDA" "$TMPT/trust.env"
assert_rc 0 "com umask 000 ainda verifica"; assert_eq 600 "$(stat -c '%a' "$SAIDA/verificado.env")" "0600 explicito mesmo com umask frouxa"
SAIDA="$TMPT/saida.modo"; mkdir -p "$SAIDA"; chmod 755 "$SAIDA"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
assert_rc_diferente_de_zero "diretorio de saida 0755 recusa"

# ---- revogados: digest listado recusa; UNIAO com a MAIOR tag verificada (L-C-8 A) ----
printf '# motivo\n%s\n' "$D_API" >"$TMPT/rev-api"
novo_cenario rev v1.3.0 "$TMPT/dig" "$TMPT/rev-api"; vr "$REPO_C" v1.3.0
assert_rc_diferente_de_zero "digest listado em revogados.txt da propria tag recusa"; assert_contem "$RUN_OUT" 'revogado' "mensagem"
repo_novo "$TMPT/c-uniao"; U="$TMPT/c-uniao"
faz_tag "$U" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$U" v1.1.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev-api"   # revogacao POSTERIOR, na maior tag
vr "$U" v1.0.0
assert_rc_diferente_de_zero "revogacao so na maior tag recusa a tag menor (UNIAO)"
repo_novo "$TMPT/c-invalida"; V="$TMPT/c-invalida"
faz_tag "$V" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$V" v1.1.0 "$CH/k2" "$TMPT/sig2" "$TMPT/dig" "$TMPT/rev-api"   # maior tag assinada por OUTRA chave: nao contribui
vr "$V" v1.0.0
assert_rc 0 "tag maior com assinatura de outra chave e ignorada (nao bloqueia)"; assert_contem "$RUN_OUT" "TAG-IGNORADA v1.1.0" "e RELATADA (linha fixa)"

# ---- o que vale e o OBJETO DA TAG: a arvore de trabalho alterada depois da tag nao muda nada (B-1) ----
R6="$TMPT/r6"; repo_novo "$R6"; faz_tag "$R6" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "sha256:$(printf '9%.0s' $(seq 64))" "$SHA_WEB" "$D_WEB" "$D_HML" >"$R6/releases/v1.0.0.digests"
vr "$R6" v1.0.0
assert_rc 0 "digests alterado na ARVORE depois da tag: a tag e que vale"
assert_contem "$(cat "$LOG")" "ciocircle-api@$D_API" "o digest usado e o da TAG, nao o da arvore"
printf '%s\n' "$D_API" >"$R6/releases/revogados.txt"
vr "$R6" v1.0.0
assert_rc 0 "revogados.txt alterado na ARVORE (nao commitado) nao revoga: so o da tag vale"

# ---- S-C-1: verificado.env ou residuo ANTERIOR na saida recusa (nao sobrescreve em silencio) ----
vr "$R1" v1.0.0; assert_rc 0 "controle: saida nova passa"
cp "$SAIDA/verificado.env" "$TMPT/anterior.env"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
assert_rc_diferente_de_zero "verificado.env anterior recusa"; assert_eq "$(cat "$TMPT/anterior.env")" "$(cat "$SAIDA/verificado.env")" "o anterior ficou intacto"
SAIDA="$TMPT/saida.res"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"; echo velho >"$SAIDA/.verificado.tmp"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env"
assert_rc_diferente_de_zero "residuo .verificado.tmp anterior recusa"; assert_eq velho "$(cat "$SAIDA/.verificado.tmp")" "residuo nao e tocado"

# ---- M-C-F1 / B-C-1: linha INVALIDA em revogados.txt recusa PELO caminho real (verificar-release), nunca lista truncada ----
D_OUTRO="sha256:$(printf '7%.0s' $(seq 64))"
printf '%s\nlatest\n%s\n' "$D_OUTRO" "$D_API" >"$TMPT/rev-ruim"      # valida, INVALIDA, depois o digest da API
printf '%s\n%s\n' "$D_OUTRO" "$D_API" >"$TMPT/rev-bom-api"
printf '%s\n' "$D_OUTRO" >"$TMPT/rev-bom"
novo_cenario ruim v1.4.0 "$TMPT/dig" "$TMPT/rev-ruim"; vr "$REPO_C" v1.4.0
assert_rc_diferente_de_zero "revogados.txt da tag PEDIDA com linha invalida ANTES do digest da API recusa"; assert_contem "$RUN_OUT" 'linha invalida' "mensagem"
novo_cenario bomapi v1.4.1 "$TMPT/dig" "$TMPT/rev-bom-api"; vr "$REPO_C" v1.4.1
assert_rc_diferente_de_zero "controle: tudo valido, API revogada, recusa pelo digest"; assert_contem "$RUN_OUT" 'revogado' "e pela revogacao"
novo_cenario bom v1.4.2 "$TMPT/dig" "$TMPT/rev-bom"; vr "$REPO_C" v1.4.2
assert_rc 0 "controle: revogados validos sem a API passa"
repo_novo "$TMPT/c-maior"; M="$TMPT/c-maior"
faz_tag "$M" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$M" v1.1.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev-ruim"   # MAIOR tag que verifica, com linha invalida
vr "$M" v1.0.0
assert_rc_diferente_de_zero "revogados.txt da MAIOR tag verificada com linha invalida recusa"
repo_novo "$TMPT/c-maior2"; M2="$TMPT/c-maior2"
faz_tag "$M2" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$M2" v1.1.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev-bom"
vr "$M2" v1.0.0; assert_rc 0 "controle: maior tag com revogados validos passa"
# revogados.txt AUSENTE na tag pedida recusa
repo_novo "$TMPT/c-aus"; AU="$TMPT/c-aus"; faz_tag "$AU" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" -
vr "$AU" v1.0.0; assert_rc_diferente_de_zero "revogados.txt ausente na tag pedida recusa"; assert_contem "$RUN_OUT" 'sem releases/revogados.txt' "mensagem"

# ---- trust.env NUNCA e gravado pelo verificar (decisao do Maestro): --gravar-trust (opcao REMOVIDA na E2) = rc 2 no INICIO (meio: "argumento desconhecido"; ultimo: "exige um valor"), com slot falho e com tudo ok ----
rm -f "$TMPT/t-fim.env"
printf '%s\n%s\n' "$FP1" "$PUBSHA" >"$TMPT/dig-trust"
# 1 caso de slot FALHO SEM a flag: a falha (antes do fim) continua exercitada; o stub do docker FOI chamado e nada e gravado
LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/saida.fim"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
run iso setsid -w env INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig-trust" PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" STUB_FALHA=ciocircle-web-hml "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/t-fim.env"
assert_rc_diferente_de_zero "slot falha SEM a flag"; assert_sem_arquivo "$TMPT/t-fim.env" "trust.env nunca gravado quando a verificacao falha"
assert_eq 1 "$([[ -s $LOG ]] && echo 1 || echo 0)" "slot falho sem a flag: o stub do docker FOI chamado (a falha e depois da recusa que nao houve)"
assert_sem_arquivo "$SAIDA/verificado.env" "slot falho: sem verificado.env"
# os casos COM a flag (falho/ok x meio/ultimo): rc 2, 0 chamadas ao stub, nenhum verificado.env, nenhum trust.env
for caso in falho ok falho-meio ok-meio; do
  LOG="$TMPT/stub.log"; : >"$LOG"; SAIDA="$TMPT/saida.fim.$caso"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
  if [[ $caso == falho* ]]; then FALHA=ciocircle-web-hml; else FALHA=''; fi
  if [[ $caso == *-meio ]]; then EXTRA=(--gravar-trust --slots 'API_DIGEST,WEB_HML_DIGEST'); else EXTRA=(--gravar-trust); fi
  run iso setsid -w env INSTALADOR_TESTE=1 TRUST_ENTRADA="$TMPT/dig-trust" PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" STUB_FALHA="$FALHA" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/t-fim.env" "${EXTRA[@]}"
  assert_rc 2 "--gravar-trust ($caso): rc 2"
  if [[ $caso == *-meio ]]; then assert_contem "$RUN_OUT" 'argumento desconhecido: --gravar-trust' "($caso) 'argumento desconhecido'"; else assert_contem "$RUN_OUT" 'a opcao --gravar-trust exige um valor' "($caso) 'exige um valor'"; fi
  assert_nao_contem "$RUN_OUT" "$FP1" "($caso) sem o fingerprint"; assert_nao_contem "$RUN_OUT" "$PUBSHA" "($caso) sem o sha256"
  assert_eq "" "$(cat "$LOG")" "($caso) 0 chamadas ao stub do docker"; assert_sem_arquivo "$SAIDA/verificado.env" "($caso) nenhum verificado.env"
  assert_sem_arquivo "$TMPT/t-fim.env" "($caso) nenhum trust.env"
done

# ---- TRUST_ENTRADA em PRODUCAO (sem INSTALADOR_TESTE=1) e ignorado pelo caminho real ----
rm -f "$TMPT/t-prod.env"; SAIDA="$TMPT/saida.prod"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"
run iso setsid -w env -u INSTALADOR_TESTE TRUST_ENTRADA="$TMPT/dig-trust" PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/t-prod.env"
assert_rc_diferente_de_zero "sem INSTALADOR_TESTE=1 o TRUST_ENTRADA do ambiente e ignorado (sem terminal recusa)"

# ---- D-1/M-D-1: TODA variavel DOCKER_* e limpa antes do docker (cada uma sozinha); o dir de leitura entra so pelo -v ----
for v in DOCKER_HOST DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH DOCKER_API_VERSION DOCKER_CONFIG DOCKER_FOO_BAR9; do
  vr "$R1" v1.0.0 "$v=valor-hostil"
  assert_rc 0 "com $v exportada a verificacao segue"
  assert_eq "" "$(cat "$LOG.docker-env")" "$v NAO chega ao docker"
done
vr "$R1" v1.0.0 DOCKER_HOST=a DOCKER_CONTEXT=b DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH=/x DOCKER_API_VERSION=1.0 DOCKER_CONFIG=/y
assert_eq "" "$(cat "$LOG.docker-env")" "as 6 DOCKER_* juntas: nenhuma chega ao docker"
assert_contem "$(cat "$LOG")" "-v $CFG:/root/.docker:ro" "o DOCKER_CONFIG de leitura vem SO pelo -v do --docker-config"
vr "$R1" v1.0.0 'DOCKER_A B=VALOR-SECRETO-X'
assert_rc_diferente_de_zero "DOCKER_* com nome estranho recusa"; assert_contem "$RUN_OUT" 'DOCKER_A' "Lupa L-D-2: a mensagem cita o NOME"; assert_nao_contem "$RUN_OUT" 'VALOR-SECRETO-X' "Lupa L-D-2: a mensagem NAO cita o valor"; assert_eq "" "$(cat "$LOG")" "nome estranho: nenhuma chamada ao docker"

# ---- N-1: resultado ou residuo anterior em --saida recusa JA NA ETAPA 1 (nenhuma chamada a git nem docker) ----
saida_suja() { # NOME COMANDO... : prepara a saida e roda com git/docker de mentira que gravam qualquer chamada
  local d="$TMPT/suja.$1"; shift; mkdir -p "$d"; chmod 700 "$d"; "$@" "$d"
  LOG="$TMPT/stub.log"; : >"$LOG"
  run env PATH="$TMPT/stubs-git:$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil hml --namespace "$NS" --docker-config "$CFG" --saida "$d" --trust-env "$TMPT/trust.env"
}
saida_suja a sh -c 'echo x >"$1/verificado.env"' _;           assert_rc_diferente_de_zero "verificado.env anterior";  assert_eq "" "$(cat "$LOG")" "etapa 1: sem git/docker (arquivo)"
saida_suja b sh -c 'ln -s /nada "$1/verificado.env"' _;       assert_rc_diferente_de_zero "verificado.env link";      assert_eq "" "$(cat "$LOG")" "etapa 1: sem git/docker (link)"
saida_suja c sh -c 'echo x >"$1/.verificado.tmp"' _;          assert_rc_diferente_de_zero "residuo .tmp";             assert_eq "" "$(cat "$LOG")" "etapa 1: sem git/docker (residuo)"
saida_suja d sh -c 'ln -s /nada "$1/.verificado.tmp"' _;      assert_rc_diferente_de_zero "residuo .tmp link";        assert_eq "" "$(cat "$LOG")" "etapa 1: sem git/docker (residuo link)"
# a defesa do passo 6 continua (teste unitario do gravador, sem passar pela etapa 1)
for caso in arq link tmp tmplink; do
  d="$TMPT/g.$caso"; mkdir -p "$d"; chmod 700 "$d"
  case $caso in arq) echo x >"$d/verificado.env" ;; link) ln -s /nada "$d/verificado.env" ;; tmp) echo x >"$d/.verificado.tmp" ;; tmplink) ln -s /nada "$d/.verificado.tmp" ;; esac
  run bash -c 'source "$1/lib/verify.sh"; verificado_gravar "$2" TAG=v1.0.0' _ "$RAIZ" "$d"
  assert_rc_diferente_de_zero "verificado_gravar recusa o caso $caso"
done
d="$TMPT/g.modo"; mkdir -p "$d"; chmod 755 "$d"; run bash -c 'source "$1/lib/verify.sh"; verificado_gravar "$2" TAG=v1.0.0' _ "$RAIZ" "$d"; assert_rc_diferente_de_zero "verificado_gravar recusa diretorio 0755"
d="$TMPT/g.ok"; mkdir -p "$d"; chmod 700 "$d"; run bash -c 'source "$1/lib/verify.sh"; verificado_gravar "$2" TAG=v1.0.0' _ "$RAIZ" "$d"; assert_rc 0 "verificado_gravar grava em diretorio novo 0700"

# ---- DOCKER_CONFIG de leitura: so diretorio 0700 do usuario, nao link ----
chmod 755 "$CFG"; vr "$R1" v1.0.0; assert_rc_diferente_de_zero "DOCKER_CONFIG 0755 recusa"; assert_eq "" "$(cat "$LOG")" "sem chamadas"; chmod 700 "$CFG"
ln -s "$CFG" "$TMPT/cfg-link"; CFG_ORIG=$CFG; CFG="$TMPT/cfg-link"; vr "$R1" v1.0.0; assert_rc_diferente_de_zero "DOCKER_CONFIG link recusa"; CFG=$CFG_ORIG

# ---- D-2: perfil lista fechada; prod le o slot web SO de WEB_DIGEST ----
for pf in dev HML '' 'hml;ls' 'prod ' stage; do
  LOG="$TMPT/stub.log"; : >"$LOG"; run env PATH="$TMPT/stubs-git:$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil "$pf" --namespace "$NS" --docker-config "$CFG" --saida "$TMPT" --trust-env "$TMPT/trust.env"
  assert_rc_diferente_de_zero "perfil '${pf:0:6}' recusa"; assert_eq "" "$(cat "$LOG")" "perfil invalido: nenhuma chamada a git/docker"
done
PERFIL=prod vr "$R1" v1.0.0
assert_rc 0 "perfil prod verifica"
mapfile -t CH_PROD <"$LOG"
assert_eq 2 "${#CH_PROD[@]}" "prod: 2 chamadas"
assert_contem "${CH_PROD[1]}" "-a ambiente=release -a componente=web -a tag=v1.0.0 -a sha=$SHA_WEB ghcr.io/$NS/ciocircle-web@$D_WEB" "prod: o slot web e o de producao (WEB_DIGEST)"
assert_nao_contem "$(cat "$LOG")" "$D_HML" "prod: WEB_HML_DIGEST NUNCA e verificado"
assert_eq "$(printf 'TAG=v1.0.0\nAPI_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s' "$SHA_API" "$D_API" "$SHA_WEB" "$D_WEB")" "$(cat "$SAIDA/verificado.env")" "prod: verificado.env com WEB_DIGEST e sem WEB_HML_DIGEST"
SAIDA="$TMPT/saida.prodslot"; mkdir -p "$SAIDA"; chmod 700 "$SAIDA"; LOG="$TMPT/stub.log"; : >"$LOG"
run iso env PATH="$RAIZ/test/stubs:$PATH" STUB_LOG="$LOG" "$RAIZ/bin/verificar-release" --repo "$R1" --tag v1.0.0 --perfil prod --namespace "$NS" --docker-config "$CFG" --saida "$SAIDA" --trust-env "$TMPT/trust.env" --slots API_DIGEST,WEB_HML_DIGEST
assert_rc_diferente_de_zero "prod com pedido do slot WEB_HML_DIGEST recusa"; assert_eq "" "$(cat "$LOG")" "sem chamadas"
printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_HML" >"$TMPT/dig-sem-web"
novo_cenario semweb v1.5.0 "$TMPT/dig-sem-web" "$TMPT/rev"; PERFIL=prod vr "$REPO_C" v1.5.0; assert_rc_diferente_de_zero "prod sem WEB_DIGEST recusa"
printf 'API_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_DIGEST=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_WEB" "$D_WEB" >"$TMPT/dig-igual2"
novo_cenario igual2 v1.6.0 "$TMPT/dig-igual2" "$TMPT/rev"; PERFIL=prod vr "$REPO_C" v1.6.0; assert_rc_diferente_de_zero "prod com WEB_DIGEST igual a WEB_HML_DIGEST recusa"
printf '%s\n' "$D_WEB" >"$TMPT/rev-web"; novo_cenario revweb v1.7.0 "$TMPT/dig" "$TMPT/rev-web"
PERFIL=prod vr "$REPO_C" v1.7.0; assert_rc_diferente_de_zero "prod: WEB_DIGEST revogado recusa"
vr "$REPO_C" v1.7.0; assert_rc 0 "hml: o mesmo revogado de WEB_DIGEST NAO afeta o perfil hml (slot proprio)"

# ---- L-1b: TAG-IGNORADA so com o NOME validado pela regex de release ----
repo_novo "$TMPT/c-host"; HO="$TMPT/c-host"
faz_tag "$HO" v1.0.0 "$CH/k1" "$TMPT/sig1" "$TMPT/dig" "$TMPT/rev"
faz_tag "$HO" v1.1.0 "$CH/k2" "$TMPT/sig2" "$TMPT/dig" "$TMPT/rev"
iso git -C "$HO" tag 'v1.2.0-$(id)' 2>/dev/null; iso git -C "$HO" tag 'v9.9.9;ls' 2>/dev/null; iso git -C "$HO" tag v0.0.0-ensaio.7
vr "$HO" v1.0.0; assert_rc 0 "controle com tags hostis e de ensaio presentes"
assert_contem "$RUN_OUT" "aviso: TAG-IGNORADA v1.1.0" "a tag ignorada valida e nomeada"
assert_nao_contem "$RUN_OUT" 'ensaio' "tag de ensaio nao aparece"; assert_nao_contem "$RUN_OUT" '$(id)' "tag hostil nao aparece"; assert_nao_contem "$RUN_OUT" 'v9.9.9' "tag hostil nao aparece (2)"
assert_eq 1 "$(grep -c 'TAG-IGNORADA' <<<"$RUN_OUT")" "1 linha por tag ignorada"

# o nome impresso em TAG-IGNORADA e validado AQUI tambem (mesmo se a lista de tags viesse hostil): tags_de_release substituida
run bash -c 'source "$1/lib/verify.sh"; tags_de_release() { printf "%s\n" "0 0 0 v1.0.0;rm -rf x" "0 0 0 \$(id)" "0 0 0 v7.7.7"; }; revogados_efetivos "$2" v1.0.0 SHA256:x' _ "$RAIZ" "$R1"
assert_contem "$RUN_OUT" 'TAG-IGNORADA v7.7.7' "tag valida e nomeada"
assert_nao_contem "$RUN_OUT" 'rm -rf' "tag hostil nao e impressa (1)"; assert_nao_contem "$RUN_OUT" '$(id)' "tag hostil nao e impressa (2)"

resumo
