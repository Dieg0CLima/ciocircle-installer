#!/usr/bin/env bash
# fatia E, install.sh preflight: SO LEITURA (teste estatico + hash do diretorio), nao toca o daemon (stub falha em qualquer outro subcomando),
# RAM/disco/porta/usuario/grupo docker/diretorio com stubs sob INSTALADOR_TESTE=1, nada de valor na saida. Tudo em mktemp.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
USR="$(id -un)"; ETC="$TMPT/etc"; SD="$ETC/ciocircle/secrets"; FER="$TMPT/ferr"; mkdir -p "$SD" "$FER"; chmod 755 "$ETC" "$ETC/ciocircle"; chmod 700 "$SD"
MEM="$TMPT/meminfo"; printf 'MemTotal:       8000000 kB\n' >"$MEM"
OSR="$TMPT/os-release"; printf 'ID=ubuntu\nVERSION_ID="24.04"\n' >"$OSR"
TE=(INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_PERMITIDO=$ETC/ciocircle/" "INSTALADOR_PAIS_ATE=$TMPT" "INSTALADOR_UID_PAIS=$(id -u)" INSTALADOR_FSTIPO=ext4
    "INSTALADOR_PROC_MEMINFO=$MEM" "INSTALADOR_OS_RELEASE=$OSR" "INSTALADOR_FERRAMENTAS=$FER")
