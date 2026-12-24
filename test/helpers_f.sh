# shellcheck shell=bash
# Fixture da fatia F1 (entradas e janela): servidor de mentira em mktemp (srv, etc), copia da arvore com o nucleo (bin/verificar-release) SUBSTITUIDO
# por um stub e docker estrito de test/stubs-f/. O token do teste vive so num arquivo (gancho de arquivo) e e comparado pelo stub; nunca em variavel de ambiente.
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

f1_monta() {
  CP="$TMPT/copia"; cp -a "$RAIZ" "$CP"; rm -rf -- "$CP/.git"
  SRV="$TMPT/srv"; ETC="$TMPT/etc"; mkdir -p "$SRV/home/.docker" "$SRV/saida" "$ETC"; chmod 700 "$SRV/home/.docker"; chmod 750 "$SRV/saida"
  printf 'TRUST_SIGNER_FP=SHA256:%s\nTRUST_COSIGN_PUB_SHA256=%s\n' "$(printf 'A%.0s' $(seq 43))" "$(printf 'a%.0s' $(seq 64))" >"$ETC/trust.env"; chmod 644 "$ETC/trust.env"
  TOK="$TMPT/token"; printf '%s\n' "$SENTINELA_SEGREDO" >"$TOK"; chmod 600 "$TOK"
  LOG="$TMPT/stub.log"; : >"$LOG"
  cat >"$CP/bin/verificar-release" <<STUB
#!/usr/bin/env bash
args=("\$@"); for ((i=0;i<\${#args[@]};i++)); do [[ \${args[i]} == --saida ]] && S=\${args[i+1]}; [[ \${args[i]} == --docker-config ]] && C=\${args[i+1]}; done
printf 'verificar cfg=%s\n' "\$C" >>"\${STUB_LOG:?}"
for v in INSTALADOR_TESTE INSTALADOR_TOKEN_ARQ TRUST_ENTRADA; do [[ -z "\${!v+x}" ]] || echo "verificar-recebeu \$v" >>"\$STUB_LOG"; done
[[ -f \$C/config.json ]] || { echo 'sem credencial' >&2; exit 5; }
[[ -z \${STUB_VER_PAUSA-} ]] || { : >"\${STUB_PRONTO:?}"; /usr/bin/sleep 12; }
[[ \${STUB_VER_RC:-0} == 0 ]] || exit "\$STUB_VER_RC"
AQUI="\$(cd "\$(dirname "\$0")/.." && pwd)"; source "\$AQUI/lib/verify.sh"   # a credencial chega ao cosign pelo MESMO verify_slot real
verify_slot API_DIGEST "$D_API" "$SHA_API" v1.0.0 /nada/cosign.pub "\$C" exemplo-ns || exit 6
verify_slot WEB_HML_DIGEST "$D_HML" "$SHA_WEB" v1.0.0 /nada/cosign.pub "\$C" exemplo-ns || exit 6
printf 'TAG=v1.0.0\nAPI_SHA=%s\nAPI_DIGEST=%s\nWEB_SHA=%s\nWEB_HML_DIGEST=%s\n' "$SHA_API" "$D_API" "$SHA_WEB" "$D_HML" >"\$S/verificado.env"; chmod 600 "\$S/verificado.env"
STUB
  chmod 755 "$CP/bin/verificar-release"
  STUBS="$CP/test/stubs-f"; NS=0
}
# f1_ambiente : o ambiente de TESTE da janela (gancho de arquivo para o token; prefixos do servidor de mentira)
f1_ambiente() { printf '%s\n' "HOME=$SRV/home" "PATH=$STUBS:$PATH" "STUB_LOG=$LOG" "STUB_TOKEN_ARQ=$TOK" INSTALADOR_TESTE=1 DOCKER_HOST=tcp://127.0.0.1:9 DOCKER_CONFIG=/nada COMPOSE_PROJECT_NAME=nada "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_TOKEN_ARQ=$TOK"; }
# jan VAR=VALOR... : roda install.sh janela (saida nova a cada chamada); o resultado fica em RUN_OUT/RUN_RC
jan() { local -a amb; mapfile -t amb < <(f1_ambiente); run env "${amb[@]}" "$@" bash "$CP/install.sh" janela --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/s$((++NS))"; }
# so_dir DIR : lista (so nomes) o que ha dentro de DIR, incluindo ocultos
so_dir() { (shopt -s nullglob dotglob; local f; for f in "$1"/*; do printf '%s ' "${f##*/}"; done); }
