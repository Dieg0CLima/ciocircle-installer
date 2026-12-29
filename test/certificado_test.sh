#!/usr/bin/env bash
# fatia A2b (D188 §4.3 + AT-1..AT-7 da Vigia): certificado. SEM rede, SEM docker real: docker, dig, ip e ss sao STUBS que registram a chamada. O --deploy-hook e executado DE VERDADE
# num diretorio de mentira (chmod real, chgrp stub). So enderecos/nomes FICTICIOS (.test). Nada e emitido.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
FER="$TMPT/fer"; LOGC="$TMPT/chamadas.log"; ST="$TMPT/estado"; mkdir -p "$FER" "$ST" "$TMPT/srv" "$TMPT/pebble"
EST="$TMPT/srv/acme.estado"; CA="$TMPT/pebble/pebble-ca.pem"; HOST=ensaio.ciocircle.test; IP=192.168.122.88
mk() { cat >"$FER/$1"; chmod 755 "$FER/$1"; }
mk docker <<STUB
#!/bin/bash
printf 'docker %s\n' "\$*" >>"$LOGC"
# exec do proxy: nginx -t pode ser forcado a falhar
if [[ \$1 == exec && "\$*" == *"nginx -t"* && -e "$ST/nginx_t_falha" ]]; then exit 1; fi
# A2 v1.1: o certbot REAL nao imprime marca no stdout (o deploy-hook sai pelo logger); o stub so imita isso, e o teste "marca_falsa" prova que ela NAO e usada.
if [[ \$* == *" renew "* && -e "$ST/marca_falsa" ]]; then echo CIOCIRCLE-CERT-RENOVOU; fi
# leitura da impressao do certificado (sha256sum dentro do conteiner): 1a leitura = A; depois do renew = B se "renovou", senao A
if [[ \$* == *sha256sum* ]]; then n=\$(cat "$ST/fpn" 2>/dev/null || echo 0); echo \$((n+1)) >"$ST/fpn"; if [[ -e "$ST/fp_falha" ]]; then exit 1; fi
  if [[ -e "$ST/renovou" && \$n -ge 1 ]]; then printf '%064d  -\n' 2; else printf '%064d  -\n' 1; fi; exit 0; fi
# guarda a copia do pebble-config.json montado (o teste confere a porta de validacao)
re='-v ([^ :]*pebble-config.json):'; if [[ \$* =~ \$re ]]; then cp "\${BASH_REMATCH[1]}" "$ST/pebble-config.copia" 2>/dev/null; stat -c %a "\${BASH_REMATCH[1]}" >"$ST/pebble-config.modo" 2>/dev/null; fi
# A2 v1.3: a sonda de prontidao do Pebble (conexao TCP feita por um conteiner do certbot): so responde depois de N sondas (arquivo pebble_demora = N); pebble_nunca = nunca
if [[ \$* == *socket.create_connection* ]]; then
  if [[ -e "$ST/pebble_nunca" ]]; then exit 1; fi
  n=\$(cat "$ST/sonda" 2>/dev/null || echo 0); echo \$((n+1)) >"$ST/sonda"
  if [[ \$n -lt \$(cat "$ST/pebble_demora" 2>/dev/null || echo 0) ]]; then exit 1; fi
  exit 0
