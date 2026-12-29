# shellcheck shell=bash
# CERTIFICADO (D188 §4.3, fatia A2b): emissao por certbot standalone na 80 ANTES do proxy, primeiro --dry-run, conta sem e-mail (dita em voz alta), ajuste de grupo/modos
# SEM privilegio (chgrp 101 do nginx sem privilegio) num contêiner do certbot com o volume, e RENOVACAO por webroot com --deploy-hook que reaplica os modos em tudo o que
# archive/ ganhou. Roda como o usuario da aplicacao (grupo docker); NUNCA monta docker.sock no certbot (I-2). `--acme-teste` (AT-1..AT-7 da Vigia): URL SO literal neste arquivo,
# modo desconhecido ou sem valor = recusa, recusa prod/perfil ausente ANTES de qualquer efeito, CA do Pebble SO por arquivo montado no certbot (nunca no repositorio de confianca
# do host nem no Rails/web), estado grava ACME=teste + modo, Pebble por digest em 127.0.0.1:14000 (15000 nao publicada, validacao NAO forcada), removido ao fim.
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Imagens por DIGEST (nunca tag sozinha). certbot = o mesmo do compose da homologacao; Pebble = indice multi-arquitetura da v2.10.3 (release de 11/11/2026, carencia de 7 dias
# cumprida, repositorio oficial letsencrypt no GHCR; digest fixado pelo Maestro em 28/12/2026 por consulta de manifesto, a Vigia confere no patch).
CERT_CERTBOT_IMG='certbot/certbot:v5.10.0@sha256:c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d'
CERT_PEBBLE_IMG='ghcr.io/letsencrypt/pebble:2.10.3@sha256:0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef'
CERT_VOL_LE=ciocircle-hml_letsencrypt
CERT_VOL_WEB=ciocircle-hml_acme_webroot
CERT_NOME=hub
CERT_PROXY=ciocircle-hml-proxy-1
CERT_PEBBLE_NOME=ciocircle-pebble-ensaio
CERT_ESTADO=/srv/ciocircle/acme.estado
CERT_PEBBLE_CA=/srv/ciocircle/pebble/pebble-ca.pem

# AT-1: UMA URL literal por modo, aqui e so aqui. Nada de variavel, argumento ou arquivo escolhe a URL.
cert_url() { # MODO : imprime a URL literal; modo desconhecido ou vazio = 1
  case ${1-} in
    pebble) printf '%s' 'https://127.0.0.1:14000/dir' ;;
    staging) printf '%s' 'https://acme-staging-v02.api.letsencrypt.org/directory' ;;
    *) return 1 ;;
  esac
}

# ajuste de grupo e modos: uma STRING (vai para `sh -c` dentro do certbot), valida para a emissao e para o --deploy-hook. LE sobe de /etc/letsencrypt so em teste.
# 750 nos diretorios e 640 em TODA chave (inclusive as que a renovacao acabou de criar em archive/); grupo 101 = nginx sem privilegio.
cert_script_modos() {
  cat <<'SH'
set -e
LE="${LE:-/etc/letsencrypt}"
cd "$LE"
chgrp 101 live archive "live/hub" "archive/hub"
chmod 750 live archive "live/hub" "archive/hub"
for k in archive/hub/privkey*.pem; do [ -e "$k" ] || continue; chgrp 101 "$k"; chmod 640 "$k"; done
SH
}

cert_aviso_sem_email() {
  printf '%s\n' 'AVISO: a conta do Lets Encrypt e criada SEM e-mail (--register-unsafely-without-email): voce NAO recebe aviso de vencimento nem de revogacao; o instalador (controles) avisa quando faltarem 20 dias ou menos.'
}

