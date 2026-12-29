#!/usr/bin/env bash
# fatia A2.2 (D188; D195/D197/D199/D200): envio ABERTO da homologacao. MAIL_REAL_FROM tambem em hml.ciocircle.com.br; MAIL_REAL_RECIPIENT_SCOPE (so hml+real, so any-homologacao);
# HML_PURGE_CONFIRMED (so hml, so sim); MAIL_REAL_DAILY_CAP >= 10 no modo aberto; tetos diarios por IP (2 ENV, 1..1000; 3 e 10 gravados na hml ao CRIAR o api.env). So NOMES nas mensagens.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
USR="$(id -un)"; ETC="$TMPT/etc"; SD="$ETC/ciocircle/secrets"
mkdir -p "$SD"; chmod 755 "$ETC" "$ETC/ciocircle"; chmod 700 "$SD"
TE=(INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_PERMITIDO=$ETC/ciocircle/" "INSTALADOR_PAIS_ATE=$TMPT" "INSTALADOR_UID_PAIS=$(id -u)" INSTALADOR_FSTIPO=ext4)
ENT="$TMPT/email-entrada"
seg() { run env "${TE[@]}" "INSTALADOR_EMAIL_ENTRADA=$ENT" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
limpa() { find "$SD" -mindepth 1 -delete; }
conta() { grep -c -x -- "$1" "$SD/api.env"; }
# unidade: chama a funcao pura/validador com o perfil e o modo dados; imprime rc= e a saida (so nomes)
u() { /bin/bash -c 'source "$1/lib/segleitura.sh"; SEG_PERFIL=$2; SEG_EMAIL_MODO=$3; shift 3; declare -A A=(); for kv in "$@"; do A[${kv%%=*}]=${kv#*=}; done; seg_aberto A; echo "rc=$?"' _ "$RAIZ" "$@" 2>&1; }

# ---- (1) funcoes puras ----
f() { /bin/bash -c 'source "$1/lib/segleitura.sh"; SEG_PERFIL=${P-hml}; "$2" "$3"' _ "$RAIZ" "$@" >/dev/null 2>&1 && echo ok || echo no; }
fp() { P=prod f "$@"; }
AT='@'
for v in "hub${AT}ciocircle.com.br" "hml${AT}ciocircle.com.br" "hub${AT}hml.ciocircle.com.br" "a.b+c-d_e${AT}hml.ciocircle.com.br"; do assert_eq ok "$(f seg_ab_from_ok "$v")" "From valido: $v"; done
for v in "hub${AT}outro.ciocircle.com.br" "hub${AT}hmlciocircle.com.br" "hub${AT}evilhml.ciocircle.com.br" "hub${AT}hml.hml.ciocircle.com.br" "hub${AT}hml.ciocircle.com.br.x" "Hub${AT}hml.ciocircle.com.br" "hub${AT}HML.ciocircle.com.br" "hub${AT}hml.ciocircle.com" " hub${AT}hml.ciocircle.com.br" "hub${AT}hml.ciocircle.com.br " "${AT}hml.ciocircle.com.br" "hub${AT}example.test" ""; do assert_eq no "$(f seg_ab_from_ok "$v")" "From invalido: '$v'"; done
assert_eq no "$(f seg_ab_from_ok $'hub@hml.ciocircle.com.br\nx')" "From com quebra de linha recusado"
assert_eq ok "$(fp seg_ab_from_ok "hub${AT}ciocircle.com.br")" "prod: From no dominio raiz vale"
for v in "hub${AT}hml.ciocircle.com.br" "a.b${AT}hml.ciocircle.com.br"; do assert_eq no "$(fp seg_ab_from_ok "$v")" "prod: From em hml. recusado (producao nunca herda o subdominio): $v"; done
assert_eq no "$(P='' f seg_ab_from_ok "hub${AT}hml.ciocircle.com.br")" "perfil vazio: subdominio recusado (so vale com hml explicito)"
assert_eq ok "$(f seg_ab_scope_ok any-homologacao)" "SCOPE literal exato"
for v in "" " any-homologacao" "any-homologacao " Any-Homologacao ANY-HOMOLOGACAO any any-homologacao2 aberto; do assert_eq no "$(f seg_ab_scope_ok "$v")" "SCOPE invalido: '$v'"; done
assert_eq ok "$(f seg_ab_purge_ok sim)" "PURGE literal exato"
for v in "" " sim" "sim " Sim SIM nao true 1; do assert_eq no "$(f seg_ab_purge_ok "$v")" "PURGE invalido: '$v'"; done
for v in 1 3 10 19 20 99 100 999 1000; do assert_eq ok "$(f seg_ab_teto_ok "$v")" "teto valido: $v"; done
for v in "" 0 00 01 001 1001 1e3 0x10 010 1_0 +5 -1 " 5" "5 " 3.0 abc; do assert_eq no "$(f seg_ab_teto_ok "$v")" "teto invalido: '$v'"; done

# ---- (2) seg_aberto: perfis, modos, literais, tetos, cap ----
T3=(MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3 MAIL_TRIGGER_DAILY_CODE_PER_IP=10)
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao "${T3[@]}" MAIL_REAL_DAILY_CAP=50 HML_PURGE_CONFIRMED=sim HUB_AMBIENTE=homologacao); assert_contem "$r" 'rc=0' "hml+real aberto completo passa"
r=$(u hml real); assert_contem "$r" 'rc=0' "hml+real fechado (sem as variaveis novas) passa: tetos e purge opcionais"
r=$(u hml mailpit "${T3[@]}"); assert_contem "$r" 'rc=0' "hml+mailpit com os 2 tetos validos passa"
r=$(u hml mailpit MAIL_REAL_RECIPIENT_SCOPE=any-homologacao); assert_contem "$r" 'rc=1' "SCOPE em mailpit recusa"; assert_contem "$r" 'MAIL_REAL_RECIPIENT_SCOPE' "cita o NOME"
for v in "" Any-Homologacao " any-homologacao" aberto; do r=$(u hml real "MAIL_REAL_RECIPIENT_SCOPE=$v" "${T3[@]}"); assert_contem "$r" 'rc=1' "SCOPE invalido '$v' recusa"; assert_contem "$r" 'MAIL_REAL_RECIPIENT_SCOPE' "cita o NOME"; if [[ -n $v && $v != *any-homologacao* ]]; then assert_nao_contem "$r" "$v" "nao ecoa o valor"; fi; done
for v in "" Sim SIM "sim " nao; do r=$(u hml real "HML_PURGE_CONFIRMED=$v"); assert_contem "$r" 'rc=1' "PURGE invalido '$v' recusa"; assert_contem "$r" 'HML_PURGE_CONFIRMED' "cita o NOME"; done
r=$(u hml mailpit HML_PURGE_CONFIRMED=sim HUB_AMBIENTE=homologacao); assert_contem "$r" 'rc=0' "PURGE=sim com HUB_AMBIENTE=homologacao vale tambem em hml+mailpit"
r=$(u hml mailpit HML_PURGE_CONFIRMED=sim); assert_contem "$r" 'rc=1' "C-P3-1: PURGE sem HUB_AMBIENTE recusa (a API nao sobe)"; assert_contem "$r" 'HUB_AMBIENTE' "cita o NOME que falta"
r=$(u hml mailpit HML_PURGE_CONFIRMED=sim HUB_AMBIENTE=producao); assert_contem "$r" 'rc=1' "C-P3-1: PURGE com HUB_AMBIENTE=producao recusa"; assert_nao_contem "$r" 'producao' "nao ecoa o valor"
for v in "" Homologacao HOMOLOGACAO "homologacao " " homologacao" homologação; do
  r=$(u hml mailpit HML_PURGE_CONFIRMED=sim "HUB_AMBIENTE=$v"); assert_contem "$r" 'rc=1' "V3-1: PURGE com HUB_AMBIENTE='$v' recusa (comparacao exata)"; assert_contem "$r" 'HUB_AMBIENTE' "cita o NOME"
done
r=$(u hml real HML_PURGE_CONFIRMED= HUB_AMBIENTE=homologacao); assert_contem "$r" 'rc=1' "PURGE vazio e invalido mesmo com HUB_AMBIENTE certo"
r=$(u hml mailpit HUB_AMBIENTE=producao); assert_contem "$r" 'rc=0' "sem PURGE o HUB_AMBIENTE nao e exigido por esta regra (o instalador nao o escreve)"
r=$(u prod "" MAIL_REAL_RECIPIENT_SCOPE=any-homologacao); assert_contem "$r" 'rc=1' "prod + SCOPE recusa"; assert_contem "$r" 'MAIL_REAL_RECIPIENT_SCOPE' "cita o NOME"
r=$(u prod "" HML_PURGE_CONFIRMED=sim); assert_contem "$r" 'rc=1' "prod + PURGE recusa"; assert_contem "$r" 'HML_PURGE_CONFIRMED' "cita o NOME"
r=$(u prod "" MAIL_REAL_RECIPIENT_SCOPE= HML_PURGE_CONFIRMED=); assert_contem "$r" 'rc=1' "prod + as duas VAZIAS (presentes) recusa"
r=$(u prod ""); assert_contem "$r" 'rc=0' "prod sem nada: passa (tetos ausentes = padrao da API)"
r=$(u prod "" MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=1000 MAIL_TRIGGER_DAILY_CODE_PER_IP=1); assert_contem "$r" 'rc=0' "prod aceita 1000 e 1"
r=$(u prod "" MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=1001); assert_contem "$r" 'rc=1' "prod recusa 1001"; assert_contem "$r" 'MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP' "cita o NOME"
for v in "" 0 01 1e3 0x10 1_0 " 5" -1; do r=$(u prod "" "MAIL_TRIGGER_DAILY_CODE_PER_IP=$v"); assert_contem "$r" 'rc=1' "teto de codigo '$v' recusa"; assert_contem "$r" 'MAIL_TRIGGER_DAILY_CODE_PER_IP' "cita o NOME"; case $v in 0x10|1e3) assert_nao_contem "$r" "$v" "nao ecoa o valor do teto";; esac; done
# modo aberto: tetos OBRIGATORIOS, Participe <= 19, codigo <= 10, cap >= 10
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao MAIL_TRIGGER_DAILY_CODE_PER_IP=10); assert_contem "$r" 'rc=1' "aberto sem o teto do Participe recusa"; assert_contem "$r" 'MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP' "cita o NOME"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3); assert_contem "$r" 'rc=1' "aberto sem o teto do codigo recusa"; assert_contem "$r" 'MAIL_TRIGGER_DAILY_CODE_PER_IP' "cita o NOME"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao); assert_contem "$r" 'rc=1' "aberto sem nenhum teto recusa"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=19 MAIL_TRIGGER_DAILY_CODE_PER_IP=10); assert_contem "$r" 'rc=0' "aberto: Participe 19 e codigo 10 passam (limites)"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=20 MAIL_TRIGGER_DAILY_CODE_PER_IP=10); assert_contem "$r" 'rc=1' "aberto: Participe 20 recusa (herdaria o padrao)"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3 MAIL_TRIGGER_DAILY_CODE_PER_IP=11); assert_contem "$r" 'rc=1' "aberto: codigo 11 recusa"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao "${T3[@]}" MAIL_REAL_DAILY_CAP=9); assert_contem "$r" 'rc=1' "aberto: cap 9 recusa"; assert_contem "$r" 'MAIL_REAL_DAILY_CAP' "cita o NOME"
r=$(u hml real MAIL_REAL_RECIPIENT_SCOPE=any-homologacao "${T3[@]}" MAIL_REAL_DAILY_CAP=10); assert_contem "$r" 'rc=0' "aberto: cap 10 passa (limite)"
r=$(u hml real "${T3[@]}" MAIL_REAL_DAILY_CAP=9); assert_contem "$r" 'rc=0' "fechado: cap 9 continua valido (a regra >= 10 e do modo aberto)"

