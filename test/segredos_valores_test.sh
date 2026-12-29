#!/usr/bin/env bash
# fatia E: gramatica fechada (= env_file do Compose), valores do operador (placeholders, piso, e-mails, MAIL_REAL_*), diretorio permitido,
# dono/modo/link, TOCTOU no mesmo descritor e comparacao com o exemplo. Mensagens citam SO arquivo e NOME, nunca o valor.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
USR="$(id -un)"; ETC="$TMPT/etc"; SD="$ETC/ciocircle/secrets"
mkdir -p "$SD"; chmod 755 "$ETC" "$ETC/ciocircle"; chmod 700 "$SD"
TE=(INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_PERMITIDO=$ETC/ciocircle/" "INSTALADOR_PAIS_ATE=$TMPT" "INSTALADOR_UID_PAIS=$(id -u)" INSTALADOR_FSTIPO=ext4)
seg() { run env "${TE[@]}" "$@" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; }
limpa() { find "$SD" -mindepth 1 -delete; }
base() { limpa; seg; }
OP=(AWS_ACCESS_KEY_ID=GK0123456789abcdef0123456789 AWS_SECRET_ACCESS_KEY=0123456789abcdef0123456789abcdef0123456789abcdef AWS_S3_BUCKET=hub-bucket  # gitleaks:allow
    "SUPER_ADMIN_EMAILS=adm1@ciocircle.com.br,adm2@ciocircle.com.br" "DEVISE_MAILER_SENDER=Hub Teste <hub@example.test>" INVITATION_MAIL_FROM=hub@example.test INVITATION_RECIPIENT_DOMAINS=example.test)
opera() { local x; for x in "${OP[@]}"; do printf '%s\n' "$x" >>"$SD/api.env"; done; }
troca() { # CHAVE VALOR : troca o valor sem interpretar nada (ENVIRON), preservando dono e modo do arquivo
  K="$1" V="$2" awk 'BEGIN{FS="="} $1==ENVIRON["K"] {print ENVIRON["K"] "=" ENVIRON["V"]; next} {print}' "$SD/api.env" >"$TMPT/troca.tmp" && cat "$TMPT/troca.tmp" >"$SD/api.env"
}

# ---- operador completo e valido: rc 0, nada pendente ----
base; opera; seg; assert_rc 0 "operador completo"; assert_nao_contem "$RUN_OUT" 'PENDENTE' "nada pendente"
assert_nao_contem "$RUN_OUT" 'hub@example.test' "valores do operador nao sao ecoados"
# ---- placeholders (sem diferenca de caixa; igualdade, nao trecho), vazio, piso ----
for ph in troque ChangeMe CHANGEME changeme2 XXX Password SENHA secret; do
  base; opera; troca AWS_S3_BUCKET "$ph"; seg; assert_rc_diferente_de_zero "placeholder $ph recusado"; assert_contem "$RUN_OUT" 'AWS_S3_BUCKET' "cita o NOME"; assert_nao_contem "$RUN_OUT" "$ph" "nao ecoa o valor"
done
base; opera; troca AWS_S3_BUCKET 'meu-secret-bucket'; seg; assert_rc 0 "'secret' DENTRO de um valor nao reprova (igualdade, nao trecho)"
base; opera; troca AWS_S3_BUCKET ''; seg; assert_rc_diferente_de_zero "obrigatoria vazia recusada"
base; opera; troca AWS_SECRET_ACCESS_KEY 'curta'; seg; assert_rc_diferente_de_zero "abaixo do piso recusada"; assert_nao_contem "$RUN_OUT" 'curta' "nao ecoa"; assert_nao_contem "$RUN_OUT" 'tamanho' "nao fala em tamanho"
# ---- e-mails e dominios (E2-2): 'Nome <endereco>' valido; aspas/controle recusados ----
base; opera; troca DEVISE_MAILER_SENDER 'Hub <hub@example.test>'; seg; assert_rc 0 "Nome <endereco> aceito"
base; opera; troca DEVISE_MAILER_SENDER 'Hub Dois <hub@example.test>'; seg; assert_rc 0 "nome com 2 palavras aceito"
for m in '"Hub" <hub@example.test>' 'Hub <hub@example.test> x' 'Hub <hub@@example.test>' 'hub@example.test;x'; do base; opera; troca DEVISE_MAILER_SENDER "$m"; seg; assert_rc_diferente_de_zero "remetente invalido recusado: $m"; done
base; opera; troca INVITATION_RECIPIENT_DOMAINS 'example.test,outro.example'; seg; assert_rc 0 "dominios em lista"
base; opera; troca INVITATION_RECIPIENT_DOMAINS 'EXAMPLE TEST'; seg; assert_rc_diferente_de_zero "dominio com espaco/maiuscula recusado"
# ---- gramatica do env_file (E-2): $, aspas, #, barra, ?, &, espacos nas pontas, linha estranha, chave repetida ----
for v in 'ab$cd' "ab'cd" 'ab"cd' 'ab#cd' 'ab\cd' 'ab?cd' 'ab&cd' ' abcd' 'abcd '; do
  base; opera; troca AWS_S3_BUCKET "$v"; seg; assert_rc_diferente_de_zero "valor fora do alfabeto recusado ($v)"; assert_contem "$RUN_OUT" 'AWS_S3_BUCKET' "cita o NOME"; assert_nao_contem "$RUN_OUT" "abcd" "nao ecoa o valor"
done
base; opera; printf '%s\n' 'minuscula=abc' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "NOME fora de ^[A-Z][A-Z0-9_]*$"
base; opera; printf '%s\n' 'AWS_S3_BUCKET=outro' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "chave repetida"
base; opera; printf 'export X=1\n' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "linha com export recusada"
base; opera; printf 'COMENTARIO=a\r\n' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "CR recusado"
base; opera; printf 'CHAVE_X=a\xe2\x80\xaeb\n' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "invisivel U+202E recusado"
base; opera; printf 'CHAVE_X=a\x00b\n' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "NUL recusado"
base; opera; printf '# comentario no inicio da linha e permitido\n\n' >>"$SD/api.env"; seg; assert_rc 0 "comentario so no inicio da linha e linha vazia"
# ---- MAIL_REAL_*: com MAIL_REAL_DELIVERY PRESENTE (mesmo vazia = ligada para a API) o instalador exige o que a API exige (lib/real_mail_policy.rb) ----
# bloco valido completo; cada caso abaixo estraga UMA coisa (so NOMES nas mensagens)
mail_ok() { printf '%s\n' 'MAIL_REAL_DELIVERY=homologacao' 'HUB_AMBIENTE=homologacao' 'MAIL_REAL_SMTP_HOST=smtp.zeptomail.com' 'MAIL_REAL_SMTP_PORT=587' 'MAIL_REAL_SMTP_USERNAME=emailapikey' 'MAIL_REAL_SMTP_PASSWORD=Aa1.valida-senha_zepto' 'MAIL_REAL_FROM=hub@ciocircle.com.br' 'MAIL_REAL_RECIPIENT_ADDRESSES=a@ciocircle.com.br,b@ciocircle.com.br' 'MAIL_REAL_DAILY_CAP=50' 'APP_PUBLIC_URL=https://hml.ciocircle.com.br' >>"$SD/api.env"; troca INVITATION_RECIPIENT_DOMAINS ciocircle.com.br; printf 'EMAIL_MODO=real\n' >"$SD/email.modo"; chmod 600 "$SD/email.modo"; grep -v '^MAIL_SANDBOX_SMTP_' "$SD/api.env" >"$TMPT/mo.tmp"; cat "$TMPT/mo.tmp" >"$SD/api.env"; }  # gitleaks:allow
base; opera; mail_ok; seg; assert_rc 0 "bloco MAIL_REAL completo e valido passa"; assert_nao_contem "$RUN_OUT" 'valida-senha' "nao ecoa a senha"
for v in '' 0 false 1; do
  base; opera; mail_ok; troca MAIL_REAL_DELIVERY "$v"; seg; assert_rc_diferente_de_zero "MAIL_REAL_DELIVERY='$v' presente mas diferente de homologacao reprova"; assert_contem "$RUN_OUT" 'MAIL_REAL_DELIVERY' "cita o NOME"
  base; opera; printf 'MAIL_REAL_DELIVERY=%s\n' "$v" >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "MAIL_REAL_DELIVERY='$v' presente sem o resto reprova"; assert_contem "$RUN_OUT" 'MAIL_REAL_SMTP_PASSWORD' "pede a senha pelo NOME"
done
base; opera; seg; assert_rc 0 "sem MAIL_REAL_DELIVERY nada de MAIL_REAL e exigido"
estraga() { # CHAVE VALOR NOME_NA_MENSAGEM DESCRICAO
  base; opera; mail_ok; troca "$1" "$2"; seg; assert_rc_diferente_de_zero "$4"; assert_contem "$RUN_OUT" "$3" "$4: cita o NOME"; if [[ ${#2} -ge 8 ]]; then assert_nao_contem "$RUN_OUT" "$2" "nao ecoa o valor"; fi
}
estraga HUB_AMBIENTE producao HUB_AMBIENTE "HUB_AMBIENTE diferente de homologacao"
estraga MAIL_REAL_SMTP_HOST smtp.exemplo.net MAIL_REAL_SMTP_HOST "host fora da lista fechada do ZeptoMail"
estraga MAIL_REAL_SMTP_PORT 25 MAIL_REAL_SMTP_PORT "porta diferente de 587/465"
estraga MAIL_REAL_SMTP_USERNAME '' MAIL_REAL_SMTP_USERNAME "usuario SMTP vazio"
estraga MAIL_REAL_SMTP_PASSWORD 'curtinha15chars' MAIL_REAL_SMTP_PASSWORD "senha SMTP com 15 caracteres (piso 16 da API)"
estraga MAIL_REAL_SMTP_PASSWORD '' MAIL_REAL_SMTP_PASSWORD "senha SMTP vazia"
estraga MAIL_REAL_SMTP_PASSWORD 'changeme-changeme-12345' MAIL_REAL_SMTP_PASSWORD "senha SMTP placeholder"
estraga MAIL_REAL_FROM hub@outro.com.br MAIL_REAL_FROM "FROM fora do dominio permitido"
estraga MAIL_REAL_FROM Hub@ciocircle.com.br MAIL_REAL_FROM "FROM com maiuscula (a API exige minuscula)"
estraga MAIL_REAL_RECIPIENT_ADDRESSES 'a@ciocircle.com.br,a@ciocircle.com.br' MAIL_REAL_RECIPIENT_ADDRESSES "destinatarios repetidos"
estraga MAIL_REAL_RECIPIENT_ADDRESSES '' MAIL_REAL_RECIPIENT_ADDRESSES "destinatarios vazios"
estraga MAIL_REAL_RECIPIENT_ADDRESSES 'a@ciocircle.com.br,b@outro.com' MAIL_REAL_RECIPIENT_ADDRESSES "destinatario fora do dominio"
estraga MAIL_REAL_RECIPIENT_ADDRESSES 'a1@ciocircle.com.br,a2@ciocircle.com.br,a3@ciocircle.com.br,a4@ciocircle.com.br,a5@ciocircle.com.br,a6@ciocircle.com.br,a7@ciocircle.com.br,a8@ciocircle.com.br,a9@ciocircle.com.br,a10@ciocircle.com.br,a11@ciocircle.com.br' MAIL_REAL_RECIPIENT_ADDRESSES "11 destinatarios (maximo 10)"
estraga MAIL_REAL_DAILY_CAP 201 MAIL_REAL_DAILY_CAP "teto diario 201 (1..200)"
estraga MAIL_REAL_DAILY_CAP 0 MAIL_REAL_DAILY_CAP "teto diario 0"
estraga APP_PUBLIC_URL http://hml.ciocircle.com.br APP_PUBLIC_URL "APP_PUBLIC_URL sem https"
estraga APP_PUBLIC_URL https://hml.ciocircle.com.br/caminho APP_PUBLIC_URL "APP_PUBLIC_URL com caminho"
for ex in MAIL_SANDBOX_SMTP_HOST MAIL_SANDBOX_SMTP_PORT SMTP_USERNAME SMTP_PASSWORD; do
  base; opera; mail_ok; printf '%s=x\n' "$ex" >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "$ex preenchida com o envio real reprova (a API recusa o boot)"; assert_contem "$RUN_OUT" "$ex" "cita o NOME"
  base; opera; mail_ok; printf '%s=\n' "$ex" >>"$SD/api.env"; seg; assert_rc 0 "$ex VAZIA nao reprova (a API so recusa se preenchida)"
done
base; opera; mail_ok; troca MAIL_REAL_SMTP_PORT ''; seg; assert_rc 0 "porta vazia vale (padrao 587 na API)"
for cap in 010 089 200 001; do base; opera; mail_ok; troca MAIL_REAL_DAILY_CAP $cap; seg; assert_rc 0 "teto com zero a esquerda $cap vale (a API le como decimal)"; done
base; opera; mail_ok; troca MAIL_REAL_DAILY_CAP ''; seg; assert_rc 0 "teto vazio vale (padrao 50 na API)"
base; opera; mail_ok; troca MAIL_REAL_SMTP_PORT 465; seg; assert_rc 0 "porta 465 vale"
base; opera; mail_ok; printf 'MAIL_REAL_SMTP_PASSWORD=ab$cd\n' >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "chave repetida/senha com \$ recusada"; assert_nao_contem "$RUN_OUT" 'ab$cd' "nao ecoa"
# ---- TICKET_PREVIOUS_PUBLIC_KEYS (M-EP-2): formato real 'kid:base64,kid:base64' da rotacao; vazio vale ----
for ok in 'hub-123:AAAA' 'a:AAAA' 'k0123456789abcde:AAAA' 'hub-0123abcd:AbCdEf0123_-+/=' 'hub-0123abcd:AAAA,hub-89abcdef:BBBB==' ''; do base; opera; printf 'TICKET_PREVIOUS_PUBLIC_KEYS=%s\n' "$ok" >>"$SD/api.env"; seg; assert_rc 0 "TICKET_PREVIOUS_PUBLIC_KEYS valido: '${ok:0:12}'"; done
for bad in 'AAAA' 'hub-0123abcd:' ':AAAA' 'hub-0123abcd:AAAA,' 'HUB-0123abcd:AAAA' '-abc:AAAA' 'k0123456789abcdef:AAAA' 'hub-0123abcd:AA AA'; do base; opera; printf 'TICKET_PREVIOUS_PUBLIC_KEYS=%s\n' "$bad" >>"$SD/api.env"; seg; assert_rc_diferente_de_zero "TICKET_PREVIOUS_PUBLIC_KEYS invalido: '$bad'"; assert_contem "$RUN_OUT" TICKET_PREVIOUS_PUBLIC_KEYS "cita o NOME"; done
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" --smtp-senha x; assert_rc 2 "a senha NUNCA por argumento: opcao nao existe"
# ---- exemplo: valor IGUAL ao do *.example do clone reprova; exemplo VAZIO e ignorado (E2-3) ----
CP="$TMPT/copia"; cp -a "$RAIZ" "$CP"; rm -rf -- "$CP/.git"; mkdir -p "$CP/templates"
printf 'AWS_S3_BUCKET=hub-exemplo\nAWS_ACCESS_KEY_ID=\n' >"$CP/templates/api.env.example"
base; opera; troca AWS_S3_BUCKET hub-exemplo; run env "${TE[@]}" bash "$CP/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_rc_diferente_de_zero "valor igual ao exemplo NAO vazio reprova"; assert_contem "$RUN_OUT" 'AWS_S3_BUCKET' "cita o NOME"
base; opera; run env "${TE[@]}" bash "$CP/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_rc 0 "exemplo vazio de AWS_ACCESS_KEY_ID e ignorado; os demais diferem do exemplo"
# ---- dono, modo, tipo, link ----
base; chmod 640 "$SD/api.env"; seg; assert_rc_diferente_de_zero "modo 0640 recusado"; assert_contem "$RUN_OUT" 'modo' "explica"
base; chmod 644 "$SD/db.env"; seg; assert_rc_diferente_de_zero "modo 0644 recusado"
base; cp "$SD/web.env" "$TMPT/alvo"; chmod 600 "$TMPT/alvo"; rm "$SD/web.env"; ln -s "$TMPT/alvo" "$SD/web.env"; seg; assert_rc_diferente_de_zero "arquivo que e link recusado"; assert_contem "$RUN_OUT" 'link' "diz link"
base; rm "$SD/garage.env"; mkdir "$SD/garage.env"; seg; assert_rc_diferente_de_zero "diretorio no lugar do arquivo recusado"
# ---- TOCTOU: dono/modo/tipo conferidos no MESMO descritor que e lido (o arquivo e trocado por link DEPOIS de aberto) ----
base; printf '#!/bin/bash\nrm -f "$1"; ln -s /dev/null "$1"\n' >"$TMPT/troca.sh"; chmod 755 "$TMPT/troca.sh"
run env "${TE[@]}" INSTALADOR_APOS_ABRIR="$TMPT/troca.sh" bash -c 'source "$1/lib/segleitura.sh"; declare -A A; seg_ler "$2/db.env" A; echo "rc=$? tem=${A[APP_DB_PASSWORD]:+sim}"' _ "$RAIZ" "$SD"
assert_contem "$RUN_OUT" 'rc=0 tem=sim' "a leitura e do descritor ORIGINAL mesmo com o arquivo trocado depois da abertura"
assert_eq 1 "$([[ -L $SD/db.env ]] && echo 1 || echo 0)" "controle: o arquivo foi mesmo trocado por link"
run env "${TE[@]}" bash -c 'source "$1/lib/segleitura.sh"; declare -A A; seg_ler "$2/db.env" A; echo "rc=$?"' _ "$RAIZ" "$SD"; assert_contem "$RUN_OUT" 'rc=2' "sem o gancho, o link deixado la e recusado"
# ---- diretorio de segredos: lista permitida, link, modo, dono, pais, disco remoto ----
base
D2="$ETC/ciocircle/outro"; mkdir -p "$D2"; chmod 700 "$D2"; run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$D2"; assert_rc 0 "outro diretorio SOB o permitido e aceito"
mkdir -p "$TMPT/fora"; chmod 700 "$TMPT/fora"; run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$TMPT/fora"; assert_rc_diferente_de_zero "fora da lista permitida (diretorio existe, 0700, do dono: so a lista barra)"; assert_contem "$RUN_OUT" 'lista permitida' "diz o motivo"
# os ganchos de teste NAO valem em producao (sem INSTALADOR_TESTE=1): o prefixo permitido volta a /etc/ciocircle/
run env "${TE[@]:1}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD"; assert_rc_diferente_de_zero "sem INSTALADOR_TESTE=1 o gancho do prefixo e ignorado"; assert_contem "$RUN_OUT" 'lista permitida' "diz o motivo"
for p in /var/tmp/x /dev/shm/x /srv/x /run/user/1/x /opt/x /tmp/x /home/x; do run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$p"; assert_rc_diferente_de_zero "local fora da lista: $p"; done
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$ETC/ciocircle/../ciocircle/secrets"; assert_rc_diferente_de_zero "com .. recusado"
mkdir -p "$ETC/ciocircle/real"; chmod 700 "$ETC/ciocircle/real"; ln -s "$ETC/ciocircle/real" "$ETC/ciocircle/elo"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$ETC/ciocircle/elo"; assert_rc_diferente_de_zero "o proprio diretorio e link"
mkdir -p "$ETC/ciocircle/meio-real/sub"; chmod 755 "$ETC/ciocircle/meio-real"; chmod 700 "$ETC/ciocircle/meio-real/sub"; ln -s "$ETC/ciocircle/meio-real" "$ETC/ciocircle/meio"
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$ETC/ciocircle/meio/sub"; assert_rc_diferente_de_zero "link no MEIO do caminho"
chmod 750 "$SD"; seg; assert_rc_diferente_de_zero "diretorio 0750 recusado"; chmod 700 "$SD"
chmod 775 "$ETC/ciocircle"; seg; assert_rc_diferente_de_zero "pai gravavel por grupo recusado"; chmod 757 "$ETC/ciocircle"; seg; assert_rc_diferente_de_zero "pai gravavel por outros recusado"; chmod 755 "$ETC/ciocircle"
seg INSTALADOR_UID_PAIS=0; [[ $(id -u) == 0 ]] || assert_rc_diferente_de_zero "pai que nao e de root recusado (o dono esperado e 0)"
for fs in nfs nfs4 cifs fuseblk sshfs 9p; do seg INSTALADOR_FSTIPO=$fs; assert_rc_diferente_de_zero "sistema de arquivos remoto $fs recusado"; done
seg INSTALADOR_FSTIPO=ext4; assert_rc 0 "controle: ext4 local passa"
# ---- INVITATION_RECIPIENT_DOMAINS com o envio real: espelha invitation_domains_ok? (lib/real_mail_policy.rb:152 em 75b5ddd) ----
# vazio vale; ate 3 dominios; TODOS dentro de REAL_DOMAINS (so ciocircle.com.br); sem o envio real vale o formato generico
# (o instalador e mais estrito que a API no formato: minuscula, sem espacos, nao vazio; a regra extra do envio real e so a do dominio e da contagem)
for ok in 'ciocircle.com.br' 'ciocircle.com.br,ciocircle.com.br,ciocircle.com.br'; do
  base; opera; mail_ok; troca INVITATION_RECIPIENT_DOMAINS "$ok"; seg; assert_rc 0 "envio real: INVITATION_RECIPIENT_DOMAINS '$ok' vale"
done
for bad in '' 'CIOCIRCLE.com.br' 'outro.com.br' 'ciocircle.com.br,outro.com.br' 'ciocircle.com.br,ciocircle.com.br,ciocircle.com.br,ciocircle.com.br' 'sub.ciocircle.com.br' 'example.test'; do
  base; opera; mail_ok; troca INVITATION_RECIPIENT_DOMAINS "$bad"; seg; assert_rc_diferente_de_zero "envio real: INVITATION_RECIPIENT_DOMAINS '$bad' recusado"; assert_contem "$RUN_OUT" 'INVITATION_RECIPIENT_DOMAINS' "cita o NOME"
done
base; opera; troca INVITATION_RECIPIENT_DOMAINS 'outro.com.br'; seg; assert_rc 0 "SEM o envio real o dominio generico continua valendo (so o formato)"

resumo
