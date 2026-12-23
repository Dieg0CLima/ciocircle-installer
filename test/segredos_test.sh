#!/usr/bin/env bash
# fatia E, install.sh segredos: xtrace recusado, geracao atomica do CONJUNTO, idempotencia, mistura, falhas injetadas (openssl, mv), ordem
# chmod/dono/mv, valor nunca em argv nem na saida (varredura com controle positivo), usuario e opcoes. Tudo em mktemp, sem rede, sem docker.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
USR="$(id -un)"; ETC="$TMPT/etc"; SD="$ETC/ciocircle/secrets"
mkdir -p "$SD"; chmod 755 "$ETC" "$ETC/ciocircle"; chmod 700 "$SD"
TE=(INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_PERMITIDO=$ETC/ciocircle/" "INSTALADOR_PAIS_ATE=$TMPT" "INSTALADOR_UID_PAIS=$(id -u)" INSTALADOR_FSTIPO=ext4)
seg() { run env "${TE[@]}" "$@" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; }
limpa() { find "$SD" -mindepth 1 -delete; }
estado() { (cd "$SD" && find . -mindepth 1 | sort | xargs -r sha256sum 2>/dev/null; find . | sort; stat -c '%n %a' . ./* 2>/dev/null) | sha256sum | cut -c1-16; }
valor() { grep -m1 "^$2=" "$SD/$1" | cut -d= -f2-; }
todos_valores() { cat "$SD"/*.env | grep -v '^#' | cut -d= -f2- | grep -E '^[0-9a-zA-Z_-]{20,}$'; }

# ---- M-E-1: xtrace recusado (3 formas) e o fluxo normal funciona; recusa tambem DENTRO da funcao ----
limpa
run env "${TE[@]}" bash -x "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_rc 2 "bash -x recusa"; assert_contem "$RUN_OUT" 'xtrace' "mensagem do xtrace"
run env "${TE[@]}" SHELLOPTS=xtrace bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_rc 2 "SHELLOPTS=xtrace recusa"
run env "${TE[@]}" BASH_XTRACEFD=2 bash "$RAIZ/install.sh" segredos; assert_rc 2 "BASH_XTRACEFD recusa"
run env "${TE[@]}" BASH_XTRACEFD= bash "$RAIZ/install.sh" segredos; assert_rc 2 "BASH_XTRACEFD vazia tambem recusa (definida)"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD"; assert_nao_contem "$RUN_OUT" 'xtrace' "sem xtrace o preflight nao reclama dele"
run env "${TE[@]}" bash -c 'source "$1/lib/segredos.sh"; set -x; servidor_segredos --usuario-app "$2" 2>&1' _ "$RAIZ" "$USR"; assert_contem "$RUN_OUT" 'xtrace' "recusa NA ENTRADA da funcao (set -x depois do source)"
assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "xtrace recusado: nada escrito"

run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_contem "$RUN_OUT" 'ATENCAO: variavel de TESTE' "L-E-B: INSTALADOR_TESTE definida: bloco ATENCAO no segredos"
limpa

# ---- geracao: conjunto novo ----
seg; assert_rc 0 "geracao limpa"
for a in api.env db.env garage.env web.env; do assert_eq "600 $USR" "$(stat -c '%a %U' "$SD/$a")" "$a 0600 dono = quem executa"; done
assert_eq "700" "$(stat -c %a "$SD")" "diretorio segue 0700"
assert_eq 4 "$(find "$SD" -mindepth 1 | wc -l)" "so os 4 arquivos (nenhum temporario residual)"
[[ $(valor api.env SECRET_KEY_BASE) =~ ^[0-9a-f]{128}$ ]]; assert_rc 0 "SECRET_KEY_BASE hex 128"
for k in DEVISE_JWT_SECRET_KEY ACCESS_CODE_PEPPER PUBLIC_SSR_TOKEN COMMUNICATION_HASH_KEY INDICATION_HASH_KEY ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT CPF_INDEX_KEY; do
  [[ $(valor api.env $k) =~ ^[0-9a-f]{64}$ ]]; assert_rc 0 "$k hex 64"
done
[[ $(valor api.env TICKET_SIGNING_KEY) =~ ^[A-Za-z0-9_-]{43}$ ]]; assert_rc 0 "TICKET_SIGNING_KEY base64url 43"
[[ $(valor api.env TICKET_KID) =~ ^[a-z0-9][a-z0-9-]{0,15}$ ]]; assert_rc 0 "TICKET_KID no formato da API"
assert_eq "$(valor api.env PUBLIC_SSR_TOKEN)" "$(valor web.env NUXT_HUB_SSR_TOKEN)" "token SSR igual no api.env e no web.env"
DBP="$(valor db.env APP_DB_PASSWORD)"
for k in DATABASE_URL QUEUE_DATABASE_URL CACHE_DATABASE_URL CABLE_DATABASE_URL; do
  assert_contem "$(valor api.env $k)" "postgres://ciocircle:$DBP@db:5432/ciocircle_hml" "$k segue o modelo fixo com a senha do db.env"
done
assert_eq 0 "$(grep -c RAILS_MASTER_KEY "$SD"/*.env | grep -vc ':0')" "RAILS_MASTER_KEY fora (so Kamal)"
NV="$(grep -hE '^(SECRET_KEY_BASE|DEVISE_JWT_SECRET_KEY|ACCESS_CODE_PEPPER|TICKET_SIGNING_KEY|PUBLIC_SSR_TOKEN|COMMUNICATION_HASH_KEY|INDICATION_HASH_KEY|ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY|ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT|CPF_INDEX_KEY|POSTGRES_PASSWORD|APP_DB_PASSWORD|GARAGE_RPC_SECRET|GARAGE_ADMIN_TOKEN)=' "$SD"/*.env | cut -d= -f2- | sort -u | wc -l)"
assert_eq 14 "$NV" "os 14 segredos gerados sao TODOS distintos"
assert_contem "$RUN_OUT" 'ILEGIVEIS' "aviso fixo da perda das chaves de dominio (E-5)"; assert_contem "$RUN_OUT" 'CPF_INDEX_KEY' "o aviso cita o NOME da chave"
assert_contem "$RUN_OUT" 'PENDENTE' "chaves do operador pendentes sao AVISO (nao e mistura)"
# varredura da saida: NENHUM valor gerado aparece, e o controle positivo prova que a varredura o enxerga
ACHOU=0; while IFS= read -r v; do [[ $RUN_OUT != *"$v"* ]] || ACHOU=1; done < <(todos_valores); assert_eq 0 "$ACHOU" "nenhum valor gerado na saida (stdout+stderr)"
V1="$(todos_valores | head -1)"; assert_contem "saida com $V1 plantado" "$V1" "controle positivo: a varredura enxerga um valor plantado"
assert_eq 14 "$(todos_valores | sort -u | wc -l | tr -d ' ')" "a varredura enxerga os valores do arquivo (controle)"

# ---- idempotencia: 2a execucao nao muda NENHUM byte nem o diretorio ----
H1="$(estado)"; seg; assert_rc 0 "2a execucao"; assert_eq "$H1" "$(estado)" "hash dos arquivos E do diretorio igual"; assert_contem "$RUN_OUT" 'ja completo' "diz que nada a fazer"
touch "$SD/.residuo"; H2="$(estado)"; assert_eq 1 "$([[ $H1 != "$H2" ]] && echo 1 || echo 0)" "hash do DIRETORIO enxerga um temporario residual"; rm -f "$SD/.residuo"

# ---- mistura: recusa sem tocar (B-E-1) ----
rm -f "$SD/db.env"; H3="$(estado)"; seg; assert_rc_diferente_de_zero "api.env completo + db.env ausente = MISTURA"
assert_contem "$RUN_OUT" 'MISTURA' "mensagem"; assert_contem "$RUN_OUT" 'apague os 4' "N-2: saida se o banco NAO foi inicializado"; assert_contem "$RUN_OUT" 'NAO regenere' "N-2: banco ja inicializado"
assert_eq "$H3" "$(estado)" "mistura nao tocou nada"; assert_sem_arquivo "$SD/db.env" "db.env NAO foi recriado em silencio"
limpa; seg; sed -i '/^CPF_INDEX_KEY=/d' "$SD/api.env"; H4="$(estado)"; seg; assert_rc_diferente_de_zero "arquivo parcial recusa"; assert_contem "$RUN_OUT" 'CPF_INDEX_KEY' "diz QUAL chave falta (so o nome)"; assert_eq "$H4" "$(estado)" "parcial nao tocou nada"
limpa; seg; sed -i "s#^DATABASE_URL=.*#DATABASE_URL=postgres://ciocircle:$(printf 'a%.0s' $(seq 64))@db:5432/ciocircle_hml#" "$SD/api.env"; seg; assert_rc_diferente_de_zero "URL com senha diferente da do db.env reprova"
limpa; seg; sed -i "s#@db:5432#@outro:5432#" "$SD/api.env"; seg; assert_rc_diferente_de_zero "URL com host trocado reprova (igualdade com o modelo)"
limpa; seg; sed -i "s#^NUXT_HUB_SSR_TOKEN=.*#NUXT_HUB_SSR_TOKEN=$(printf 'b%.0s' $(seq 64))#" "$SD/web.env"; seg; assert_rc_diferente_de_zero "token do web diferente do api reprova"
limpa; seg; V=$(valor api.env CPF_INDEX_KEY); sed -i "s#^INDICATION_HASH_KEY=.*#INDICATION_HASH_KEY=$V#" "$SD/api.env"; seg; assert_rc_diferente_de_zero "duas chaves de dominio iguais reprovam"

# ---- ferramentas de teste: stubs que gravam so o argv (L-E-6) e falhas injetadas (L-E-2, E-3) ----
FER="$TMPT/ferr"; ARGV="$TMPT/argv.log"; mkdir -p "$FER"
mk_stub() { # NOME : grava o argv (sem ambiente) e chama o real
  local real; real="$(PATH=/usr/bin:/bin command -v "$1")"
  printf '#!/bin/bash\nprintf "%%s %%s\\n" "%s" "$*" >>"%s"\nexec "%s" "$@"\n' "$1" "$ARGV" "$real" >"$FER/$1"; chmod 755 "$FER/$1"
}
for t in openssl chmod stat mv sync mktemp tr printf; do mk_stub "$t"; done
limpa; : >"$ARGV"; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc 0 "geracao com stubs que gravam o argv"
assert_eq 1 "$([[ $(wc -l <"$ARGV") -ge 10 ]] && echo 1 || echo 0)" "controle: o registro de argv ve as chamadas"
ACHOU=0; while IFS= read -r v; do grep -qF -- "$v" "$ARGV" && ACHOU=1; done < <(todos_valores); assert_eq 0 "$ACHOU" "nenhum valor de segredo em ARGV de comando externo"
printf '#!/bin/bash\nexit 1\n' >"$FER/openssl"; chmod 755 "$FER/openssl"
limpa; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "openssl que falha"; assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "openssl falho: NADA escrito (nem vazio, nem temporario)"
printf '#!/bin/bash\nprintf "abc\\n"\n' >"$FER/openssl"
limpa; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "openssl devolve valor curto"; assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "valor curto: nada escrito"
printf '#!/bin/bash\nif [[ $1 == rand && $2 == -hex ]]; then printf "%%0*d\\n" $((2*$3)) 7; else exec /usr/bin/openssl "$@"; fi\n' >"$FER/openssl"
limpa; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "openssl determinista repete valores: refuse"; assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "valores repetidos: nada escrito"
mk_stub openssl
# mv falha na N-esima chamada: remove SO o criado nesta execucao e diz qual faltou
mv_falha() { # N
  printf '#!/bin/bash\nn=$(cat "%s/mvn" 2>/dev/null || echo 0); n=$((n+1)); echo $n >"%s/mvn"\nif [[ $n == %s ]]; then exit 1; fi\nexec /usr/bin/mv "$@"\n' "$TMPT" "$TMPT" "$1" >"$FER/mv"; chmod 755 "$FER/mv"; rm -f "$TMPT/mvn"
}
for n in 2 4; do
  limpa; mv_falha $n; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "mv #$n falha"
  assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "mv #$n falho: arquivos criados nesta execucao REMOVIDOS e nenhum temporario"
  assert_contem "$RUN_OUT" 'FALHA ao gravar' "diz qual arquivo faltou"
done
# S-E2P-3 (item 7): falha SEM alheio emite 'FALHA ao gravar' e NAO acusa PRESERVADO (uma asserção composta: positivo e negativo)
limpa; mv_falha 2; seg INSTALADOR_FERRAMENTAS="$FER"
assert_eq 1 "$([[ $RUN_OUT == *'FALHA ao gravar'* && $RUN_OUT != *PRESERVADO* ]] && echo 1 || echo 0)" "S-E2P-3: falha sem alheio diz FALHA ao gravar e NAO acusa PRESERVADO"
# arquivo que ja existia nao e tocado quando outro mv falha: so existe o sem-conjunto (misto) -> recusa antes; aqui, preexistente criado no meio
limpa; mv_falha 3; seg INSTALADOR_FERRAMENTAS="$FER"; assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "mv #3 falho: limpo"
rm -f "$FER/mv"; mk_stub mv
# ordem por arquivo: chmod ANTES da checagem de dono (stat) ANTES do mv
limpa; : >"$ARGV"; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc 0 "geracao para conferir a ordem"
PC="$(grep -n '^chmod 600 .*/\.api\.env\.' "$ARGV" | head -1 | cut -d: -f1)"; PS="$(grep -n '^stat -c %u -- .*/\.api\.env\.' "$ARGV" | head -1 | cut -d: -f1)"; PM="$(grep -n '^mv -T -n -- .*/\.api\.env\.' "$ARGV" | head -1 | cut -d: -f1)"
assert_eq 1 "$([[ -n $PC && -n $PS && -n $PM && $PC -lt $PS && $PS -lt $PM ]] && echo 1 || echo 0)" "ordem: chmod < conferencia de dono < mv (linhas $PC $PS $PM)"
assert_eq 4 "$(grep -c '^mv' "$ARGV")" "um mv por arquivo (4)"

# ---- usuario e opcoes ----
limpa
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app 'nao_existe_xyz' --segredos-dir "$SD"; assert_rc_diferente_de_zero "usuario inexistente"; assert_contem "$RUN_OUT" 'nao cria usuario' "diz que nao cria usuario"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app 'x;y' --segredos-dir "$SD"; assert_rc_diferente_de_zero "usuario com ; recusado"; assert_nao_contem "$RUN_OUT" 'x;y' "valor recusado nao e ecoado"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app root --segredos-dir "$SD"; assert_rc_diferente_de_zero "usuario diferente de quem executa (ou root) recusa"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --senha abc; assert_rc 2 "nao existe opcao para senha por argumento"; assert_nao_contem "$RUN_OUT" 'abc' "o valor nao e ecoado"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app; assert_rc 2 "opcao sem valor"; assert_contem "$RUN_OUT" 'exige um valor' "mensagem clara"
run bash "$RAIZ/install.sh" segredos; assert_rc_diferente_de_zero "sem os ganchos de teste o diretorio padrao (/etc/ciocircle) nao existe aqui"
assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "nada escrito nos casos de recusa"
# ---- L-E-A: sinal no meio da escrita (INT, TERM, HUP) remove os temporarios e o criado NESTA execucao; o que ja existia fica ----
# (driver em python: um job de fundo do bash herda INT ignorado; aqui o filho nasce com os sinais no padrao)
sinal_no_meio() { # SINAL : roda o segredos com um sync que BLOQUEIA, espera, manda o sinal e imprime "rc=N"
  python3 -I - "$1" "$TMPT" "$FER" "$RAIZ" "$USR" "$SD" "$ETC" <<'PYDRV'
import os, signal, subprocess, sys, time
sig, tmpt, fer, raiz, usr, sd, etc = sys.argv[1:8]
marca = os.path.join(tmpt, "bloqueado")
if os.path.exists(marca): os.remove(marca)
env = dict(os.environ, INSTALADOR_TESTE="1", INSTALADOR_PREFIXO_PERMITIDO=etc + "/ciocircle/", INSTALADOR_PAIS_ATE=tmpt,
           INSTALADOR_UID_PAIS=str(os.getuid()), INSTALADOR_FSTIPO="ext4", INSTALADOR_FERRAMENTAS=fer)
def padrao():
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP): signal.signal(s, signal.SIG_DFL)
p = subprocess.Popen(["bash", raiz + "/install.sh", "segredos", "--usuario-app", usr, "--segredos-dir", sd], env=env, preexec_fn=padrao,
                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
for _ in range(200):
    if os.path.exists(marca): break
    time.sleep(0.1)
os.kill(p.pid, getattr(signal, "SIG" + sig))
try:
    os.killpg(p.pid, signal.SIGTERM) if sig == "KILLGRP" else None
except Exception: pass
# o bash so roda o trap quando o filho em primeiro plano (o sync que dorme) termina: encerra so os filhos DELE
subprocess.run(["pkill", "-TERM", "-P", str(p.pid)])
try: out = p.communicate(timeout=20)[0].decode()
except subprocess.TimeoutExpired: p.kill(); out = "TIMEOUT"
print("marca=%d rc=%s" % (os.path.exists(marca), p.returncode)); print(out)
PYDRV
}
printf '#!/bin/bash\n: >"%s/bloqueado"\nexec sleep 30\n' "$TMPT" >"$FER/sync"; chmod 755 "$FER/sync"
for SIG in INT TERM HUP; do
  limpa
  run sinal_no_meio "$SIG"
  assert_contem "$RUN_OUT" 'marca=1' "$SIG: o processo chegou ao meio da escrita (temporarios existiam)"
  assert_contem "$RUN_OUT" 'interrompido' "$SIG: mensagem de limpeza, sem valor"
  assert_nao_contem "$RUN_OUT" 'PRESERVADO' "$SIG: S-E2P-3: nada foi preservado, a mensagem nao acusa PRESERVADO"
  assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "$SIG: nenhum temporario nem arquivo restou"
done
# controle positivo: SEM o trap (mutante), o mesmo cenario deixa o temporario (provado no mutante M284)
# o que JA existia nao e tocado pelo sinal: um arquivo alheio no diretorio sobrevive
limpa; printf 'ALHEIO=1\n' >"$SD/leia-me.txt"; chmod 600 "$SD/leia-me.txt"
run sinal_no_meio TERM
assert_eq "leia-me.txt" "$(ls -A "$SD")" "sinal: so o arquivo alheio ficou"
rm -f "$FER/sync"; mk_stub sync; limpa

# ---- L-E-H: b64u com palavra recusada pela politica da API e REGERADO ----
CNT="$TMPT/cnt"
run env CNT="$CNT" bash -c 'source "$1/lib/segredos.sh"; : >"$CNT"
openssl() { echo x >>"$CNT"; if [[ $(wc -l <"$CNT") -eq 1 ]]; then printf "%s\n" "AAAAAAAAAAAAAAAAAAdefaultAAAAAAAAAAAAAAAAAA="; else printf "%s\n" "Zm9vYmFyYmF6cXV4MTIzNDU2Nzg5MGFiY2RlZmdoaWp="; fi; }
seg_gen_b64u; echo "rc=$? $(wc -l <"$CNT") $GEN"' _ "$RAIZ"
assert_contem "$RUN_OUT" 'rc=0 2 Zm9v' "regerou uma vez e usou o valor limpo"
run env CNT="$CNT" bash -c 'source "$1/lib/segredos.sh"; : >"$CNT"; openssl() { echo x >>"$CNT"; printf "%s\n" "AAAAAAAAAAAAAAAAAAsecretAAAAAAAAAAAAAAAAAAA="; }; seg_gen_b64u; echo "rc=$? $(wc -l <"$CNT")"' _ "$RAIZ"
assert_contem "$RUN_OUT" 'rc=1 8' "palavra recusada sempre: desiste apos 8 tentativas, sem valor"

# ---- S-E-14: o nome do banco sai SO do perfil (hml = ciocircle_hml, prod = ciocircle_prod); sem opcao para outro nome ----
segp() { run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
limpa; segp --perfil prod; assert_rc 0 "perfil prod gera"
DBP="$(valor db.env APP_DB_PASSWORD)"
for k in DATABASE_URL QUEUE_DATABASE_URL CACHE_DATABASE_URL CABLE_DATABASE_URL; do
  assert_contem "$(valor api.env $k)" "postgres://ciocircle:$DBP@db:5432/ciocircle_prod" "prod: $k usa ciocircle_prod"
  assert_nao_contem "$(valor api.env $k)" 'ciocircle_hml' "prod: $k nao tem o nome da hml"
done
segp --perfil prod; assert_rc 0 "prod: conjunto completo confere no MESMO perfil (nada a fazer)"
segp; assert_rc_diferente_de_zero "mistura perfil x URL existente: o conjunto de prod NAO confere no perfil padrao (hml)"; assert_contem "$RUN_OUT" 'Perfil em uso: hml (banco ciocircle_hml)' "diz o perfil em uso (a causa mais provavel)"
segp --perfil hml; assert_rc_diferente_de_zero "idem com --perfil hml explicito"
limpa; segp --perfil hml; assert_rc 0 "perfil hml gera"
for k in DATABASE_URL QUEUE_DATABASE_URL CACHE_DATABASE_URL CABLE_DATABASE_URL; do assert_contem "$(valor api.env $k)" '/ciocircle_hml' "hml: $k usa ciocircle_hml"; done
segp --perfil prod; assert_rc_diferente_de_zero "URL do OUTRO perfil recusada (conjunto de hml sob --perfil prod)"
segp; assert_rc 0 "padrao = hml: confere o conjunto de hml"
segp --perfil staging; assert_rc 2 "perfil fora da lista recusado"; assert_contem "$RUN_OUT" 'perfil invalido' "mensagem"
segp --perfil PROD; assert_rc 2 "perfil e exato (PROD maiusculo recusado)"
segp --perfil; assert_rc 2 "--perfil sem valor"
segp --base-banco ciocircle_x; assert_rc 2 "nao existe --base-banco (o nome sai so do perfil)"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD" --perfil prod; assert_contem "$RUN_OUT" 'perfil: prod (banco ciocircle_prod)' "preflight mostra o perfil e o nome do banco"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD"; assert_contem "$RUN_OUT" 'perfil: hml (banco ciocircle_hml)' "preflight padrao: hml"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD" --perfil dev; assert_rc 2 "preflight: perfil fora da lista recusado"
limpa

# ---- M-V2-1 (Decisao 180 item 6): no perfil prod o envio real fica DESLIGADO; MAIL_REAL_DELIVERY (mesmo vazio) e HUB_AMBIENTE=homologacao sao invalidos ----
prodseg() { run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
for perfil in prod hml; do
  limpa; prodseg --perfil $perfil; assert_rc 0 "$perfil: gera"
  prodseg --perfil $perfil; assert_rc 0 "$perfil: sem as chaves de envio real confere"
done
limpa; prodseg --perfil prod >/dev/null
cp "$SD/api.env" "$SD/.api.env.base"
printf 'MAIL_REAL_DELIVERY=\n' >>"$SD/api.env"
prodseg --perfil prod; assert_rc 1 "prod: MAIL_REAL_DELIVERY presente e VAZIO recusa (segredos)"; assert_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY' "cita o NOME"; assert_contem "$RUN_OUT" 'Decisao 180' "cita a Decisao 180"; assert_nao_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY=' "nunca o valor"
printf 'MAIL_REAL_DELIVERY=homologacao\n' >"$SD/.x"; cp "$SD/.api.env.base" "$SD/api.env"; cat "$SD/.x" >>"$SD/api.env"; rm -f "$SD/.x"
prodseg --perfil prod; assert_rc 1 "prod: MAIL_REAL_DELIVERY=homologacao recusa (segredos)"
cp "$SD/.api.env.base" "$SD/api.env"; printf 'HUB_AMBIENTE=homologacao\n' >>"$SD/api.env"
prodseg --perfil prod; assert_rc 1 "prod: HUB_AMBIENTE=homologacao recusa (segredos)"; assert_contem "$RUN_OUT" 'HUB_AMBIENTE' "cita o NOME"; assert_nao_contem "$RUN_OUT" 'HUB_AMBIENTE=homologacao' "nunca o valor"
cp "$SD/.api.env.base" "$SD/api.env"; printf 'HUB_AMBIENTE=production\n' >>"$SD/api.env"
prodseg --perfil prod; assert_rc 0 "prod: HUB_AMBIENTE com outro valor nao reprova"
# o lado hml segue aceitando (nada muda): so e recusado pelas regras proprias do envio real, nunca pela do prod
limpa; prodseg --perfil hml >/dev/null; printf 'HUB_AMBIENTE=homologacao\n' >>"$SD/api.env"
prodseg --perfil hml; assert_rc 0 "hml: HUB_AMBIENTE=homologacao continua valendo"
printf 'MAIL_REAL_DELIVERY=\n' >>"$SD/api.env"
prodseg --perfil hml; assert_rc 1 "hml: MAIL_REAL_DELIVERY vazio segue recusado pelas regras do envio real (nao pela do prod)"; assert_nao_contem "$RUN_OUT" 'Decisao 180' "hml nao cita a regra do prod"
limpa
# L-V2-2: o arquivo e registrado para a limpeza ANTES do mv (ordem no codigo)
LR="$(grep -n '^      SEG_LIMPAR_MOV+=' "$RAIZ/lib/segredos.sh" | head -1 | cut -d: -f1)"; LM="$(grep -n '^      if ! mv -T -n --' "$RAIZ/lib/segredos.sh" | head -1 | cut -d: -f1)"
assert_eq 1 "$([[ -n $LR && -n $LM && $LR -lt $LM ]] && echo 1 || echo 0)" "registro da limpeza vem ANTES do mv"

# ---- S-6 e L-EQ-8 (E2, L-12 D-1/D-2): arquivo ALHEIO que surge no meio do mv SOBREVIVE a limpeza; interrupcao logo apos o mv nao deixa orfao ----
# stub de mv na N-esima chamada: MODO alheio = cria o destino alheio (conteudo ALHEIO) e sai 0 SEM mover (o que o mv -n faz); alheio+sinal = idem e manda TERM ao pai;
# sinal = faz o mv de verdade e manda TERM ao pai (interrupcao entre o mv e o registro)
mv_modo() { # MODO N
  printf '#!/bin/bash\nn=$(cat "%s/mvn" 2>/dev/null || echo 0); n=$((n+1)); echo $n >"%s/mvn"\nif [[ $n == %s ]]; then\n  case %s in\n    alheio|alheio_sinal) for d; do :; done; printf ALHEIO >"$d"; chmod 640 "$d"; [[ %s == alheio_sinal ]] && kill -TERM $PPID; exit 0 ;;\n    link) for d; do :; done; t=${@: -2:1}; ln -s "$t" "$d"; exit 0 ;;\n    sinal) /usr/bin/mv "$@"; kill -TERM $PPID; exit 0 ;;\n  esac\nfi\nexec /usr/bin/mv "$@"\n' "$TMPT" "$TMPT" "$2" "$1" "$1" >"$FER/mv"; chmod 755 "$FER/mv"; rm -f "$TMPT/mvn"
}
NOME_ALHEIO=(x api.env db.env garage.env)
for n in 1 3; do
  limpa; mv_modo alheio $n; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "S-6: mv #$n encontra destino alheio: falha"
  assert_eq 1 "$(find "$SD" -mindepth 1 | wc -l)" "S-6 (falha #$n): so o arquivo ALHEIO resta (o criado nesta execucao foi removido, o alheio nao)"
  assert_eq "$(printf ALHEIO | sha256sum | cut -d' ' -f1) 640 $USR" "$(sha256sum "$SD"/*.env | cut -d' ' -f1) $(stat -c '%a %U' "$SD"/*.env)" "S-6 (falha #$n): o arquivo alheio esta INTACTO (sha256, modo 0640 e dono)"
  SUF="${RUN_OUT#*PRESERVADO}"
  assert_contem "$RUN_OUT" 'PRESERVADO' "S-E2P-3 (falha #$n): a mensagem acusa PRESERVADO"
  assert_contem "$SUF" "${NOME_ALHEIO[$n]}" "S-E2P-3 (falha #$n): o sufixo diz o NOME esperado do alheio (${NOME_ALHEIO[$n]})"
  assert_nao_contem "$RUN_OUT" 'ALHEIO' "S-E2P-3 (falha #$n): o conteudo ALHEIO nao aparece na saida (so nomes)"
  if [[ $n == 3 ]]; then assert_nao_contem "$SUF" 'api.env' "S-E2P-3 (n=3): api.env (limpo) NAO esta no PRESERVADO"; assert_nao_contem "$SUF" 'db.env' "S-E2P-3 (n=3): db.env (limpo) NAO esta no PRESERVADO"; fi
done
limpa; mv_modo alheio_sinal 2; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc 130 "S-6: sinal com destino alheio: interrompido (130)"
SUF="${RUN_OUT#*PRESERVADO}"; assert_contem "$RUN_OUT" 'PRESERVADO' "S-E2P-3 (sinal): acusa PRESERVADO"; assert_contem "$SUF" 'db.env' "S-E2P-3 (sinal): o sufixo diz o NOME do alheio (db.env)"; assert_nao_contem "$RUN_OUT" 'ALHEIO' "S-E2P-3 (sinal): o conteudo ALHEIO nao aparece"; assert_nao_contem "$SUF" 'api.env' "S-E2P-3 (sinal): api.env (limpo) NAO esta no PRESERVADO"
assert_eq 1 "$(find "$SD" -mindepth 1 | wc -l)" "S-6 (sinal): so o ALHEIO resta"; assert_eq "$(printf ALHEIO | sha256sum | cut -d' ' -f1) 640 $USR" "$(sha256sum "$SD"/*.env | cut -d' ' -f1) $(stat -c '%a %U' "$SD"/*.env)" "S-6 (sinal): o alheio esta INTACTO (sha256, modo 0640 e dono)"
# destino alheio que e um LINK para o nosso temporario (stat -L daria o mesmo inode): o link SOBREVIVE (nao e arquivo regular nosso)
limpa; mv_modo link 1; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "S-6: destino alheio e um link: falha"
assert_contem "$RUN_OUT" 'PRESERVADO' "S-E2P-3 (link): acusa PRESERVADO"; assert_contem "${RUN_OUT#*PRESERVADO}" 'api.env' "S-E2P-3 (link): o sufixo diz o NOME do link (api.env)"
assert_eq 1 "$(find "$SD" -mindepth 1 -type l | wc -l)" "S-6 (link): o LINK alheio sobreviveu"
limpa; mv_modo sinal 2; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc 130 "L-EQ-8: sinal logo apos o mv #2: interrompido (130)"
assert_nao_contem "$RUN_OUT" 'PRESERVADO' "S-E2P-3 (L-EQ-8): nada preservado, nao acusa PRESERVADO"
assert_eq 0 "$(find "$SD" -mindepth 1 | wc -l)" "L-EQ-8 (comportamental): o arquivo movido ANTES do registro nao fica orfao (nada resta)"
rm -f "$FER/mv"; mk_stub mv; limpa

# stat que FALHA no destino durante a limpeza = nao e provado que e nosso = NAO apaga (o 1o arquivo criado por esta execucao fica; o temporario do que falhou some)
printf '#!/bin/bash\nif [[ $2 == %%i ]] && [[ $(basename "${@: -1}") != .* ]]; then exit 1; fi\nexec /usr/bin/stat "$@"\n' >"$FER/stat"; chmod 755 "$FER/stat"
limpa; mv_falha 2; seg INSTALADOR_FERRAMENTAS="$FER"; assert_rc_diferente_de_zero "S-6: mv #2 falha com o stat do destino falhando"
SUF="${RUN_OUT#*PRESERVADO}"; assert_contem "$RUN_OUT" 'PRESERVADO' "S-E2P-3 (stat falha): acusa PRESERVADO"; assert_contem "$SUF" 'api.env' "S-E2P-3 (stat falha): o sufixo diz o NOME do 1o arquivo (api.env)"; assert_nao_contem "$SUF" 'db.env' "S-E2P-3 (stat falha): db.env (o que falhou, sem destino) NAO esta no PRESERVADO"
assert_eq 1 "$(find "$SD" -mindepth 1 | wc -l)" "S-6 (stat falha): NAO apagou o que nao pode provar (resta so o 1o arquivo, sem temporarios)"
rm -f "$FER/stat"; mk_stub stat; rm -f "$FER/mv"; mk_stub mv

resumo
