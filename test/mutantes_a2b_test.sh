#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2015,SC1003
# fatia A2b, mutantes do certificado (lib/certificado.sh): cada um altera UM arquivo, roda test/certificado_test.sh e tem de FALHAR; controle antes/depois verde e sha256 conferido.
# NUNCA interromper com a arvore mutada (copia limpa em $BAK).
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -A BAK=()
ALVOS=(lib/certificado.sh)
SHA0="$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)"
for a in "${ALVOS[@]}"; do BAK[$a]="$(mktemp)"; cp -p "$RAIZ/$a" "${BAK[$a]}"; done
restaura() { local a; for a in "${ALVOS[@]}"; do cp -p "${BAK[$a]}" "$RAIZ/$a"; done; }
trap restaura EXIT
roda() { timeout 280 bash "$RAIZ/test/certificado_test.sh" >/dev/null 2>&1; }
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
C=lib/certificado.sh
mutante C01-modo-desconhecido-vira-pebble $C "    *) return 1 ;;
  esac
}

# ajuste de grupo" "    *) printf '%s' 'https://127.0.0.1:14000/dir' ;;
  esac
}

# ajuste de grupo"
mutante C02-aceita-prod $C "if [[ \$CERT_PERFIL_EXPLICITO != 1 || \$CERT_PERFIL != hml ]]; then" 'if false; then'
mutante C03-perfil-ausente-vale $C "if [[ \$CERT_PERFIL_EXPLICITO != 1 || \$CERT_PERFIL != hml ]]; then" "if [[ \$CERT_PERFIL != hml ]]; then"
mutante C04-decide-depois-do-efeito $C 'cert_decidir_modo || return $?        # AT-1/2/6: antes de qualquer efeito' 'cert_dns; cert_decidir_modo || return $?'
mutante C05-staging-sem-confirmar-nome $C '[[ $CERT_STAGING_OK == "$CERT_HOST" ]] ||' 'true ||'
mutante C06-ca-no-repositorio-do-host $C 'extra=(--network host -v "$CERT_PEBBLE_CA:/pebble-ca.pem:ro" -e REQUESTS_CA_BUNDLE=/pebble-ca.pem)' 'extra=(--network host -v "$CERT_PEBBLE_CA:/pebble-ca.pem:ro" -e REQUESTS_CA_BUNDLE=/pebble-ca.pem); cert_docker run update-ca-certificates'
mutante C07-estado-nao-diz-teste $C "printf 'ACME=teste\nACME_MODO=%s" "printf 'ACME=normal\nACME_MODO=%s"
mutante C08-14000-em-todas-as-interfaces $C '-p 127.0.0.1:14000:14000' '-p 14000:14000'
mutante C09-publica-15000 $C '-p 127.0.0.1:14000:14000' '-p 127.0.0.1:14000:14000 -p 15000:15000'
mutante C10-validacao-forcada $C '-p 127.0.0.1:14000:14000 \' '-p 127.0.0.1:14000:14000 -e PEBBLE_VA_ALWAYS_VALID=1 \'
mutante C11-pebble-nao-removido $C 'cert_docker rm -f "$CERT_PEBBLE_NOME" >/dev/null 2>&1 || true; CERT_PEBBLE_SUBIU=0;' 'CERT_PEBBLE_SUBIU=0;'
mutante C12-pebble-por-tag $C '@sha256:0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef' ''
mutante C13-sem-dry-run $C '"${comum[@]}" --dry-run ||' '"${comum[@]}" ||'
mutante C14-sem-force-renewal $C 'if (( forcar )); then' 'if false; then'
mutante C15-com-email $C '--register-unsafely-without-email --cert-name' '--cert-name'
mutante C16-sem-aviso-de-email $C '  cert_aviso_sem_email
  cert_dns || return 1' '  cert_dns || return 1'
mutante C17-sem-checar-dns $C '  cert_dns || return 1
  CERT_IP_LOCAL' '  CERT_IP_LOCAL'