fi
# --dry-run falho
if [[ \$* == *--dry-run* && -e "$ST/dryrun_falha" ]]; then exit 1; fi
exit 0
STUB
mk sleep <<STUB
#!/bin/bash
printf 'sleep %s\n' "\$*" >>"$LOGC"
exit 0
STUB
mk dig <<STUB
#!/bin/bash
printf 'dig %s\n' "\$*" >>"$LOGC"
if [[ \$* == *" AAAA "* ]]; then cat "$ST/aaaa" 2>/dev/null; exit 0; fi
cat "$ST/a" 2>/dev/null || echo $IP
STUB
mk id <<STUB
#!/bin/bash
if [[ -e "$ST/root" && "\$*" == "-u" ]]; then echo 0; exit 0; fi
if [[ -e "$ST/uid_outro" && "\$*" == "-u" ]]; then echo 54321; exit 0; fi
exec /usr/bin/id "\$@"
STUB
mk ip <<STUB
#!/bin/bash
printf 'ip %s\n' "\$*" >>"$LOGC"
echo "2: ens3    inet $IP/24 brd 192.168.122.255 scope global ens3"
STUB
mk ss <<STUB
#!/bin/bash
printf 'ss %s\n' "\$*" >>"$LOGC"
cat "$ST/porta80" 2>/dev/null; true
STUB
reset() { rm -rf "${ST:?}"/* "$EST"; : >"$LOGC"; mkdir -p "$TMPT/srv"; printf 'CA-FICTICIA\n' >"$CA"; chmod 644 "$CA"; }
cert() { run env INSTALADOR_TESTE=1 "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_CERT_ESTADO=$EST" "INSTALADOR_CERT_PEBBLE_CA=$CA" bash "$RAIZ/install.sh" certificado "$@"; }
chamou() { grep -c -- "$1" "$LOGC" | tr -d ' '; }
seguros() { # N de linhas 'docker run' SEM --cap-drop ALL ou SEM no-new-privileges:true (tem de ser 0) e N de 'docker run' (tem de ser >= 1)
  local sem tot; tot="$(grep -c '^docker run ' "$LOGC" | tr -d ' ')"
  sem="$(grep '^docker run ' "$LOGC" | grep -vc -e '--cap-drop ALL') $(grep '^docker run ' "$LOGC" | grep -vc -e 'no-new-privileges:true')"
  [[ $tot -ge 1 ]] && printf '%s' "$sem" || printf 'nenhum-run'
}
efeitos() { grep -c -E '^(docker|dig|ss|ip) ' "$LOGC" | tr -d ' '; }

# ---- (1) AT-1: URL so literal; modo desconhecido / sem valor = recusa, sem efeito ----
for m in "--acme-teste" "--acme-teste=" "--acme-teste=outro" "--acme-teste=PEBBLE" "--acme-teste=http://evil.test/dir" "--acme-teste=https://127.0.0.1:14000/dir"; do
  reset; cert emitir --host $HOST --perfil hml "$m"; assert_rc_diferente_de_zero "modo recusado: $m"; assert_eq 0 "$(efeitos)" "$m: nenhum docker/dig/ss/ip"
done
# nenhuma variavel de ambiente escolhe a URL (so literal): o gancho de teste nao tem nome de URL
reset; run env INSTALADOR_TESTE=1 "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_CERT_ESTADO=$EST" "INSTALADOR_CERT_PEBBLE_CA=$CA" INSTALADOR_CERT_URL=https://evil.test/dir ACME_URL=https://evil.test/dir bash "$RAIZ/install.sh" certificado emitir --host $HOST --perfil hml --acme-teste=pebble
assert_nao_contem "$(cat "$LOGC")" 'evil.test' "variavel de ambiente NAO escolhe a URL"
# ---- (2) AT-2: prod, perfil ausente ou invalido recusam ANTES de qualquer efeito ----
reset; cert emitir --host $HOST --perfil prod --acme-teste=pebble; assert_rc_diferente_de_zero "prod + --acme-teste recusado"; assert_eq 0 "$(efeitos)" "prod: nenhum efeito"; assert_eq 0 "$([[ -e $EST ]] && echo 1 || echo 0)" "prod: estado nao gravado"
reset; cert emitir --host $HOST --acme-teste=pebble; assert_rc_diferente_de_zero "perfil AUSENTE + --acme-teste recusado"; assert_eq 0 "$(efeitos)" "perfil ausente: nenhum efeito"
reset; cert emitir --host $HOST --perfil outro --acme-teste=pebble; assert_rc_diferente_de_zero "perfil invalido recusado"; assert_eq 0 "$(efeitos)" "perfil invalido: nenhum efeito"
reset; cert emitir --host $HOST --perfil prod --acme-teste=staging --staging-ok-nome $HOST; assert_rc_diferente_de_zero "prod + staging recusado"; assert_eq 0 "$(efeitos)" "prod + staging: nenhum efeito"
# ---- (3) AT-6: staging exige a confirmacao do NOME ----
reset; cert emitir --host $HOST --perfil hml --acme-teste=staging; assert_rc_diferente_de_zero "staging sem confirmacao do nome recusado"; assert_eq 0 "$(efeitos)" "staging sem OK: nenhum efeito"
reset; cert emitir --host $HOST --perfil hml --acme-teste=staging --staging-ok-nome outro.ciocircle.test; assert_rc_diferente_de_zero "staging com nome diferente recusado"
reset; cert emitir --host $HOST --perfil hml --acme-teste=pebble --staging-ok-nome $HOST; assert_rc_diferente_de_zero "--staging-ok-nome com pebble recusado"
reset; cert emitir --host $HOST --perfil hml --acme-teste=staging --staging-ok-nome $HOST; assert_rc 0 "staging com o nome confirmado"
assert_eq "$(grep -c -- '--server https://acme-staging' "$LOGC")" "$(grep -c -E -- '--server https://acme-staging-v02.api.letsencrypt.org/directory( |$)' "$LOGC")" "staging: toda chamada usa a URL EXATA do staging (C30)"; assert_eq 1 "$([[ $(grep -c -- '--server https://acme-staging' "$LOGC") -ge 1 ]] && echo 1 || echo 0)" "staging: ha chamadas com --server"
assert_eq 0 "$(chamou 'pebble')" "staging nao sobe o Pebble"
assert_contem "$(cat "$EST")" 'ACME=teste' "estado ACME=teste"; assert_contem "$(cat "$EST")" 'ACME_MODO=staging' "estado com o modo"
# ---- (4) Pebble: URL fixa no loopback, CA SO montada no certbot, 14000 so em 127.0.0.1, 15000 nao publicada, VALID nao forcada, removido ao fim ----
reset; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc 0 "pebble emite"
L="$(cat "$LOGC")"
assert_contem "$L" 'certbot/certbot:v5.10.0@sha256:c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d' "certbot por DIGEST completo (v5.10.0) (C46)"
assert_eq "0 0" "$(seguros)" "pebble + certbot: TODO docker run com --cap-drop ALL e no-new-privileges (X04/X05)"
assert_eq 0 "$(grep '^docker run -d ' "$LOGC" | grep -c -e '--cap-add')" "v1.7: o Pebble sobe SEM nenhum --cap-add (o conserto do 0600 e o modo 644 da config, nao capacidade) (D11)"
assert_eq 1 "$(grep '^docker run -d ' "$LOGC" | grep -c -e '--cap-drop ALL')" "v1.7: o Pebble sobe com --cap-drop ALL"
assert_contem "$L" '--server https://127.0.0.1:14000/dir' "pebble: URL fixa no loopback"
assert_contem "$L" 'ghcr.io/letsencrypt/pebble:2.10.3@sha256:0c81f05db371f436c97fb894bd6d2ab8fc9c8e2ce40f8bef8a8e15941bcd75ef' "pebble por DIGEST (v2.10.3, carencia cumprida)"
assert_contem "$L" "--add-host $HOST:$IP" "pebble: o nome do host aponta para o IP local (C34)"
assert_contem "$(cat "$ST/pebble-config.copia" 2>/dev/null)" '"httpPort":80,' "pebble: validacao HTTP na porta 80, nao na 5002 (C35)"
assert_contem "$L" '-p 127.0.0.1:14000:14000' "14000 so em 127.0.0.1"
assert_nao_contem "$L" '15000:' "15000 NAO publicada"
assert_nao_contem "$L" '0.0.0.0:14000' "14000 nunca em 0.0.0.0"
assert_nao_contem "$L" 'ALWAYS_VALID' "validacao NAO forcada (PEBBLE_VA_ALWAYS_VALID nunca e passada)"
assert_contem "$L" 'REQUESTS_CA_BUNDLE=/pebble-ca.pem' "CA do Pebble so por arquivo no certbot"
assert_contem "$L" "$CA:/pebble-ca.pem:ro" "CA montada somente leitura"
assert_nao_contem "$L" 'update-ca-certificates' "CA nao entra no repositorio de confianca do host"
assert_nao_contem "$L" '/usr/local/share/ca-certificates' "idem"
assert_nao_contem "$L" 'docker.sock' "certbot sem docker.sock (I-2)"
assert_eq 2 "$(grep -c 'rm -f ciocircle-pebble-ensaio' "$LOGC")" "Pebble removido ao fim (alem da limpeza antes de subir)"
assert_contem "$(cat "$EST")" 'ACME_MODO=pebble' "estado com o modo pebble"
# --dry-run vem ANTES da emissao
D1=$(grep -n -- '--dry-run' "$LOGC" | head -1 | cut -d: -f1); D2=$(grep -n -- 'certonly' "$LOGC" | grep -v -- '--dry-run' | head -1 | cut -d: -f1)
assert_eq 1 "$([[ -n $D1 && -n $D2 && $D1 -lt $D2 ]] && echo 1 || echo 0)" "primeiro --dry-run, depois a emissao"
assert_contem "$L" '--register-unsafely-without-email' "conta sem e-mail"
assert_contem "$RUN_OUT" 'SEM e-mail' "a saida DIZ que a conta e sem e-mail"
# CA ausente no caminho fixo: recusa antes de subir o Pebble
reset; rm -f "$CA"; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc_diferente_de_zero "sem a CA no caminho fixo: recusa"; assert_eq 0 "$(chamou 'pebble')" "sem CA: Pebble nao sobe"
# dry-run falha: nada emitido, estado nao gravado, Pebble removido
reset; : >"$ST/dryrun_falha"; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc_diferente_de_zero "dry-run falho aborta"; assert_eq 0 "$([[ -e $EST ]] && echo 1 || echo 0)" "dry-run falho: estado nao gravado"
assert_eq 2 "$(grep -c 'rm -f ciocircle-pebble-ensaio' "$LOGC")" "dry-run falho: Pebble removido"
assert_eq 0 "$(grep -c -- 'certonly' "$LOGC" | tr -d ' ' | awk '{print ($1>1)?1:0}')" "dry-run falho: sem 2a chamada de emissao"

# ---- (4b) A2 v1.3: o Pebble so e usado DEPOIS de responder em 127.0.0.1:14000 (achado do ensaio na VM: o certbot subia antes e levava "conexao recusada") ----
reset; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc 0 "v1.3: pebble emite com a sonda"
L="$(cat "$LOGC")"; PU="$(grep -n '^docker run -d ' "$LOGC" | head -1 | cut -d: -f1)"; PS="$(grep -n 'socket.create_connection' "$LOGC" | head -1 | cut -d: -f1)"; PC="$(grep -n 'certonly' "$LOGC" | head -1 | cut -d: -f1)"
assert_eq 1 "$([[ -n $PU && -n $PS && -n $PC && $PU -lt $PS && $PS -lt $PC ]] && echo 1 || echo 0)" "v1.3: ordem = sobe o Pebble, SONDA, so depois o certbot (D1)"
assert_eq 1 "$(grep -c 'socket.create_connection' "$LOGC" | tr -d ' ')" "v1.3: Pebble ja pronto = 1 sonda so"
assert_eq 0 "$(grep 'socket.create_connection' "$LOGC" | grep -vc -F -- '("127.0.0.1", 14000)')" "v1.3: a sonda so vai a 127.0.0.1:14000 (D2)"
assert_eq 0 "$(grep 'socket.create_connection' "$LOGC" | grep -c -e '15000' -e '0.0.0.0')" "v1.3: a sonda nunca toca a 15000 nem 0.0.0.0"
assert_eq 1 "$(grep 'socket.create_connection' "$LOGC" | grep -c -e '--cap-drop ALL --security-opt no-new-privileges:true --entrypoint python3 certbot/certbot:v5.10.0@sha256:c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d')" "v1.3: a sonda roda no certbot por DIGEST, sem capacidades e sem novos privilegios"
assert_eq 644 "$(cat "$ST/pebble-config.modo" 2>/dev/null)" "v1.4: a config do Pebble montada tem modo 644 (o instalador roda com umask 077 e o Pebble, sem capacidades, nao le 0600 de outro uid) (D8)"
reset; printf '5\n' >"$ST/pebble_demora"; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc 0 "v1.3: Pebble que demora 5 sondas: espera e emite"
assert_eq 6 "$(grep -c 'socket.create_connection' "$LOGC" | tr -d ' ')" "v1.3: 5 recusas + 1 resposta = 6 sondas (D3)"
assert_eq 5 "$(grep -c '^sleep 0.5' "$LOGC" | tr -d ' ')" "v1.3: 5 esperas de 0,5 s (D4)"
reset; : >"$ST/pebble_nunca"; cert emitir --host $HOST --perfil hml --acme-teste=pebble; assert_rc_diferente_de_zero "v1.3: Pebble que nunca responde: recusa"
assert_eq 30 "$(grep -c 'socket.create_connection' "$LOGC" | tr -d ' ')" "v1.3: exatamente 30 sondas (teto, D5)"
assert_eq 30 "$(grep -c '^sleep 0.5' "$LOGC" | tr -d ' ')" "v1.3: exatamente 30 esperas de 0,5 s (15 s, D6)"
assert_contem "$RUN_OUT" 'o Pebble nao respondeu em 127.0.0.1:14000 (30 tentativas, cerca de 15 s de espera): nada foi emitido' "v1.3: mensagem clara (30 tentativas, nao so o sleep)"
assert_eq 0 "$(grep -c 'certonly' "$LOGC" | tr -d ' ')" "v1.3: sem resposta, NENHUM certbot (nem o --dry-run)"
assert_eq 2 "$(grep -c 'rm -f ciocircle-pebble-ensaio' "$LOGC")" "v1.3: sem resposta, o Pebble e REMOVIDO (D7)"
assert_eq 0 "$([[ -e $EST ]] && echo 1 || echo 0)" "v1.3: sem resposta, o estado nao e gravado"
assert_nao_contem "$RUN_OUT" 'certificado emitido' "v1.3: sem resposta, nao diz que emitiu"

# ---- (5) caminho NORMAL: sem --server, estado normal, e substitui um certificado de TESTE anterior (AT-4) ----
reset; cert emitir --host $HOST; assert_rc 0 "emissao normal"
assert_nao_contem "$(cat "$LOGC")" '--server' "normal: sem --server (a URL padrao do certbot)"
assert_contem "$(cat "$EST")" 'ACME=normal' "estado normal"; assert_nao_contem "$(cat "$EST")" 'teste' "estado normal nao diz teste"
assert_eq 0 "$(chamou 'pebble')" "normal nao sobe Pebble"
printf 'ACME=teste\nACME_MODO=pebble\nACME_HOST=%s\n' "$HOST" >"$EST"; : >"$LOGC"
cert emitir --host $HOST; assert_rc 0 "emissao normal sobre um estado de teste"
assert_contem "$(cat "$LOGC")" '--force-renewal' "normal sobre teste: --force-renewal (substitui)"
assert_contem "$(cat "$EST")" 'ACME=normal' "estado volta a normal"
# em prod o controles FALHA com ACME=teste (funcao pura)
chk() { run /bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/certificado.sh"; INSTALADOR_TESTE=1 INSTALADOR_CERT_ESTADO="$2" cert_teste_em_prod "$3"' _ "$RAIZ" "$EST" "$1"; }
printf 'ACME=teste\n' >"$EST"; chk prod; assert_rc 0 "prod com ACME=teste e PROBLEMA"
chk hml; assert_rc_diferente_de_zero "hml com ACME=teste nao e problema"
printf 'ACME=normal\n' >"$EST"; chk prod; assert_rc_diferente_de_zero "prod com ACME=normal ok"
# ---- (6) pre-condicoes: DNS, AAAA, porta 80 ----
reset; printf '203.0.113.9\n' >"$ST/a"; cert emitir --host $HOST; assert_rc_diferente_de_zero "A diferente do IP da maquina recusa"; assert_eq 0 "$(chamou 'certonly')" "DNS errado: nada emitido"
reset; : >"$ST/a"; cert emitir --host $HOST; assert_rc_diferente_de_zero "sem A recusa"
reset; printf '2001:db8::1\n' >"$ST/aaaa"; cert emitir --host $HOST; assert_rc_diferente_de_zero "AAAA presente recusa"
reset; printf 'LISTEN 0 511 0.0.0.0:80\n' >"$ST/porta80"; cert emitir --host $HOST; assert_rc_diferente_de_zero "porta 80 ocupada recusa"; assert_eq 0 "$(chamou 'certonly')" "porta 80 ocupada: nada emitido"
reset; cert emitir --host 'Nome Invalido'; assert_rc_diferente_de_zero "host invalido recusado"; assert_eq 0 "$(efeitos)" "host invalido: nenhum efeito"
reset; cert emitir; assert_rc_diferente_de_zero "sem --host recusa"
reset; cert emitir --host $HOST --nada; assert_rc_diferente_de_zero "argumento desconhecido recusa"
run env -i INSTALADOR_TESTE=1 PATH="$FER:/usr/bin:/bin" bash -x "$RAIZ/install.sh" certificado emitir --host $HOST 2>&1; assert_rc_diferente_de_zero "xtrace recusado"
# ---- (7) ajuste de modos NA EMISSAO: roda no contêiner do certbot, sem docker.sock, e a verificacao vem depois ----
reset; cert emitir --host $HOST; L="$(cat "$LOGC")"
assert_contem "$L" 'chgrp 101' "ajuste: chgrp 101"; assert_contem "$L" 'chmod 640' "ajuste: chave 640"; assert_contem "$L" 'chmod 750' "ajuste: diretorios 750"
assert_nao_contem "$L" 'docker.sock' "nenhum docker.sock"
assert_nao_contem "$L" '--privileged' "nada privilegiado"
# ---- (8) RENOVACAO: o deploy-hook corrige o que archive/ ganhou; o host faz nginx -t ANTES do reload; sem renovacao nao recarrega ----
LE="$TMPT/le"; mkdir -p "$LE/live/hub" "$LE/archive/hub"; : >"$LE/archive/hub/privkey1.pem"; chmod 600 "$LE/archive/hub/privkey1.pem"
HSTUB="$TMPT/hook-bin"; mkdir -p "$HSTUB"; printf '#!/bin/bash\nprintf "chgrp %%s\\n" "$*" >>"%s/chgrp.log"\n' "$TMPT" >"$HSTUB/chgrp"; chmod 755 "$HSTUB/chgrp"
SCRIPT="$(/bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/certificado.sh"; cert_script_modos' _ "$RAIZ")"
# simula a renovacao: um arquivo NOVO em archive/ com o modo padrao do certbot (600), que o hook tem de corrigir
: >"$LE/archive/hub/privkey2.pem"; chmod 600 "$LE/archive/hub/privkey2.pem"; : >"$LE/archive/hub/fullchain2.pem"
assert_eq 0 "$(printf '%s' "$SCRIPT" | grep -c "'")" "v1.6: o script de modos NAO tem aspa simples (ele vai dentro de sh -c '...' no --deploy-hook) (D10)"
rm -f "$TMPT/chgrp.log"; PATH="$HSTUB:$PATH" LE="$LE" bash -c "$SCRIPT"; assert_eq 0 $? "o hook roda"
assert_eq 640 "$(stat -c %a "$LE/archive/hub/privkey2.pem")" "chave NOVA da renovacao: 640"
assert_eq 640 "$(stat -c %a "$LE/archive/hub/privkey1.pem")" "chave antiga: 640"
assert_eq 750 "$(stat -c %a "$LE/archive/hub")" "archive/hub 750"; assert_eq 750 "$(stat -c %a "$LE/live/hub")" "live/hub 750"
assert_contem "$(cat "$TMPT/chgrp.log")" '101 archive/hub/privkey2.pem' "chgrp 101 na chave nova"
assert_contem "$(cat "$TMPT/chgrp.log")" '101 live archive live/hub archive/hub' "chgrp 101 nos diretorios"
reset; : >"$ST/renovou"; cert renovar; assert_rc 0 "renovar com renovacao"
assert_eq "0 0" "$(seguros)" "renovar: TODO docker run (leitura da impressao e renew) com --cap-drop ALL e no-new-privileges (X15/X16)"
L="$(cat "$LOGC")"; N1=$(grep -n 'nginx -t' "$LOGC" | head -1 | cut -d: -f1); N2=$(grep -n 'nginx -s reload' "$LOGC" | head -1 | cut -d: -f1)
assert_eq 1 "$([[ -n $N1 && -n $N2 && $N1 -lt $N2 ]] && echo 1 || echo 0)" "nginx -t ANTES do reload"
assert_eq 1 "$(grep -c -- "--deploy-hook sh -c 'set -e" "$LOGC" | tr -d ' ')" "v1.5: o hook vai como 'sh -c ...' (o certbot valida a 1a palavra como comando: 'set' nao existe no PATH) (D9)"
assert_eq 0 "$(grep -c -e "--deploy-hook set" "$LOGC" | tr -d ' ')" "v1.5: o hook NUNCA comeca por 'set'"
assert_contem "$L" '--deploy-hook' "renew com --deploy-hook"; assert_contem "$L" 'chmod 640' "o hook passado ao certbot reaplica os modos"
assert_contem "$L" 'renew --webroot -w /var/www/acme' "renovacao por webroot (a 80 e do proxy)"
assert_contem "$L" "$(printf '%s' '-v ciocircle-hml_acme_webroot:/var/www/acme')" "volume do desafio ACME montado (BD-4)"
assert_nao_contem "$L" 'docker.sock' "renovacao sem docker.sock"
assert_nao_contem "$L" '--standalone' "renovacao nao e standalone"
reset; : >"$ST/renovou"; : >"$ST/nginx_t_falha"; cert renovar; assert_rc_diferente_de_zero "nginx -t reprovado: falha"; assert_eq 0 "$(chamou 'nginx -s reload')" "nginx -t reprovado: NAO recarrega"
assert_contem "$L" '--network none' "leitura da impressao: sem rede"; assert_contem "$L" '/etc/letsencrypt:ro' "leitura da impressao: volume somente leitura"
reset; cert renovar; assert_rc 0 "renovar sem renovacao"; assert_eq 0 "$(chamou 'nginx')" "sem renovacao: nem -t nem reload"
reset; : >"$ST/marca_falsa"; cert renovar; assert_rc 0 "marca no stdout SEM mudanca de certificado"; assert_eq 0 "$(chamou 'nginx')" "a marca no stdout NAO decide (so a impressao do certificado)"
reset; : >"$ST/renovou"; cert renovar; assert_eq 1 "$(chamou 'nginx -s reload')" "certificado mudou (sem marca nenhuma no stdout): recarrega 1 vez"
reset; : >"$ST/renovou"; : >"$ST/fp_falha"; cert renovar; assert_rc_diferente_de_zero "impressao ilegivel: falha"; assert_eq 0 "$(chamou 'nginx')" "impressao ilegivel: nada recarregado e nada renovado"; assert_eq 0 "$(chamou ' renew ')" "impressao ilegivel ANTES: nem chama o renew"
reset; : >"$ST/root"; cert emitir --host $HOST --perfil hml; assert_rc_diferente_de_zero "root: emitir recusa (X07)"; assert_contem "$RUN_OUT" 'nunca como root' "root: mensagem"; assert_eq 0 "$(efeitos)" "root: nenhum docker/dig/ss/ip"
reset; : >"$ST/root"; cert renovar; assert_rc_diferente_de_zero "root: renovar recusa"; assert_eq 0 "$(chamou 'docker')" "root: renovar nao chama docker"
reset; cert renovar --x; assert_rc_diferente_de_zero "renovar nao tem argumentos"
# ---- (8b) O-2 (Vigia): CA do Pebble com modo/dono seguro ----
PB="cert emitir --host $HOST --perfil hml --acme-teste=pebble"
reset; chmod 666 "$CA"; $PB; assert_rc_diferente_de_zero "CA gravavel por outros (666): recusa"; assert_contem "$RUN_OUT" 'dono ou modo inseguro' "CA 666: mensagem"
reset; chmod 620 "$CA"; $PB; assert_rc_diferente_de_zero "CA gravavel pelo grupo (620): recusa"
reset; chmod 602 "$CA"; $PB; assert_rc_diferente_de_zero "CA gravavel por outros (602): recusa"
reset; chmod 644 "$CA"; $PB; assert_rc 0 "CA 644 do proprio usuario: passa (controle)"
reset; : >"$ST/uid_outro"; $PB; assert_rc_diferente_de_zero "CA de OUTRO dono (nem o executor nem root): recusa (C40)"; assert_contem "$RUN_OUT" 'dono ou modo inseguro' "CA de outro dono: mensagem"
reset; chmod 600 "$CA"; $PB; assert_rc 0 "CA 600: passa"
# ---- (8c) A2 v1.1: gancho de ferramentas so com a guarda de uid NA MESMA linha ----
assert_eq 0 "$(awk '{t=$0; gsub(/INSTALADOR_(TESTE|REEXEC|UID_ANCORA|TOKEN_ARQ|EUID_TESTE)/,"",t)} !/^[[:space:]]*#/ && t ~ /\$\{?INSTALADOR_[A-Z_]+/ && !(/UID != 0/ && /INSTALADOR_TESTE-\} == 1/)' "$RAIZ/lib/certificado.sh" | wc -l | tr -d ' ')" "certificado.sh: todo gancho INSTALADOR_* com a guarda de uid na mesma linha"
# ---- (9) estaticos ----
COD="$(sed 's/[[:space:]]#.*//' "$RAIZ/lib/certificado.sh" | grep -v '^[[:space:]]*#')"
assert_eq 0 "$(grep -c -E 'update-ca-certificates|/usr/local/share/ca-certificates|docker\.sock|--privileged' <<<"$COD")" "lib/certificado.sh (codigo): sem update-ca-certificates, ca-certificates, docker.sock ou --privileged"
assert_eq 0 "$(grep -c -E 'ALWAYS_VALID' <<<"$COD")" "lib/certificado.sh (codigo): PEBBLE_VA_ALWAYS_VALID nunca aparece"
assert_eq 1 "$(grep -c -F 'https://127.0.0.1:14000/dir' "$RAIZ/lib/certificado.sh")" "URL do pebble: 1 literal"
assert_eq 1 "$(grep -c -F "'https://acme-staging-v02.api.letsencrypt.org/directory'" "$RAIZ/lib/certificado.sh")" "URL do staging: 1 literal"
resumo