# cert_parse ARGS... : preenche CERT_HOST, CERT_PERFIL, CERT_PERFIL_EXPLICITO, CERT_MODO, CERT_STAGING_OK. Recusa o que nao conhece. Nunca imprime valor alem do que o operador digitou aqui.
cert_parse() {
  CERT_HOST=; CERT_PERFIL=hml; CERT_PERFIL_EXPLICITO=0; CERT_MODO=; CERT_MODO_DADO=0; CERT_STAGING_OK=
  while (($#)); do
    case $1 in
      --host) [[ $# -ge 2 ]] || { erro '--host exige um valor'; return 2; }; CERT_HOST=$2; shift 2 ;;
      --perfil) [[ $# -ge 2 ]] || { erro '--perfil exige um valor'; return 2; }; CERT_PERFIL=$2; CERT_PERFIL_EXPLICITO=1; shift 2 ;;
      --acme-teste=*) CERT_MODO=${1#--acme-teste=}; CERT_MODO_DADO=1; shift ;;
      --acme-teste) erro '--acme-teste exige um modo: --acme-teste=pebble ou --acme-teste=staging'; return 2 ;;
      --staging-ok-nome) [[ $# -ge 2 ]] || { erro '--staging-ok-nome exige o nome do host'; return 2; }; CERT_STAGING_OK=$2; shift 2 ;;
      *) erro "argumento desconhecido: $1"; return 2 ;;
    esac
  done
  [[ $CERT_HOST =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$ && ${#CERT_HOST} -le 253 ]] || { erro '--host ausente ou invalido (nome DNS em minusculas, com ponto)'; return 2; }
  [[ $CERT_PERFIL == hml || $CERT_PERFIL == prod ]] || { erro 'perfil invalido (use hml ou prod)'; return 2; }
  return 0
}

# AT-1/AT-2/AT-6, ANTES de qualquer efeito (nenhum docker, dig, escrita ou rede): so decide.
cert_decidir_modo() {
  if [[ $CERT_MODO_DADO != 1 ]]; then
    # execucao normal; --staging-ok-nome sem modo nao faz sentido
    [[ -z $CERT_STAGING_OK ]] || { erro '--staging-ok-nome so vale com --acme-teste=staging'; return 2; }
    return 0
  fi
  cert_url "$CERT_MODO" >/dev/null || { erro "modo de --acme-teste desconhecido (use pebble ou staging)"; return 2; }
  # AT-2: perfil AUSENTE tambem recusa (nada de padrao): o operador diz --perfil hml
  if [[ $CERT_PERFIL_EXPLICITO != 1 || $CERT_PERFIL != hml ]]; then erro '--acme-teste so existe com --perfil hml dito explicitamente (nunca em prod, nunca por padrao): recusado antes de qualquer efeito'; return 2; fi
  if [[ $CERT_MODO == staging ]]; then
    # AT-6: o staging sai para a internet e publica o NOME do host em logs de transparencia do certificado: confirmacao explicita do nome
    [[ $CERT_STAGING_OK == "$CERT_HOST" ]] || { erro "staging publica o nome do host em logs de transparencia: confirme com --staging-ok-nome $CERT_HOST (so com o OK do PO ao nome)"; return 2; }
  elif [[ -n $CERT_STAGING_OK ]]; then
    erro '--staging-ok-nome so vale com --acme-teste=staging'; return 2
  fi
  return 0
}

cert_caminhos() { # ganchos de TESTE so com INSTALADOR_TESTE=1 e uid real != 0 (cada um na mesma linha da guarda); mudam so CAMINHOS, nunca a URL
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_CERT_ESTADO-} ]] && CERT_ESTADO=$INSTALADOR_CERT_ESTADO
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_CERT_PEBBLE_CA-} ]] && CERT_PEBBLE_CA=$INSTALADOR_CERT_PEBBLE_CA
  return 0
}

cert_docker() { docker "$@"; }

# DNS (so verifica; a regra de IPv6 e do PO): todo A do host tem de ser um IPv4 global desta maquina; nenhum AAAA.
cert_dns() {
  local a ips x ok
  a="$(dig +short A "$CERT_HOST" 2>/dev/null | grep -E '^[0-9]+(\.[0-9]+){3}$')" || a=
  [[ -n $a ]] || { erro "o DNS de $CERT_HOST nao devolve nenhum A: corrija o DNS antes (o instalador so verifica)"; return 1; }
  ips="$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1)"
  while IFS= read -r x; do
    ok=1; grep -qxF -- "$x" <<<"$ips" || ok=0
    (( ok )) || { erro "o A de $CERT_HOST ($x) nao e um IPv4 desta maquina"; return 1; }
  done <<<"$a"
  if [[ -n "$(dig +short AAAA "$CERT_HOST" 2>/dev/null)" ]]; then erro "o host tem registro AAAA: sem regra de IPv6 no firewall o desafio pode ir por IPv6; remova o AAAA ou crie a regra (decisao do PO)"; return 1; fi
}

cert_porta80_livre() {
  if [[ -n "$(ss -ltnH 'sport = :80' 2>/dev/null)" ]]; then erro 'a porta 80 esta ocupada: a emissao standalone precisa dela livre (pare o que a usa)'; return 1; fi
}