# stubs: docker (so --version e compose version; QUALQUER outro subcomando FALHA e e registrado), getent (grupo docker), df, ss
cat >"$FER/docker" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMPT/docker.log"
case "\$*" in "--version"|"compose version") exit 0 ;; esac
exit 99
STUB
printf '#!/bin/bash\nif [[ $1 == group && $2 == docker ]]; then echo "docker:x:999:%s"; exit 0; fi\nexec /usr/bin/getent "$@"\n' "$USR" >"$FER/getent"
printf '#!/bin/bash\nprintf "Filesystem 1024-blocks Used Available Capacity Mounted\\nx 1 1 100000000 1pc /\\n"\n' >"$FER/df"
printf '#!/bin/bash\nprintf "State Recv-Q Send-Q Local Peer\\nLISTEN 0 4096 0.0.0.0:22 0.0.0.0:*\\n"\n' >"$FER/ss"
chmod 755 "$FER"/*
# shellcheck disable=SC2120  # os argumentos extras (variaveis de ambiente de um caso) sao opcionais
pf() { run env "${TE[@]}" "$@" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD"; }
estado() { (cd "$ETC" && find . | sort; find . -type f | sort | xargs -r sha256sum; find . -exec stat -c '%n %a' {} +) | sha256sum | cut -c1-16; }

pf; assert_rc 0 "preflight num servidor de teste saudavel"; assert_contem "$RUN_OUT" 'RESULTADO: OK' "resultado"
assert_contem "$RUN_OUT" 'OK     RAM de 8 GB ou mais' "RAM"; assert_contem "$RUN_OUT" 'OK     Ubuntu LTS' "Ubuntu"; assert_contem "$RUN_OUT" 'porta 80 livre' "porta 80"
assert_contem "$RUN_OUT" 'conjunto de segredos: ausente' "diz que o conjunto esta ausente (o segredos o cria)"
# so leitura: o diretorio de teste nao muda; nenhum arquivo criado
H="$(estado)"; pf; assert_eq "$H" "$(estado)" "preflight nao altera o diretorio nem cria arquivo"
# nao toca o daemon: so --version e compose version
assert_eq "--version;compose version" "$(sort -u "$TMPT/docker.log" | tr '\n' ';' | sed 's/;$//' | sed 's/compose version;--version/--version;compose version/')" "docker so recebeu --version e compose version"
printf '#!/bin/bash\nexit 99\n' >"$FER/docker"; pf; assert_rc_diferente_de_zero "docker --version falhando reprova"
cat >"$FER/docker" <<STUB
#!/bin/bash
case "\$*" in "--version"|"compose version") exit 0 ;; esac
printf 'CHAMOU %s\n' "\$*" >>"$TMPT/docker-extra.log"; exit 99
STUB
pf; assert_rc 0 "controle: docker de papel fino volta a passar"; assert_sem_arquivo "$TMPT/docker-extra.log" "nenhum subcomando alem de --version e compose version (daemon intocado)"
# limiares
printf 'MemTotal:       4000000 kB\n' >"$MEM"; pf; assert_rc_diferente_de_zero "RAM baixa reprova"; assert_contem "$RUN_OUT" 'FALHA  RAM abaixo' "mensagem"; printf 'MemTotal:       8000000 kB\n' >"$MEM"
printf '#!/bin/bash\nprintf "F 1 1 1000 1pc /\\nx 1 1 1000 1pc /\\n"\n' >"$FER/df"; pf; assert_rc_diferente_de_zero "disco baixo reprova"; assert_contem "$RUN_OUT" 'FALHA  disco' "mensagem"
printf '#!/bin/bash\nprintf "Filesystem 1024-blocks Used Available Capacity Mounted\\nx 1 1 100000000 1pc /\\n"\n' >"$FER/df"
printf 'ID=debian\nVERSION_ID="12"\n' >"$OSR"; pf; assert_rc_diferente_de_zero "Debian reprova"; printf 'ID=ubuntu\nVERSION_ID="24.10"\n' >"$OSR"; pf; assert_rc_diferente_de_zero "Ubuntu nao LTS reprova"; printf 'ID=ubuntu\nVERSION_ID="24.04"\n' >"$OSR"
printf '#!/bin/bash\nprintf "State Recv-Q Send-Q Local Peer\\nLISTEN 0 4096 0.0.0.0:80 0.0.0.0:*\\nLISTEN 0 4096 [::]:443 [::]:*\\n"\n' >"$FER/ss"
pf; assert_rc 0 "porta ocupada e AVISO (sem root nao se prova que e nossa), nao falha"; assert_contem "$RUN_OUT" 'AVISO  porta 80 em escuta' "porta 80"; assert_contem "$RUN_OUT" 'AVISO  porta 443 em escuta' "porta 443"
# grupo docker: usuario fora = FALHA; OUTRO membro = AVISO; so o proprio usuario e root = sem aviso
printf '#!/bin/bash\nif [[ $1 == group && $2 == docker ]]; then echo "docker:x:999:%s,outra"; exit 0; fi\nexec /usr/bin/getent "$@"\n' "$USR" >"$FER/getent"
pf; assert_rc 0 "outro membro do grupo docker nao reprova"; assert_contem "$RUN_OUT" 'OUTRO(s) membro(s)' "AVISO do outro membro"
printf '#!/bin/bash\nif [[ $1 == group && $2 == docker ]]; then echo "docker:x:999:root,%s"; exit 0; fi\nexec /usr/bin/getent "$@"\n' "$USR" >"$FER/getent"; pf; assert_nao_contem "$RUN_OUT" 'OUTRO(s)' "so root e o proprio usuario: sem aviso"
printf '#!/bin/bash\nif [[ $1 == group && $2 == docker ]]; then echo "docker:x:999:outra"; exit 0; fi\nexec /usr/bin/getent "$@"\n' >"$FER/getent"; pf; assert_rc_diferente_de_zero "usuario fora do grupo docker reprova"; assert_contem "$RUN_OUT" 'usermod -aG docker' "instrucao"
printf '#!/bin/bash\nif [[ $1 == group ]]; then exit 2; fi\nexec /usr/bin/getent "$@"\n' >"$FER/getent"; pf; assert_rc_diferente_de_zero "sem grupo docker reprova"
printf '#!/bin/bash\nif [[ $1 == group && $2 == docker ]]; then echo "docker:x:999:%s"; exit 0; fi\nexec /usr/bin/getent "$@"\n' "$USR" >"$FER/getent"
# usuario da aplicacao
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app nao_existe_xyz --segredos-dir "$SD"; assert_rc_diferente_de_zero "usuario inexistente"; assert_contem "$RUN_OUT" 'useradd' "instrucao de criacao (o instalador nao cria)"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app 'Ab c' --segredos-dir "$SD"; assert_rc_diferente_de_zero "formato invalido"
# diretorio ausente: mostra o comando exato e FALHA
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$ETC/ciocircle/novo"; assert_rc_diferente_de_zero "diretorio ausente falha"; assert_contem "$RUN_OUT" "install -d -m 0755 -o root -g root /etc/ciocircle && install -d -m 0700 -o $USR -g $USR /etc/ciocircle/secrets" "mostra o comando"
assert_contem "$RUN_OUT" "install -d -m 0755 -o root -g root /etc/ciocircle " "B-E-1: /etc/ciocircle e de root, 0755 (so o comando proprio)"; assert_contem "$RUN_OUT" "install -d -m 0700 -o $USR -g $USR /etc/ciocircle/secrets" "B-E-1: secrets e do usuario, 0700"; assert_nao_contem "$RUN_OUT" "/etc/ciocircle /etc/ciocircle/secrets" "B-E-1: o comando antigo (um install para os dois) nao aparece mais"
chmod 755 "$SD"; pf; assert_rc_diferente_de_zero "diretorio 0755 reprova"; chmod 700 "$SD"
# estado dos arquivos por conjunto e MISTURA
run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" >/dev/null; pf; assert_rc 0 "conjunto completo"; assert_contem "$RUN_OUT" 'arquivo api.env: completo' "api.env completo"
H="$(estado)"; rm -f "$SD/db.env"; pf; assert_rc_diferente_de_zero "mistura reprova"; assert_contem "$RUN_OUT" 'MISTURA' "diz mistura"; assert_contem "$RUN_OUT" 'arquivo db.env: ausente' "db.env ausente"
ACHOU=0; while IFS= read -r v; do [[ $RUN_OUT != *"$v"* ]] || ACHOU=1; done < <(cat "$SD"/*.env | grep -v '^#' | cut -d= -f2- | grep -E '^[0-9a-zA-Z_-]{20,}$'); assert_eq 0 "$ACHOU" "nenhum valor de segredo na saida do preflight"
# rastreados pelo git: um *.env versionado no clone reprova
CL="$TMPT/clone"; cp -a "$RAIZ" "$CL"; rm -rf -- "$CL/.git"; iso git -C "$CL" init -q -b main; printf 'X=1\n' >"$CL/escondido.env"; iso git -C "$CL" add -f escondido.env
run env "${TE[@]}" bash "$CL/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD"; assert_rc_diferente_de_zero "*.env rastreado reprova"; assert_contem "$RUN_OUT" 'rastreado' "diz rastreado"
# os ganchos de teste NAO valem sem INSTALADOR_TESTE=1: um docker de INSTALADOR_FERRAMENTAS nao e usado em producao
printf '#!/bin/bash\ntouch "%s/docker-prod"\nexit 0\n' "$TMPT" >"$FER/docker"; chmod 755 "$FER/docker"
run env "${TE[@]:1}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD"; assert_sem_arquivo "$TMPT/docker-prod" "em producao o PATH e o fixo: o docker de teste nao e chamado"
# (d) SEM INSTALADOR_TESTE=1 NENHUM gancho vale: com TODOS os ganchos postos (hostis) a saida e igual a de um ambiente sem eles
HOST_A="$(env -u INSTALADOR_TESTE bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD" 2>&1; echo "rc=$?")"
HOST_B="$(env -u INSTALADOR_TESTE "${TE[@]:1}" INSTALADOR_UID_ANCORA=0 INSTALADOR_APOS_ABRIR=/bin/true bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD" 2>&1; echo "rc=$?")"
assert_eq "$HOST_A" "$HOST_B" "sem INSTALADOR_TESTE=1 todos os ganchos sao inertes (saida identica a sem eles)"
assert_contem "$HOST_B" 'lista permitida' "producao: o diretorio de teste e barrado pela lista permitida"
# ... e cada gancho so e lido atras da guarda (varredura estatica das linhas que citam INSTALADOR_*)
assert_eq 0 "$(grep -rn 'INSTALADOR_[A-Z_]*' "$RAIZ/lib" | grep -Evc 'INSTALADOR_TESTE|seg_gancho INSTALADOR_|^[^:]+:[0-9]+:[[:space:]]*#')" "todo uso de gancho INSTALADOR_* esta atras de INSTALADOR_TESTE ou de seg_gancho"
# L-E-B: com INSTALADOR_TESTE definida o preflight avisa EM VOZ ALTA; sem ela, nao ha o bloco
pf; assert_contem "$RUN_OUT" 'ATENCAO: variavel de TESTE' "INSTALADOR_TESTE definida: bloco ATENCAO"
assert_nao_contem "$HOST_A" 'ATENCAO: variavel de TESTE' "sem INSTALADOR_TESTE: sem o bloco"
# L-EP-4a: a recusa de xtrace tambem DENTRO de servidor_preflight (set -x depois do source)
run env "${TE[@]}" bash -c 'source "$1/lib/preflight.sh"; set -x; servidor_preflight --usuario-app "$2" 2>&1' _ "$RAIZ" "$USR"; assert_contem "$RUN_OUT" 'xtrace' "recusa NA ENTRADA de servidor_preflight"
# xtrace, opcoes
run env "${TE[@]}" bash -x "$RAIZ/install.sh" preflight; assert_rc 2 "xtrace recusado no preflight"
run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --foo; assert_rc 2 "opcao desconhecida"
# ---- teste ESTATICO: lib/preflight.sh e lib/segleitura.sh nao tem NENHUMA primitiva de escrita; controle positivo prova que o varredor enxerga ----
escreve() { # ARQUIVO : imprime as linhas com primitiva de escrita (sem comentarios; redirecoes seguras removidas antes)
  grep -vE '^[[:space:]]*#' "$1" | sed -E 's#[0-9]*>/dev/null##g; s#[0-9]*>&[0-9]##g; s#<<<##g' \
    | grep -nE '>|(^|[^[:alnum:]_-])(mv|chmod|chown|tee|rm|mkdir|touch|install|cp|ln|mktemp|sync|truncate|dd)([[:space:]]|$)|sed[[:space:]]+-i|exec[[:space:]]+[0-9]*>' || true
}
for f in lib/preflight.sh lib/segleitura.sh; do assert_eq "" "$(escreve "$RAIZ/$f")" "$f: nenhuma primitiva de escrita"; done
for p in 'echo x > /tmp/f' 'echo x >> /tmp/f' 'mv a b' 'chmod 600 a' 'chown u a' 'echo x | tee f' 'rm -f a' 'mkdir d' 'touch f' 'install -d d' 'cp a b' 'ln -s a b' 'sed -i s/a/b/ f' 'exec 5>f' 'mktemp'; do
  printf '%s\n' "$p" >"$TMPT/amostra.sh"; assert_eq 1 "$([[ -n $(escreve "$TMPT/amostra.sh") ]] && echo 1 || echo 0)" "controle positivo: o varredor enxerga '$p'"
done
printf 'x=$(cmd 2>/dev/null)\ny=1 >&2\nz <<<"$a"\n' >"$TMPT/amostra.sh"; assert_eq "" "$(escreve "$TMPT/amostra.sh")" "controle negativo: redirecoes seguras nao disparam"
# ---- M-V2-1 (Decisao 180 item 6): perfil prod com envio real ligado reprova no preflight; hml segue aceitando ----
pfp() { run env "${TE[@]}" bash "$RAIZ/install.sh" preflight --usuario-app "$USR" --segredos-dir "$SD" "$@"; }
for perfil in prod hml; do
  find "$SD" -mindepth 1 -delete; run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" --perfil $perfil >/dev/null
  pfp --perfil $perfil; assert_rc 0 "$perfil: preflight com o conjunto gerado"
done
find "$SD" -mindepth 1 -delete; run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" --perfil prod >/dev/null
cp "$SD/api.env" "$TMPT/api.env.base"
printf 'MAIL_REAL_DELIVERY=\n' >>"$SD/api.env"; pfp --perfil prod; assert_rc_diferente_de_zero "prod: MAIL_REAL_DELIVERY presente (vazio) reprova"; assert_contem "$RUN_OUT" 'Decisao 180' "cita a Decisao 180"
cp "$TMPT/api.env.base" "$SD/api.env"; printf 'HUB_AMBIENTE=homologacao\n' >>"$SD/api.env"; pfp --perfil prod; assert_rc_diferente_de_zero "prod: HUB_AMBIENTE=homologacao reprova"; assert_contem "$RUN_OUT" 'Decisao 180' "cita a Decisao 180"
assert_nao_contem "$RUN_OUT" 'HUB_AMBIENTE=homologacao' "nunca o valor"
find "$SD" -mindepth 1 -delete; run env "${TE[@]}" bash "$RAIZ/install.sh" segredos --usuario-app "$USR" --segredos-dir "$SD" --perfil hml >/dev/null
printf 'HUB_AMBIENTE=homologacao\nMAIL_REAL_DELIVERY=\n' >>"$SD/api.env"; pfp --perfil hml; assert_rc 0 "hml: o preflight segue aceitando (as regras do envio real sao do segredos)"

# ---- B-1..B-3 (E2, L-E2V7-2): o disco e medido em /srv/ciocircle (ou no pai existente mais proximo); o caminho medido aparece na mensagem ----
cat >"$FER/df" <<STUB
#!/bin/bash
for a in "\$@"; do p=\$a; done
printf '%s\n' "\$p" >>"$TMPT/df-args.log"
kb=\$(grep -F -m1 "\$p " "$TMPT/df.regras" | cut -d' ' -f2)
printf 'Filesystem 1024-blocks Used Available Capacity Mounted\nx 1 1 %s 1pc /\n' "\${kb:-100000000}"
STUB
chmod 755 "$FER/df"
SRVB="$TMPT/srvb"; mkdir -p "$SRVB"
# caso 1: /srv/ciocircle ausente, o pai existe: mede o PAI; espaco SUFICIENTE no pai e INSUFICIENTE no caminho antigo e no ausente -> passa
printf '/opt/ciocircle 1000\n%s/ciocircle 1000\n%s 100000000\n' "$SRVB" "$SRVB" >"$TMPT/df.regras"; : >"$TMPT/df-args.log"
pf "INSTALADOR_PREFIXO_SRV=$SRVB/ciocircle"; assert_rc 0 "disco: espaco suficiente no PAI existente passa (o caminho antigo, insuficiente, nao e medido)"
assert_contem "$RUN_OUT" "medido em $SRVB" "B-1: a mensagem cita o caminho MEDIDO (o pai existente)"
assert_eq "$SRVB" "$(tail -1 "$TMPT/df-args.log")" "B-1: o df foi chamado com o pai existente exato"
assert_nao_contem "$RUN_OUT" 'opt/ciocircle' "B-3: /opt/ciocircle nao aparece em nenhuma mensagem"
# caso 2: o caminho existe e e INSUFICIENTE (o caminho antigo e suficiente) -> reprova, citando o caminho
mkdir -p "$SRVB/ciocircle"; printf '/opt/ciocircle 100000000\n%s/ciocircle 1000\n' "$SRVB" >"$TMPT/df.regras"; : >"$TMPT/df-args.log"
pf "INSTALADOR_PREFIXO_SRV=$SRVB/ciocircle"; assert_rc_diferente_de_zero "disco: insuficiente em /srv/ciocircle reprova mesmo com o caminho antigo suficiente"
assert_contem "$RUN_OUT" "FALHA  disco livre abaixo de 80 GB (medido em $SRVB/ciocircle)" "B-1: a mensagem cita o caminho exato"
assert_eq "$SRVB/ciocircle" "$(tail -1 "$TMPT/df-args.log")" "B-2: com o caminho presente, o df mede o proprio caminho"
assert_nao_contem "$RUN_OUT" 'opt/ciocircle' "B-3: /opt/ciocircle nao aparece (reprovacao)"
# caso 3: nem o caminho nem o pai existem: sobe ate o ancestral existente
printf '%s 100000000\n' "$TMPT" >"$TMPT/df.regras"; : >"$TMPT/df-args.log"
pf "INSTALADOR_PREFIXO_SRV=$TMPT/nada/ciocircle"; assert_rc 0 "disco: sem o caminho e sem o pai, mede o ancestral existente"
assert_eq "$TMPT" "$(tail -1 "$TMPT/df-args.log")" "B-2: mede o ancestral existente mais proximo"
# controle: o df stub volta ao padrao
printf '#!/bin/bash\nprintf "Filesystem 1024-blocks Used Available Capacity Mounted\\nx 1 1 100000000 1pc /\\n"\n' >"$FER/df"

resumo