mutante C18-ignora-aaaa $C '[[ -n "$(dig +short AAAA "$CERT_HOST" 2>/dev/null)" ]]' 'false'
mutante C19-sem-checar-porta80 $C '  cert_porta80_livre || return 1' '  true'
mutante C20-chave-644 $C 'chmod 640 "$k"' 'chmod 644 "$k"'
mutante C21-hook-so-privkey1 $C 'for k in archive/hub/privkey*.pem; do' 'for k in archive/hub/privkey1.pem; do'
mutante C22-sem-chgrp-na-chave $C 'chgrp 101 "$k"; chmod 640 "$k"' 'chmod 640 "$k"'
mutante C23-sem-deploy-hook $C '--deploy-hook "sh -c '"'"'$(cert_script_modos)'"'"'" >/dev/null' '--quiet >/dev/null'
mutante C24-reload-sem-nginx-t $C "nginx -t || { erro 'nginx -t reprovou depois da renovacao: NAO recarreguei'; return 1; }" 'nginx -t || true'
mutante C25-renova-standalone $C 'renew --webroot -w /var/www/acme' 'renew --standalone'
mutante C26-sem-volume-do-desafio $C '-v "$CERT_VOL_WEB:/var/www/acme" \' '\'
mutante C27-recarrega-sempre $C 'if [[ $antes != "$depois" ]]; then' 'if true; then'
mutante C36-ferramentas-certificado-sem-uid $C '== 1 && $UID != 0 && -n ${INSTALADOR_FERRAMENTAS-}' '== 1 && -n ${INSTALADOR_FERRAMENTAS-}'
mutante C37-renovar-nunca-recarrega $C 'if [[ $antes != "$depois" ]]; then' 'if false; then'
mutante C38-renovar-decide-pelo-stdout $C 'if [[ $antes != "$depois" ]]; then' 'if [[ -n $antes && $antes == "$depois" ]]; then'
mutante C39-ca-sem-checagem-de-modo $C '[[ $mod =~ ^[0-7]*[0-7][0145][0145]$ ]]' 'true'
mutante C40-ca-sem-checagem-de-dono $C '[[ $own == "$(id -u)" || $own == 0 ]] &&' 'true &&'
mutante C41-ca-modo-aceita-gravavel $C '[0145][0145]$ ]]' '[0-7][0-7]$ ]]'
mutante C42-leitura-com-rede $C 'run --rm --network none --entrypoint sh' 'run --rm --entrypoint sh'
mutante C43-leitura-volume-gravavel $C '-v "$CERT_VOL_LE:/etc/letsencrypt:ro"' '-v "$CERT_VOL_LE:/etc/letsencrypt"'
mutante C44-fp-antes-ilegivel-segue $C "antes=\"\$(cert_fp_live)\" || { erro 'nao consegui ler o certificado atual (volume do certbot): nada foi renovado'; return 1; }" 'antes="$(cert_fp_live)" || antes=x'
mutante C45-digest-pebble-1-caractere $C '0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef' '0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ee'
mutante C46-digest-certbot-1-caractere $C 'c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d' 'c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06c'
mutante C47-cert-estado-sem-uid $C '== 1 && $UID != 0 && -n ${INSTALADOR_CERT_ESTADO-}' '== 1 && -n ${INSTALADOR_CERT_ESTADO-}'
mutante C48-cert-pebble-ca-sem-uid $C '== 1 && $UID != 0 && -n ${INSTALADOR_CERT_PEBBLE_CA-}' '== 1 && -n ${INSTALADOR_CERT_PEBBLE_CA-}'
mutante C49-certbot-standalone-sem-cap-drop $C 'run --rm --cap-drop ALL --cap-add NET_BIND_SERVICE' 'run --rm --cap-add NET_BIND_SERVICE'
mutante C50-pebble-sem-cap-drop $C 'run -d --name "$CERT_PEBBLE_NOME" --cap-drop ALL' 'run -d --name "$CERT_PEBBLE_NOME"'
mutante C51-renew-sem-cap-drop $C 'run --rm --cap-drop ALL --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" -v "$CERT_VOL_WEB:/var/www/acme" \' 'run --rm --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" -v "$CERT_VOL_WEB:/var/www/acme" \'
mutante C55-renew-sem-no-new-privileges $C '--cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" -v "$CERT_VOL_WEB:/var/www/acme" \' '--cap-add DAC_OVERRIDE -v "$CERT_VOL_LE:/etc/letsencrypt" -v "$CERT_VOL_WEB:/var/www/acme" \'
mutante C56-ajuste-sem-cap-drop $C 'run --rm --cap-drop ALL --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" --entrypoint /bin/sh' 'run --rm --cap-add CHOWN --cap-add FOWNER --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt" --entrypoint /bin/sh'
mutante C52-leitura-sem-cap-drop $C 'run --rm --network none --entrypoint sh --cap-drop ALL' 'run --rm --network none --entrypoint sh'
mutante C53-leitura-sem-no-new-privileges $C '--cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -v "$CERT_VOL_LE:/etc/letsencrypt:ro"' '--cap-add DAC_OVERRIDE -v "$CERT_VOL_LE:/etc/letsencrypt:ro"'
mutante C54-recusa-de-root-removida $C "[[ \$(id -u) != 0 ]] || { erro 'rode como o usuario da aplicacao (grupo docker), nunca como root'; return 1; }" ':'
mutante C28-monta-docker-sock $C '-v "$CERT_VOL_LE:/etc/letsencrypt" "$CERT_CERTBOT_IMG" "${cb[@]}"' '-v "$CERT_VOL_LE:/etc/letsencrypt" -v /var/run/docker.sock:/var/run/docker.sock "$CERT_CERTBOT_IMG" "${cb[@]}"'
mutante C29-controles-olha-hml $C '[[ ${1-} == prod && "$(cert_estado_ler)" == teste ]]' '[[ ${1-} == hml && "$(cert_estado_ler)" == teste ]]'
mutante C30-staging-url-errada $C "https://acme-staging-v02.api.letsencrypt.org/directory'" "https://acme-staging-v02.api.letsencrypt.org/directory2'"
mutante C31-acme-teste-sem-valor-passa $C "--acme-teste) erro '--acme-teste exige um modo: --acme-teste=pebble ou --acme-teste=staging'; return 2 ;;" '--acme-teste) shift ;;'
mutante C32-modo-vazio-vale-normal $C 'CERT_MODO_DADO=1; shift ;;' 'shift ;;'
mutante C33-url-do-pebble-em-0000 $C "'https://127.0.0.1:14000/dir'" "'https://0.0.0.0:14000/dir'"
mutante C34-pebble-sem-adicionar-host $C '--add-host "$CERT_HOST:$CERT_IP_LOCAL" ' ''
mutante C35-pebble-http-5002 $C '"httpPort":80,' '"httpPort":5002,'
# A2 v1.3: espera de prontidao do Pebble (D1..D7 do certificado_test)
mutante C57-sem-espera-do-pebble $C '  cert_pebble_aguardar || { cert_pebble_remover; erro' '  true || { cert_pebble_remover; erro'
mutante C58-limite-maior-60 $C 'for ((i = 0; i < 30; i++)); do' 'for ((i = 0; i < 60; i++)); do'
mutante C59-limite-menor-3 $C 'for ((i = 0; i < 30; i++)); do' 'for ((i = 0; i < 3; i++)); do'
mutante C60-timeout-segue-para-o-certbot $C "de espera): nada foi emitido'; return 1; }" "de espera): nada foi emitido'; }"
mutante C61-sonda-na-porta-errada $C '("127.0.0.1", 14000)' '("127.0.0.1", 15000)'
mutante C62-sonda-com-todas-as-capacidades $C 'run --rm --network host --cap-drop ALL --security-opt no-new-privileges:true --entrypoint python3' 'run --rm --network host --security-opt no-new-privileges:true --entrypoint python3'
mutante C63-espera-de-5s $C '    sleep 0.5
  done' '    sleep 5
  done'