# ---- (3) criacao do api.env: hml grava 3 e 10 SO ao criar; prod nao grava; nunca sobrescreve o operador ----
limpa; seg --perfil hml; assert_rc 0 "hml gera"
assert_eq 1 "$(conta 'MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP=3')" "hml: teto do Participe = 3"; assert_eq 1 "$(conta 'MAIL_TRIGGER_DAILY_CODE_PER_IP=10')" "hml: teto do codigo = 10"
seg --perfil hml; assert_rc 0 "reexecucao"; assert_eq 2 "$(grep -c '^MAIL_TRIGGER_DAILY_' "$SD/api.env")" "reexecucao nao duplica"
K=MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP; sed "s/^$K=3\$/$K=7/" "$SD/api.env" >"$TMPT/api.novo" && cat "$TMPT/api.novo" >"$SD/api.env"
seg --perfil hml; assert_rc 0 "reexecucao com valor do operador"; assert_eq 1 "$(conta "$K=7")" "valor do operador (7) NAO e sobrescrito"
limpa; seg --perfil prod; assert_rc 0 "prod gera"; assert_eq 0 "$(grep -c '^MAIL_TRIGGER_DAILY_' "$SD/api.env")" "prod: nenhuma linha de teto (padrao da API)"
assert_eq 0 "$(grep -c -e 'MAIL_REAL_RECIPIENT_SCOPE' -e 'HML_PURGE_CONFIRMED' "$SD/api.env")" "prod: sem SCOPE nem PURGE"
limpa; seg --perfil hml; assert_eq 0 "$(grep -c -e '^MAIL_REAL_RECIPIENT_SCOPE' -e '^HML_PURGE_CONFIRMED' "$SD/api.env")" "hml: o instalador NAO escreve SCOPE nem PURGE (so o operador, por decisao)"