# certbot em contêiner efemero. Sem docker.sock, sem privilegio, sem capacidade extra alem de abrir a 80. $@ = argumentos extras do docker run ANTES da imagem (rede, volumes).
cert_run_certbot() { # ARGS_DOCKER -- ARGS_CERTBOT
  local -a dk=() cb=()
  while (($#)) && [[ $1 != -- ]]; do dk+=("$1"); shift; done
  shift
  cb=("$@")
  cert_docker run --rm --cap-drop ALL --cap-add NET_BIND_SERVICE --security-opt no-new-privileges:true "${dk[@]}" -v "$CERT_VOL_LE:/etc/letsencrypt" "$CERT_CERTBOT_IMG" "${cb[@]}"
}

cert_estado_gravar() { # normal|teste MODO
  local tmp
  tmp="$(umask 022; mktemp "$(dirname -- "$CERT_ESTADO")/.acme.XXXXXX")" || { erro 'nao consegui gravar o estado do ACME'; return 1; }
  if [[ $1 == teste ]]; then printf 'ACME=teste\nACME_MODO=%s\nACME_HOST=%s\n' "$2" "$CERT_HOST" >"$tmp"; else printf 'ACME=normal\nACME_HOST=%s\n' "$CERT_HOST" >"$tmp"; fi
  # shellcheck disable=SC2015  # a || cobre a falha de qualquer um dos dois
  chmod 644 "$tmp" && mv -T -- "$tmp" "$CERT_ESTADO" || { rm -f -- "$tmp"; erro 'nao consegui gravar o estado do ACME'; return 1; }
}
cert_estado_ler() { # imprime ACME= do estado ou "ausente"
  [[ -f $CERT_ESTADO && ! -L $CERT_ESTADO ]] || { printf ausente; return 0; }
  awk -F= '$1=="ACME" {print $2; f=1} END {if (!f) print "ausente"}' "$CERT_ESTADO"
}
# AT-4: em prod o `controles` FALHA se o estado diz ACME=teste (funcao pura para a fatia E usar)
cert_teste_em_prod() { # PERFIL : 0 = PROBLEMA (perfil prod com certificado de teste)
  cert_caminhos
  [[ ${1-} == prod && "$(cert_estado_ler)" == teste ]]
}

cert_pebble_subir() {
  local cfg
  cfg="$(mktemp -d)" || return 1
  # httpPort 80 (o padrao do Pebble e 5002) e a validacao REAL: PEBBLE_VA_ALWAYS_VALID nunca e passado (AT-5)
  printf '%s\n' '{"pebble":{"listenAddress":"0.0.0.0:14000","managementListenAddress":"0.0.0.0:15000","certificate":"test/certs/localhost/cert.pem","privateKey":"test/certs/localhost/key.pem","httpPort":80,"tlsPort":443,"ocspResponderURL":"","externalAccountBindingRequired":false}}' >"$cfg/pebble-config.json"
  # A2 v1.4 (achado do ensaio na VM): o instalador roda com umask 077 e o Pebble (--cap-drop ALL, sem DAC_OVERRIDE) nao le um arquivo 0600 de outro uid: 'permission denied' e o Pebble morre. A config nao tem segredo.
  chmod 644 "$cfg/pebble-config.json" || { rm -rf -- "$cfg"; return 1; }
  cert_docker rm -f "$CERT_PEBBLE_NOME" >/dev/null 2>&1 || true
  # 14000 SO em 127.0.0.1; 15000 (gerencia) NAO publicada; o nome do host aponta para esta maquina dentro do Pebble
  cert_docker run -d --name "$CERT_PEBBLE_NOME" --cap-drop ALL --security-opt no-new-privileges:true -p 127.0.0.1:14000:14000 \
    --add-host "$CERT_HOST:$CERT_IP_LOCAL" -v "$cfg/pebble-config.json:/test/config/pebble-config.json:ro" "$CERT_PEBBLE_IMG" -config /test/config/pebble-config.json >/dev/null || { rm -rf -- "$cfg"; return 1; }
  rm -rf -- "$cfg"
  CERT_PEBBLE_SUBIU=1
  # A2 v1.3 (achado do ensaio na VM): o Pebble leva ~1 s a abrir a 14000 e o certbot sobe antes (conexao recusada). Espera SO em 127.0.0.1:14000, no maximo 30 x 0,5 s; sem prontidao = falha fechada e o Pebble sai.
  cert_pebble_aguardar || { cert_pebble_remover; erro 'o Pebble nao respondeu em 127.0.0.1:14000 (30 tentativas, cerca de 15 s de espera): nada foi emitido'; return 1; }
}
# prontidao: so uma conexao TCP em 127.0.0.1:14000, feita por um conteiner efemero da propria imagem do certbot; nada e lido nem enviado (sem ferramenta nova no host)
cert_pebble_aguardar() {
  local i
  for ((i = 0; i < 30; i++)); do
    cert_docker run --rm --network host --cap-drop ALL --security-opt no-new-privileges:true --entrypoint python3 "$CERT_CERTBOT_IMG" -c 'import socket; socket.create_connection(("127.0.0.1", 14000), 2).close()' >/dev/null 2>&1 && return 0
    sleep 0.5
  done
  return 1
}
cert_pebble_remover() { if [[ ${CERT_PEBBLE_SUBIU-} == 1 ]]; then cert_docker rm -f "$CERT_PEBBLE_NOME" >/dev/null 2>&1 || true; CERT_PEBBLE_SUBIU=0; fi; }

# cert_emitir ARGS... : subcomando `certificado emitir`
cert_emitir() {
  local url='' modo_est=normal forcar=0 own mod
  local -a extra=() srv=()
  cert_parse "$@" || return $?
  cert_decidir_modo || return $?        # AT-1/2/6: antes de qualquer efeito
  cert_caminhos
  [[ -z $CERT_MODO ]] || url="$(cert_url "$CERT_MODO")"
  cert_aviso_sem_email
  cert_dns || return 1
  CERT_IP_LOCAL="$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1)"
  cert_porta80_livre || return 1
  if [[ -n $url ]]; then
    srv=(--server "$url")
    aviso "CERTIFICADO DE TESTE (modo $CERT_MODO): NAO vale para producao; o estado grava ACME=teste"
    if [[ $CERT_MODO == pebble ]]; then
      # AT-3: a CA do Pebble entra SO como arquivo montado NO CONTEINER do certbot (REQUESTS_CA_BUNDLE); nunca no repositorio de confianca do host
      [[ -f $CERT_PEBBLE_CA && ! -L $CERT_PEBBLE_CA ]] || { erro "a CA do Pebble nao esta no caminho fixo ($CERT_PEBBLE_CA)"; return 1; }
      # O-2 (Vigia): dono = quem executa (ou root) e nao gravavel por grupo/outros
      own="$(stat -c %u -- "$CERT_PEBBLE_CA" 2>/dev/null)"; mod="$(stat -c %a -- "$CERT_PEBBLE_CA" 2>/dev/null)"
      if ! { [[ $own == "$(id -u)" || $own == 0 ]] && [[ $mod =~ ^[0-7]*[0-7][0145][0145]$ ]]; }; then erro "a CA do Pebble tem dono ou modo inseguro ($CERT_PEBBLE_CA): o dono tem de ser quem executa (ou root) e ninguem mais pode gravar"; return 1; fi
      extra=(--network host -v "$CERT_PEBBLE_CA:/pebble-ca.pem:ro" -e REQUESTS_CA_BUNDLE=/pebble-ca.pem)
      trap cert_pebble_remover EXIT
      cert_pebble_subir || { erro 'nao consegui subir o Pebble'; return 1; }
    else
      extra=(-p 80:80)
    fi
    modo_est=teste
  else
    extra=(-p 80:80)
    # AT-4: um certificado de TESTE anterior e SUBSTITUIDO por uma emissao normal (force-renewal)
    [[ "$(cert_estado_ler)" != teste ]] || { aviso 'havia certificado de TESTE: a emissao normal o substitui (--force-renewal)'; forcar=1; }
  fi
  local -a comum=(certonly --standalone --non-interactive --agree-tos --register-unsafely-without-email --cert-name "$CERT_NOME" -d "$CERT_HOST" "${srv[@]}")
  # primeiro --dry-run (nada e emitido se falhar)
  cert_run_certbot "${extra[@]}" -- "${comum[@]}" --dry-run || { cert_pebble_remover; erro 'o --dry-run falhou: nada foi emitido (confira DNS, porta 80 e firewall)'; return 1; }
  if (( forcar )); then comum+=(--force-renewal); fi
  cert_run_certbot "${extra[@]}" -- "${comum[@]}" || { cert_pebble_remover; erro 'a emissao falhou'; return 1; }
  cert_pebble_remover
  # ajuste SEM privilegio: o nginx (gid 101) precisa ler; verificacao dos modos sem ler a chave (stat no conteiner)
  cert_docker run --rm --cap-drop ALL --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" --entrypoint /bin/sh "$CERT_CERTBOT_IMG" -c "$(cert_script_modos)" || { erro 'falhou o ajuste de grupo/modos do certificado'; return 1; }
  cert_estado_gravar "$modo_est" "${CERT_MODO:-}" || return 1
  printf 'certificado emitido para %s (estado ACME=%s)\n' "$CERT_HOST" "$modo_est"
}

# cert_fp_live : sha256 do conteudo de TODOS os live/*/fullchain.pem do volume (leitura apenas, sem rede). A1 da Ancora (A2 v1.1): a renovacao NAO depende da saida do certbot
# (o deploy-hook sai pelo logger, nao pelo stdout): o host compara a impressao ANTES e DEPOIS do renew e so recarrega se mudou.
cert_fp_live() {
  local fp
  # shellcheck disable=SC2016  # o script do sh -c e de proposito literal (roda DENTRO do conteiner)
  fp="$(cert_docker run --rm --network none --entrypoint sh --cap-drop ALL --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt:ro" \
    "$CERT_CERTBOT_IMG" -c 'c=$(cat /etc/letsencrypt/live/*/fullchain.pem) || exit 1; printf %s "$c" | sha256sum')" || return 1
  fp=${fp%% *}
  [[ $fp =~ ^[0-9a-f]{64}$ ]] || return 1
  printf '%s' "$fp"
}

# cert_renovar : renovacao por WEBROOT (o proxy ocupa a 80). O --deploy-hook reaplica grupo/modos em TUDO o que archive/ ganhou; depois do renew o host compara a impressao do
# certificado (antes x depois) e, SO se mudou, faz nginx -t e, se passar, reload. Nada renovou = nao recarrega. Sem docker.sock no certbot.
# A2 v1.5 (achado do ensaio na VM): o certbot VALIDA o hook como COMANDO (a 1a palavra tem de existir no PATH): o script puro comecava por `set` e dava 'Unable to find deploy-hook command'; por isso vai embrulhado em sh -c '...' (o script nao tem aspa simples).
cert_renovar() {
  local antes depois
  [[ $# -eq 0 ]] || { erro 'certificado renovar nao tem argumentos'; return 2; }
  cert_caminhos
  antes="$(cert_fp_live)" || { erro 'nao consegui ler o certificado atual (volume do certbot): nada foi renovado'; return 1; }
  cert_docker run --rm --cap-drop ALL --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" -v "$CERT_VOL_WEB:/var/www/acme" \
    "$CERT_CERTBOT_IMG" renew --webroot -w /var/www/acme --non-interactive --deploy-hook "sh -c '$(cert_script_modos)'" >/dev/null || { erro 'certbot renew falhou'; return 1; }
  depois="$(cert_fp_live)" || { erro 'nao consegui ler o certificado depois da renovacao: NAO recarreguei'; return 1; }
  if [[ $antes != "$depois" ]]; then
    cert_docker exec "$CERT_PROXY" nginx -t || { erro 'nginx -t reprovou depois da renovacao: NAO recarreguei'; return 1; }
    cert_docker exec "$CERT_PROXY" nginx -s reload || { erro 'o reload do nginx falhou'; return 1; }
    printf 'certificado renovado e proxy recarregado\n'
  else
    printf 'nada a renovar\n'
  fi
}

servidor_certificado() {
  local sub=${1-}
  recusa_xtrace || return 2
  aviso_teste_servidor
  PATH=/usr/sbin:/usr/bin:/sbin:/bin
  if [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-} && ${INSTALADOR_FERRAMENTAS-} == /* ]]; then PATH="$INSTALADOR_FERRAMENTAS:$PATH"; fi
  export PATH
  [[ $(id -u) != 0 ]] || { erro 'rode como o usuario da aplicacao (grupo docker), nunca como root'; return 1; }
  shift || true
  case $sub in
    emitir) cert_emitir "$@" ;;
    renovar) cert_renovar "$@" ;;
    *) erro 'uso: certificado emitir --host H [--perfil hml|prod] [--acme-teste=pebble|staging [--staging-ok-nome H]] | certificado renovar'; return 2 ;;
  esac
}