mutante C64-sem-mensagem-clara $C "erro 'o Pebble nao respondeu em 127.0.0.1:14000 (30 tentativas, cerca de 15 s de espera): nada foi emitido'; return 1; }" "return 1; }"
mutante C65-sonda-sem-esperar-entre-tentativas $C '    sleep 0.5
  done' '    :
  done'
mutante C66-sonda-sempre-ok $C '&& return 0
    sleep 0.5' '|| return 0
    sleep 0.5'
# A2 v1.4: modo da config do Pebble
mutante C67-config-do-pebble-sem-chmod $C '  chmod 644 "$cfg/pebble-config.json" || { rm -rf -- "$cfg"; return 1; }
' ''
mutante C68-config-do-pebble-0600 $C 'chmod 644 "$cfg/pebble-config.json"' 'chmod 600 "$cfg/pebble-config.json"'
mutante C69-config-do-pebble-0666 $C 'chmod 644 "$cfg/pebble-config.json"' 'chmod 666 "$cfg/pebble-config.json"'
# A2 v1.5: o deploy-hook e validado pelo certbot como comando
mutante C70-hook-sem-sh-c $C '--deploy-hook "sh -c '"'"'$(cert_script_modos)'"'"'" >/dev/null' '--deploy-hook "$(cert_script_modos)" >/dev/null'
mutante C71-hook-com-bash-c $C '--deploy-hook "sh -c '"'"'$(cert_script_modos)'"'"'" >/dev/null' '--deploy-hook "bash -c '"'"'$(cert_script_modos)'"'"'" >/dev/null'
# A2 v1.6: o script de modos nao pode ter aspa simples (vai em sh -c '...')
mutante C72-script-de-modos-com-aspa-simples $C 'cd "$LE"' 'cd "$LE" # d'"'"'ouro'
# A2 v1.7 (X23 da Ancora): o conserto errado do 0600 seria dar DAC_OVERRIDE ao Pebble
mutante C73-pebble-com-dac-override $C '--cap-drop ALL --security-opt no-new-privileges:true -p 127.0.0.1:14000:14000' '--cap-drop ALL --cap-add DAC_OVERRIDE --security-opt no-new-privileges:true -p 127.0.0.1:14000:14000'
roda || { echo "CONTROLE DEPOIS: FALHOU"; falhas=$((falhas + 1)); } && echo "controle depois: verde"
[[ "$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)" == "$SHA0" ]] || { echo "ARVORE ALTERADA"; falhas=$((falhas + 1)); }
echo "mutantes: $falhas sobrevivente(s)/erro(s)"
[[ $falhas -eq 0 ]]