# ---- (4) pelo instalador: o From em hml.ciocircle.com.br vale; o aberto sem os tetos nao ----
OP=(AWS_ACCESS_KEY_ID=GK0123456789abcdef0123456789 AWS_SECRET_ACCESS_KEY=0123456789abcdef0123456789abcdef0123456789abcdef AWS_S3_BUCKET=hub-bucket  # gitleaks:allow
    "DEVISE_MAILER_SENDER=Hub Teste <hub${AT}ciocircle.com.br>" "INVITATION_MAIL_FROM=hub${AT}ciocircle.com.br" INVITATION_RECIPIENT_DOMAINS=ciocircle.com.br "SUPER_ADMIN_EMAILS=adm1${AT}ciocircle.com.br,adm2${AT}ciocircle.com.br")
bloco() { printf '%s\n' "${OP[@]}" MAIL_REAL_DELIVERY=homologacao HUB_AMBIENTE=homologacao MAIL_REAL_SMTP_HOST=smtp.zeptomail.com MAIL_REAL_SMTP_PORT=587 MAIL_REAL_SMTP_USERNAME=usuario-ficticio \
  MAIL_REAL_SMTP_PASSWORD=SENHA-FICTICIA-NAO-USAR-0000 "MAIL_REAL_FROM=$1" "MAIL_REAL_RECIPIENT_ADDRESSES=po${AT}ciocircle.com.br" APP_PUBLIC_URL=https://hml.exemplo.test >>"$SD/api.env"; }  # gitleaks:allow
real() { printf 'EMAIL REAL\n' >"$ENT"; limpa; seg --perfil hml --email real; bloco "$1"; }
real "hml${AT}hml.ciocircle.com.br"; seg --perfil hml; assert_rc 0 "real com From em hml.ciocircle.com.br passa"
real "hml${AT}outro.ciocircle.com.br"; seg --perfil hml; assert_rc_diferente_de_zero "From em outro subdominio recusa"; assert_contem "$RUN_OUT" 'MAIL_REAL_FROM' "cita o NOME"; assert_nao_contem "$RUN_OUT" 'outro.ciocircle' "nao ecoa o valor"
real "hml${AT}ciocircle.com.br"; seg --perfil hml; assert_rc 0 "From no dominio raiz continua valendo"
real "hml${AT}ciocircle.com.br"; printf '%s\n' MAIL_REAL_RECIPIENT_SCOPE=any-homologacao >>"$SD/api.env"; seg --perfil hml; assert_rc 0 "aberto com os tetos gerados (3 e 10): passa"
sed '/^MAIL_TRIGGER_DAILY_CODE_PER_IP=/d' "$SD/api.env" >"$TMPT/api.novo" && cat "$TMPT/api.novo" >"$SD/api.env"; seg --perfil hml
assert_rc_diferente_de_zero "api.env ANTIGO (sem o teto do codigo) no modo aberto: recusa"; assert_contem "$RUN_OUT" 'MAIL_TRIGGER_DAILY_CODE_PER_IP' "cita o NOME que falta"
# o modo aberto (SCOPE) so existe no modo real, que ja exige HUB_AMBIENTE=homologacao: sem ele o instalador recusa por NOME (a API exige os 3 literais)
real "hml${AT}ciocircle.com.br"; printf '%s\n' MAIL_REAL_RECIPIENT_SCOPE=any-homologacao >>"$SD/api.env"; sed '/^HUB_AMBIENTE=/d' "$SD/api.env" >"$TMPT/api.novo" && cat "$TMPT/api.novo" >"$SD/api.env"; seg --perfil hml
assert_rc_diferente_de_zero "aberto sem HUB_AMBIENTE: recusa"; assert_contem "$RUN_OUT" 'HUB_AMBIENTE' "cita o NOME que falta"
resumo
