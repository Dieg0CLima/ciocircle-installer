#!/usr/bin/env bash
# fatia A2 (D188 §4.2): SUPER_ADMIN_EMAILS validado pela MESMA regra da API (Superadmin::EmailList; vetores em test/fixtures/superadmin-emails-casos.tsv, lidos
# tambem pelo teste de paridade do repo da API) e as 2 linhas do Mailpit GERADAS no api.env do perfil hml (nunca no prod). So enderecos FICTICIOS; nada e enviado.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
USR="$(id -un)"; ETC="$TMPT/etc"; SD="$ETC/ciocircle/secrets"
mkdir -p "$SD"; chmod 755 "$ETC" "$ETC/ciocircle"; chmod 700 "$SD"
TE=(INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_PERMITIDO=$ETC/ciocircle/" "INSTALADOR_PAIS_ATE=$TMPT" "INSTALADOR_UID_PAIS=$(id -u)" INSTALADOR_FSTIPO=ext4)
seg() { run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
limpa() { find "$SD" -mindepth 1 -delete; }
VET="$RAIZ/test/fixtures/superadmin-emails-casos.tsv"
assert_eq 1 "$([[ -s $VET ]] && echo 1 || echo 0)" "arquivo de vetores existe"

# ---- (1) funcao pura contra TODOS os vetores (ok e cada codigo de falha da API) ----
n=0; div=0
while IFS=$'\t' read -r exp cod lista; do
  [[ $exp == '#'* || -z $exp ]] && continue
  n=$((n + 1))
  if /bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/segvalores.sh"; seg_superadmin_ok "$2"' _ "$RAIZ" "$lista"; then got=ok; else got=falha; fi
  [[ $got == "$exp" ]] || { div=$((div + 1)); echo "DIVERGE: esperado=$exp obtido=$got codigo=$cod"; }
done <"$VET"
assert_eq 0 "$div" "nenhum vetor diverge ($n vetores)"
assert_eq 1 "$([[ $n -ge 25 ]] && echo 1 || echo 0)" "ha vetores suficientes ($n)"
# cada codigo de falha da API aparece em pelo menos 1 vetor (o arquivo nao e cego a nenhuma regra)
for c in list_missing list_too_short list_too_long list_empty_element list_plus_tag list_duplicate list_non_ascii list_invalid_format list_demo_domain; do
  assert_eq 1 "$(grep -c -P "^falha\t$c\t" "$VET" | awk '{print ($1>=1)?1:0}')" "vetor para $c"
done
# a lista de placeholders e a da API (conferida contra email_list.rb; a paridade automatica esta no repo da API)
assert_eq "example.com example.net example.org exemplo.com.br corp.dev" "$(/bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/segvalores.sh"; echo "${SEG_SA_DOMINIOS[*]}"' _ "$RAIZ")" "dominios placeholder = Superadmin::EmailList::PRODUCTION_DOMAINS"
assert_eq "test example invalid localhost local" "$(/bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/segvalores.sh"; echo "${SEG_SA_TLDS[*]}"' _ "$RAIZ")" "TLDs placeholder = PLACEHOLDER_TLDS"

# ---- (2) pelo instalador: o api.env do operador com lista INVALIDA e recusado, citando so o NOME ----
OP=(AWS_ACCESS_KEY_ID=GK0123456789abcdef0123456789 AWS_SECRET_ACCESS_KEY=0123456789abcdef0123456789abcdef0123456789abcdef AWS_S3_BUCKET=hub-bucket  # gitleaks:allow
    "DEVISE_MAILER_SENDER=Hub Teste <hub@ciocircle.com.br>" INVITATION_MAIL_FROM=hub@ciocircle.com.br INVITATION_RECIPIENT_DOMAINS=ciocircle.com.br)
opera() { local x; for x in "${OP[@]}"; do printf '%s\n' "$x" >>"$SD/api.env"; done; printf '%s\n' "SUPER_ADMIN_EMAILS=$1" >>"$SD/api.env"; }
limpa; seg; assert_rc 0 "gera o conjunto"; opera 'adm1@ciocircle.com.br,adm2@ciocircle.com.br'; seg; assert_rc 0 "lista valida passa"
for ruim in 'adm1@ciocircle.com.br' 'adm1@ciocircle.com.br,adm2@example.test' 'adm1+x@ciocircle.com.br,adm2@ciocircle.com.br' 'adm1@ciocircle.com.br,ADM1@ciocircle.com.br' \
  'a1@ciocircle.com.br,a2@ciocircle.com.br,a3@ciocircle.com.br,a4@ciocircle.com.br' 'adm1@ciocircle.com.br,,adm2@ciocircle.com.br'; do
  limpa; seg; opera "$ruim"; seg
  assert_rc_diferente_de_zero "lista invalida recusada: $ruim"
  assert_contem "$RUN_OUT" 'SUPER_ADMIN_EMAILS' "cita o NOME"
  assert_nao_contem "$RUN_OUT" 'ciocircle.com.br' "nao ecoa o valor"
done

# ---- (3) hml: as 2 linhas do Mailpit sao GERADAS; prod NAO as tem; a 3a chamada nao as duplica ----
conta() { grep -c -x -- "$1" "$SD/api.env"; }
limpa; seg --perfil hml; assert_rc 0 "hml gera"
assert_eq 1 "$(conta 'MAIL_SANDBOX_SMTP_HOST=mailpit')" "hml: MAIL_SANDBOX_SMTP_HOST=mailpit"
assert_eq 1 "$(conta 'MAIL_SANDBOX_SMTP_PORT=1025')" "hml: MAIL_SANDBOX_SMTP_PORT=1025"
assert_eq "600" "$(stat -c %a "$SD/api.env")" "api.env 0600"
seg --perfil hml; assert_eq 1 "$(conta 'MAIL_SANDBOX_SMTP_HOST=mailpit')" "reexecucao nao duplica"
limpa; seg --perfil prod; assert_rc 0 "prod gera"
assert_eq 0 "$(grep -c 'MAIL_SANDBOX' "$SD/api.env")" "prod: nenhuma linha MAIL_SANDBOX"
# bloco MAIL_REAL escrito a mao no modo mailpit (o padrao do hml) e recusado por NOME; o caminho do envio real e o --email real da secao (5)
limpa; seg --perfil hml; opera 'adm1@ciocircle.com.br,adm2@ciocircle.com.br'
printf '%s\n' MAIL_REAL_DELIVERY=homologacao HUB_AMBIENTE=homologacao MAIL_REAL_SMTP_HOST=smtp.zeptomail.com MAIL_REAL_SMTP_PORT=587 MAIL_REAL_SMTP_USERNAME=usuario-ficticio \
  MAIL_REAL_SMTP_PASSWORD=SENHA-FICTICIA-NAO-USAR-0000 MAIL_REAL_FROM=hml@ciocircle.com.br MAIL_REAL_RECIPIENT_ADDRESSES=po@ciocircle.com.br APP_PUBLIC_URL=https://hml.exemplo.test >>"$SD/api.env"  # gitleaks:allow (fixture ficticia)
seg --perfil hml; assert_rc_diferente_de_zero "bloco MAIL_REAL com o modo mailpit (padrao): recusado"; assert_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY' "diz QUAL nome sobra (D180: o modo manda, nao o conteudo)"

# ---- (4) os 5 segredos de dominio e os demais sao todos DIFERENTES entre si (api.env gerado) ----
limpa; seg; assert_rc 0 "gera"
V="$(for k in ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT CPF_INDEX_KEY INDICATION_HASH_KEY COMMUNICATION_HASH_KEY SECRET_KEY_BASE DEVISE_JWT_SECRET_KEY ACCESS_CODE_PEPPER; do grep -m1 "^$k=" "$SD/api.env" | cut -d= -f2; done | sort | uniq -d | wc -l | tr -d ' ')"
assert_eq 0 "$V" "nenhum segredo de dominio ou de chave repetido"

# ---- (5) MODO DE E-MAIL EXPLICITO (D180; Vigia E-M1..E-M9): estado gravado, troca so por flag, par modo x api.env, so NOMES na saida ----
ENT="$TMPT/email-entrada"
segc() { run env "${TE[@]}" "INSTALADOR_EMAIL_ENTRADA=$ENT" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
modo() { grep -c -x -- "EMAIL_MODO=$1" "$SD/email.modo" 2>/dev/null; true; }
sandbox() { grep -c '^MAIL_SANDBOX_' "$SD/api.env" 2>/dev/null; true; }
bloco_real() { printf '%s\n' MAIL_REAL_DELIVERY=homologacao HUB_AMBIENTE=homologacao MAIL_REAL_SMTP_HOST=smtp.zeptomail.com MAIL_REAL_SMTP_PORT=587 MAIL_REAL_SMTP_USERNAME=usuario-ficticio \
  MAIL_REAL_SMTP_PASSWORD=SENHA-FICTICIA-NAO-USAR-0000 MAIL_REAL_FROM=hml@ciocircle.com.br MAIL_REAL_RECIPIENT_ADDRESSES=po@ciocircle.com.br APP_PUBLIC_URL=https://hml.exemplo.test >>"$SD/api.env"; }  # gitleaks:allow (fixture ficticia)
printf 'EMAIL REAL\n' >"$ENT"
limpa; seg; assert_rc 0 "padrao hml"; assert_eq 0 "$([[ -e $SD/email.modo ]] && echo 1 || echo 0)" "sem flag e sem estado: nada e gravado (padrao do perfil, mailpit)"; assert_eq 2 "$(sandbox)" "padrao: 2 linhas MAIL_SANDBOX"
limpa; segc --email mailpit; assert_rc 0 "--email mailpit"; assert_eq 1 "$(modo mailpit)" "estado gravado: mailpit"; assert_eq 600 "$(stat -c %a "$SD/email.modo")" "estado 0600"; assert_eq 2 "$(sandbox)" "mailpit escreve as 2 linhas"
segc; assert_rc 0 "reexecucao sem flag usa o gravado"; assert_eq 1 "$(modo mailpit)" "modo gravado sobrevive a reexecucao"
# mailpit -> real exige confirmacao DIGITADA (E-M3)
for ruim in 'nao' '' 'email real' 'EMAIL REAL ' 'sim'; do printf '%s\n' "$ruim" >"$ENT"; segc --email real; assert_rc_diferente_de_zero "troca sem a confirmacao exata ('$ruim') recusada"; assert_eq 1 "$(modo mailpit)" "estado intacto apos recusa ('$ruim')"; done
limpa; printf 'nao\n' >"$ENT"; segc --email real; assert_rc_diferente_de_zero "real sem confirmacao (conjunto novo)"; assert_eq 0 "$([[ -e $SD/api.env || -e $SD/email.modo ]] && echo 1 || echo 0)" "recusa antes de criar qualquer arquivo"
# real: nunca escreve MAIL_SANDBOX_*; bloco ausente RECUSA (nunca cai para mailpit) (E-M5/E-M7)
printf 'EMAIL REAL\n' >"$ENT"; limpa; segc --email real; assert_rc_diferente_de_zero "real com bloco MAIL_REAL ausente recusa"; assert_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY' "cita o NOME"
assert_eq 1 "$(modo real)" "estado gravado: real"; assert_eq 0 "$(sandbox)" "real NUNCA escreve MAIL_SANDBOX_*"
segc; assert_rc_diferente_de_zero "reexecucao sem flag continua em real (nao volta ao mailpit)"; assert_eq 0 "$(sandbox)" "reexecucao nao recoloca as linhas do Mailpit"
opera 'adm1@ciocircle.com.br,adm2@ciocircle.com.br'; bloco_real; segc; assert_rc 0 "real com o bloco completo (sem flag, usa o gravado)"
# real + MAIL_SANDBOX preenchido (inclusive 'recolocado' por uma atualizacao): recusa por NOME, sem valor, sem editar o arquivo (E-M5/E-M9)
printf 'MAIL_SANDBOX_SMTP_HOST=SENTINELA-MAILPIT\nMAIL_SANDBOX_SMTP_PORT=1025\n' >>"$SD/api.env"; H0="$(sha256sum <"$SD/api.env")"
segc; assert_rc_diferente_de_zero "real + linhas MAIL_SANDBOX_*: recusa"; assert_contem "$RUN_OUT" 'MAIL_SANDBOX_SMTP_HOST' "diz o NOME a remover"; assert_contem "$RUN_OUT" 'MAIL_SANDBOX_SMTP_PORT' "diz o outro NOME"
assert_nao_contem "$RUN_OUT" 'SENTINELA' "nao mostra o valor"; assert_eq "$H0" "$(sha256sum <"$SD/api.env")" "api.env do operador nao foi editado"
# EB-2: no modo real a lista INTEIRA da API e recusada (inclui SMTP_USERNAME/SMTP_PASSWORD), cada uma por NOME e sem valor
for n in MAIL_SANDBOX_SMTP_HOST MAIL_SANDBOX_SMTP_PORT SMTP_USERNAME SMTP_PASSWORD; do
  limpa; segc --email real; opera 'adm1@ciocircle.com.br,adm2@ciocircle.com.br'; bloco_real; printf '%s=SENTINELA-EXCL\n' "$n" >>"$SD/api.env"; segc
  assert_rc_diferente_de_zero "real + $n preenchido recusa"; assert_contem "$RUN_OUT" "$n" "cita o NOME $n"; assert_nao_contem "$RUN_OUT" 'SENTINELA' "nao mostra o valor de $n"
  printf '%s=\n' "$n" >>"$SD/api.env"; sed -i "/^$n=SENTINELA-EXCL\$/d" "$SD/api.env"; segc; assert_rc 0 "real + $n VAZIA passa (a API so conta valor nao vazio)"
done
# real -> mailpit: so a flag; com o bloco MAIL_REAL no arquivo o par recusa por NOME (E-M4)
segc --email mailpit; assert_rc_diferente_de_zero "mailpit com MAIL_REAL_* no api.env recusa"; assert_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY' "cita o NOME"; assert_nao_contem "$RUN_OUT" 'SENHA-FICTICIA' "nao mostra a senha"
assert_eq 1 "$(modo mailpit)" "troca real->mailpit gravada so com a flag"; assert_contem "$RUN_OUT" 'trocado de real para mailpit' "avisa a troca"
limpa; segc --email mailpit; printf 'MAIL_REAL_DAILY_CAP=\n' >>"$SD/api.env"; segc; assert_rc_diferente_de_zero "mailpit: QUALQUER nome MAIL_REAL_* (ate vazio) recusa"; assert_contem "$RUN_OUT" 'MAIL_REAL_DAILY_CAP' "cita o NOME"
# estado adulterado: recusa sem assumir modo e sem mostrar o conteudo (E-M1/E-M9)
for adulterado in 'EMAIL_MODO=SENTINELA-XYZ' 'EMAIL_MODO=Real' 'EMAIL_MODO=' 'OUTRA=real' $'EMAIL_MODO=real\nOUTRA=1'; do
  limpa; segc --email mailpit; printf '%s\n' "$adulterado" >"$SD/email.modo"; chmod 600 "$SD/email.modo"; segc; assert_rc_diferente_de_zero "estado adulterado recusa: $adulterado"; assert_nao_contem "$RUN_OUT" 'SENTINELA' "nao mostra o conteudo"; assert_contem "$RUN_OUT" 'estado do modo de e-mail' "recusa DIZENDO que o estado esta ruim (nunca assume um modo)"
done
# estado ruim com o bloco REAL completo e valido: nunca assume real em silencio (E-M1)
limpa; segc --email real; opera 'adm1@ciocircle.com.br,adm2@ciocircle.com.br'; bloco_real; segc; assert_rc 0 "real completo (controle)"
for adulterado in 'EMAIL_MODO=SENTINELA-XYZ' 'OUTRA=real'; do printf '%s\n' "$adulterado" >"$SD/email.modo"; chmod 600 "$SD/email.modo"; segc; assert_rc_diferente_de_zero "estado ruim + bloco real completo: recusa, nunca assume real ($adulterado)"; done
limpa; segc --email mailpit; chmod 644 "$SD/email.modo"; segc; assert_rc_diferente_de_zero "estado com modo 0644 recusa"; assert_contem "$RUN_OUT" 'estado do modo de e-mail' "0644: diz que o estado esta ruim"
limpa; segc --email mailpit; rm -f "$SD/email.modo"; ln -s "$TMPT/alvo-modo" "$SD/email.modo"; printf 'EMAIL_MODO=real\n' >"$TMPT/alvo-modo"; segc; assert_rc_diferente_de_zero "estado symlink recusa"; assert_contem "$RUN_OUT" 'estado do modo de e-mail' "symlink: diz que o estado esta ruim"; assert_eq "EMAIL_MODO=real" "$(cat "$TMPT/alvo-modo")" "o alvo do link nao foi tocado"
# producao: nenhuma das duas flags; sem flag, envio desligado e nenhum bloco de e-mail (E-M2)
for f in mailpit real; do limpa; segc --perfil prod --email "$f"; assert_rc_diferente_de_zero "prod recusa --email $f"; assert_eq 0 "$([[ -e $SD/api.env || -e $SD/email.modo ]] && echo 1 || echo 0)" "prod + --email $f: nada criado"; done
limpa; segc --perfil prod; assert_rc 0 "prod sem flag"; assert_eq 0 "$([[ -e $SD/email.modo ]] && echo 1 || echo 0)" "prod: sem estado de modo"; assert_eq 0 "$(sandbox)" "prod: sem MAIL_SANDBOX"
# flag invalida / sem valor
for f in "--email" "--email=" "--email=outro" "--email=REAL"; do limpa; seg "$f"; assert_rc_diferente_de_zero "flag invalida: $f"; done
# paridade da lista de variaveis excluidas com a da API (lib/real_mail_policy.rb:43 em 75b5ddd)
assert_eq "MAIL_SANDBOX_SMTP_HOST MAIL_SANDBOX_SMTP_PORT SMTP_USERNAME SMTP_PASSWORD" "$(/bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/segvalores.sh"; echo "${SEG_MAIL_EXCLUIDAS[*]}"' _ "$RAIZ")" "SEG_MAIL_EXCLUIDAS == EXCLUDED_VARIABLES da API"

# X12 (Ancora): limite de 254 caracteres por e-mail (extra do instalador, RFC 5321; a API nao tem este teto, por isso o vetor NAO esta no .tsv compartilhado)
LOC="$(printf 'a%.0s' $(seq 1 64))"; C63="$(printf 'c%.0s' $(seq 1 63))"; C61="$(printf 'c%.0s' $(seq 1 61))"; C62="$(printf 'c%.0s' $(seq 1 62))"
E254="$LOC@$C63.$C63.$C61"; E255="$LOC@$C63.$C63.$C62"
assert_eq 254 "${#E254}" "controle: e-mail de 254 caracteres"; assert_eq 255 "${#E255}" "controle: e-mail de 255 caracteres"
limpa; seg; opera "$E254,adm2@ciocircle.com.br"; seg; assert_rc 0 "e-mail de 254 caracteres passa"
limpa; seg; opera "$E255,adm2@ciocircle.com.br"; seg; assert_rc_diferente_de_zero "e-mail de 255 caracteres recusa"
# A2 v1.1 (Ancora/Balanca S2): o estado do modo so e gravado DEPOIS das checagens do conjunto; "nada foi alterado" tem de ser verdade
printf 'EMAIL REAL\n' >"$ENT"
limpa; seg; assert_rc 0 "gera o conjunto"; rm -f "$SD/db.env"; segc --email real; assert_rc_diferente_de_zero "conjunto em mistura + --email real: recusa"; assert_contem "$RUN_OUT" 'nada foi alterado' "mistura: diz que nada foi alterado"; assert_eq 0 "$([[ -e $SD/email.modo ]] && echo 1 || echo 0)" "mistura + --email: o estado NAO foi gravado"
limpa; segc --email mailpit; rm -f "$SD/db.env"; segc --email real; assert_rc_diferente_de_zero "mistura com estado mailpit + --email real: recusa"; assert_eq 1 "$(modo mailpit)" "mistura: o estado gravado continua mailpit (nao virou real)"; assert_eq 0 "$(modo real)" "mistura: nenhum EMAIL_MODO=real"
limpa; segc --email mailpit; assert_rc 0 "controle: conjunto novo com --email mailpit grava o estado so no fim"; assert_eq 1 "$(modo mailpit)" "controle: estado gravado"
# OB-2 (Vigia): estado do modo NAO gravado (falha ao gravar no ramo "ausente") + api.env sem as 2 linhas do sandbox: o proximo render RECUSA (nao cai em mailpit vazio)
limpa; segc --email real; rm -f "$SD/email.modo"; segc; assert_rc_diferente_de_zero "estado perdido (real escolhido, nada gravado): o proximo render recusa"; assert_contem "$RUN_OUT" 'MAIL_SANDBOX_SMTP_HOST' "OB-2: diz o NOME que falta"; assert_contem "$RUN_OUT" 'MAIL_SANDBOX_SMTP_PORT' "OB-2: diz o outro NOME"
limpa; segc --email mailpit; grep -v '^MAIL_SANDBOX_SMTP_PORT=' "$SD/api.env" >"$TMPT/ob2.env"; cat "$TMPT/ob2.env" >"$SD/api.env"; segc; assert_rc_diferente_de_zero "mailpit sem a PORTA do sandbox recusa"; assert_contem "$RUN_OUT" 'MAIL_SANDBOX_SMTP_PORT' "OB-2: a porta faltando"
limpa; segc --email mailpit; sed -i 's/^MAIL_SANDBOX_SMTP_PORT=.*/MAIL_SANDBOX_SMTP_PORT=2525/' "$SD/api.env"; segc; assert_rc_diferente_de_zero "mailpit com porta diferente de 1025 recusa"
resumo
