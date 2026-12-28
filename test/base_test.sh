#!/usr/bin/env bash
# shellcheck disable=SC2016
# fatia A, install.sh base (D188 §4.1): SEM root real e sem tocar o host. Tudo numa arvore mktemp; todas as ferramentas (nproc, df, swapon, fallocate, mkswap, curl, gpg,
# dpkg, apt-get, apt-cache, apt-mark, sshd) sao STUBS que registram a chamada. O gate roda como usuario comum.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
if [[ $EUID == 0 ]]; then printf 'erro: a suite do base nao roda como root\n' >&2; exit 2; fi

FP_OK="9DC858229FC7DD38854AE2D88D81803C0EBFCD88"; FP_SUB="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
FP_PREF="9DC858229FC7DD38854AE2D88D81803C0EBFCD89"   # difere SO no ultimo hexadecimal (mata o mutante por prefixo)
FER="$TMPT/fer"; CL="$TMPT/clone"; ETC="$TMPT/etc/ciocircle"; SRV="$TMPT/srv/ciocircle"; mkdir -p "$FER" "$TMPT/etc" "$TMPT/srv"; chmod 755 "$TMPT/etc" "$TMPT/srv"
ENT="$TMPT/entrada"; SAI="$TMPT/saida-tty"; LOGC="$TMPT/chamadas.log"; ST="$TMPT/estado"; mkdir -p "$ST"
MEM="$TMPT/meminfo"; SWF="$TMPT/swapfile"; FST="$TMPT/fstab"; KEYR="$TMPT/keyrings"; SRC="$TMPT/docker.sources"; OSR="$TMPT/os-release"; DSK="$TMPT/disco"; DKR="$TMPT/dockerdir"; mkdir -p "$DSK" "$DKR"
cp -a "$RAIZ" "$CL"; rm -rf "$CL/.git"; chmod -R go-w "$CL"
mk() { cat >"$FER/$1"; chmod 755 "$FER/$1"; }
mk nproc <<STUB
#!/bin/bash
printf 'nproc\n' >>"$LOGC"; cat "$ST/cpu" 2>/dev/null || echo 4
STUB
mk df <<STUB
#!/bin/bash
printf 'df\n' >>"$LOGC"; printf 'Filesystem 1K-blocks Used Available Use%% Mounted\nx 1 1 %s 1%% /\n' "\$(f="$ST/disco_kb"; if [[ "\${*: -1}" == "$DKR" && -e "$ST/disco_docker_kb" ]]; then f="$ST/disco_docker_kb"; fi; cat "\$f" 2>/dev/null || echo 104857600)"
STUB
mk swapon <<STUB
#!/bin/bash
printf 'swapon %s\n' "\$*" >>"$LOGC"; if [[ \${1-} == --show ]]; then [[ -e "$ST/swapon_erro" ]] && exit 1; cat "$ST/swap_ativo" 2>/dev/null; exit 0; fi; exit 0
STUB
mk fallocate <<STUB
#!/bin/bash
printf 'fallocate %s\n' "\$*" >>"$LOGC"; : >"\${@: -1}"; chmod 644 "\${@: -1}"   # modo de proposito ERRADO: so o chmod 600 do base corrige
STUB
mk mkswap <<STUB
#!/bin/bash
printf 'mkswap %s\n' "\$*" >>"$LOGC"
STUB
mk curl <<STUB
#!/bin/bash
printf 'curl %s\n' "\$*" >>"$LOGC"; if [[ -e /proc/\$\$/fd/8 || -e /proc/\$\$/fd/9 ]]; then printf 'FD-ABERTO curl\n' >>"$LOGC"; fi
while (( \$# )); do if [[ \$1 == -o ]]; then printf 'CHAVE-FALSA\n' >"\$2"; fi; shift; done; if [[ -e "$ST/curl_rc" ]]; then exit "\$(cat "$ST/curl_rc")"; fi
STUB
mk gpg <<STUB
#!/bin/bash
printf 'gpg %s\n' "\$*" >>"$LOGC"; if [[ -e /proc/\$\$/fd/8 || -e /proc/\$\$/fd/9 ]]; then printf 'FD-ABERTO gpg\n' >>"$LOGC"; fi; cat "$ST/gpgout"
STUB
mk dpkg <<STUB
#!/bin/bash
printf 'dpkg %s\n' "\$*" >>"$LOGC"; echo amd64
STUB
mk dpkg-query <<STUB
#!/bin/bash
printf 'dpkg-query %s\n' "\$*" >>"$LOGC"; if [[ -e "$ST/instalado" ]]; then if [[ "\$*" == *Version* ]]; then cat "$ST/versao_instalada" 2>/dev/null || echo '5:28.0.1-1~ubuntu.24.04~noble'; elif [[ -e "$ST/status_bruto" ]]; then cat "$ST/status_bruto"; elif [[ -e "$ST/hold_aplicado" ]]; then printf 'hold ok installed'; else printf 'install ok installed'; fi; exit 0; fi; exit 1
STUB
mk apt-get <<STUB
#!/bin/bash
printf 'apt-get %s\n' "\$*" >>"$LOGC"; if [[ -e /proc/\$\$/fd/8 || -e /proc/\$\$/fd/9 ]]; then printf 'FD-ABERTO apt-get\n' >>"$LOGC"; fi; printf 'NEEDRESTART=%s\n' "\${NEEDRESTART_MODE-}" >>"$LOGC"
STUB
mk apt-cache <<STUB
#!/bin/bash
printf 'apt-cache %s\n' "\$*" >>"$LOGC"; printf '  Installed: (none)\n  Candidate: %s\n' "\$(cat "$ST/candidato" 2>/dev/null || echo '5:28.0.1-1~ubuntu.24.04~noble')"
STUB
mk apt-mark <<STUB
#!/bin/bash
printf 'apt-mark %s\n' "\$*" >>"$LOGC"; [[ "\$1" == hold ]] && : >"$ST/hold_aplicado"; if [[ -e /proc/\$\$/fd/8 || -e /proc/\$\$/fd/9 ]]; then printf 'FD-ABERTO apt-mark\n' >>"$LOGC"; fi
STUB
mk sshd <<STUB
#!/bin/bash
printf 'sshd %s\n' "\$*" >>"$LOGC"; cat "$ST/sshd" 2>/dev/null || printf 'passwordauthentication no\npermitrootlogin no\n'
STUB

BASE_ARGS=()
TMPS="$TMPT/tmps"; mkdir -p "$TMPS"
mk mktemp <<STUB
#!/bin/bash
printf 'mktemp %s\n' "\$*" >>"$LOGC"; d="\$(/usr/bin/mktemp -d -p "$TMPS")" && printf '%s\n' "\$d"
STUB
reset() {
  rm -rf "${ST:?}"/* "$KEYR" "$SRC" "$SWF"; : >"$LOGC"; : >"$SAI"; : >"$FST"
  printf 'MemTotal:        4096000 kB\nMemFree: 1 kB\n' >"$MEM"
  printf 'ID=ubuntu\nVERSION_CODENAME=noble\n' >"$OSR"
  printf 'pub:-:4096:1:8D81803C0EBFCD88:1:::::scESCA::::::23::0:\nfpr:::::::::%s:\nuid:-::::1::X::Docker Release (CE deb):::::::::0:\nsub:-:4096:1:Z:1::::::s::::::23:\nfpr:::::::::%s:\n' "$FP_OK" "$FP_SUB" >"$ST/gpgout"
  printf '%s\n%s\nINSTALAR\n' "$FP_OK" "$FP_OK" >"$ENT"
  rm -rf "${TMPT:?}/etc" "${TMPT:?}/srv"; mkdir -p "$TMPT/etc" "$TMPT/srv"; chmod 755 "$TMPT/etc" "$TMPT/srv"
}
# base [VAR=valor...] : roda como o roteiro manda (env -i /bin/bash -p CAMINHO base), so com os ganchos de teste
# shellcheck disable=SC2120
base() {
  run timeout 120 setsid -w env -i INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_FERRAMENTAS=$FER" \
    "INSTALADOR_UID_RAIZ=$(id -u)" INSTALADOR_EUID_TESTE=0 "INSTALADOR_UID_ANCORA=$(id -u)" "INSTALADOR_PAIS_ATE=$CL" "INSTALADOR_TRUST_ENTRADA=$ENT" "INSTALADOR_TRUST_SAIDA=$SAI" \
    "INSTALADOR_BASE_MEMINFO=$MEM" "INSTALADOR_BASE_SWAPFILE=$SWF" "INSTALADOR_BASE_FSTAB=$FST" "INSTALADOR_BASE_KEYRINGS=$KEYR" "INSTALADOR_BASE_SOURCES=$SRC" \
    "INSTALADOR_BASE_OSREL=$OSR" "INSTALADOR_BASE_DISCO=$DSK" "INSTALADOR_BASE_DOCKERDIR=$DKR" "$@" /bin/bash -p "$CL/install.sh" base ${BASE_ARGS[@]+"${BASE_ARGS[@]}"}
}
chamou() { grep -c -- "$1" "$LOGC" | tr -d ' '; }

# ---- (1) pontas puras ----
fn() { /bin/bash -c 'source "$1/lib/common.sh"; source "$1/lib/base.sh"; shift; "$@"' _ "$RAIZ" "$@" 2>&1; }
assert_eq "$FP_OK" "$(fn base_normalizar_fp '9dc8 5822 9fc7 dd38 854a e2d8 8d81 803c 0ebf cd88')" "normaliza espacos e minusculas"
assert_eq "$FP_OK" "$(fn base_normalizar_fp '9DC8:5822:9FC7:DD38:854A:E2D8:8D81:803C:0EBF:CD88')" "normaliza dois-pontos"
assert_eq "" "$(fn base_normalizar_fp "${FP_OK:0:39}")" "39 hex nao passa"
assert_eq "" "$(fn base_normalizar_fp "${FP_OK}0")" "41 hex nao passa"
assert_eq "" "$(fn base_normalizar_fp "${FP_OK:0:39}Z")" "nao-hex nao passa"
fn base_fp_igual "$FP_OK" "$FP_OK"; assert_eq 0 $? "igualdade exata passa"
fn base_fp_igual "$FP_OK" "$FP_PREF" >/dev/null; assert_eq 1 $? "difere so no ultimo hex: NAO igual (mata o prefixo)"
fn base_fp_igual "${FP_OK:0:8}" "$FP_OK" >/dev/null; assert_eq 1 $? "prefixo de 8 NAO e igual"
assert_eq "$FP_OK" "$(fn base_fp_do_gpg "$(cat "$ST/gpgout" 2>/dev/null || printf 'pub:x\nfpr:::::::::%s:\nsub:x\nfpr:::::::::%s:\n' "$FP_OK" "$FP_SUB")")" "fp da chave primaria (nao a da subchave)"
assert_eq "" "$(fn base_fp_do_gpg "$(printf 'pub:x\nfpr:::::::::%s:\npub:y\nfpr:::::::::%s:\n' "$FP_OK" "$FP_SUB")")" "duas chaves primarias: recusa"
assert_eq 28 "$(fn base_major_versao '5:28.0.1-1~ubuntu.24.04~noble')" "versao 28 com epoca"
assert_eq 27 "$(fn base_major_versao '27.5.1-1')" "versao 27 sem epoca"
assert_eq 4096 "$(fn base_swap_mb 7000)" "swap com teto de 4096"; assert_eq 3000 "$(fn base_swap_mb 3000)" "swap = RAM abaixo do teto"

# ---- (2) tudo ausente: instala ----
reset; base; assert_rc 0 "base completo"
assert_eq 1 "$(chamou 'fallocate -l 4000M')" "swap: fallocate com o tamanho da RAM (4000 MB, ate 4096)"
assert_eq 600 "$(/usr/bin/stat -c %a "$SWF")" "swapfile 0600"
assert_eq 1 "$(grep -c "^$SWF none swap sw 0 0\$" "$FST")" "fstab: UMA linha do swap"
assert_eq 1 "$(chamou 'mkswap')" "mkswap 1x"
assert_eq 1 "$(chamou 'curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto =https --tlsv1.2 -o .*/docker.asc https://download.docker.com/linux/ubuntu/gpg')" "curl: https, tls1.2, URL oficial fixa"
assert_eq 644 "$(/usr/bin/stat -c %a "$KEYR/docker.asc")" "chave no keyring 0644"
assert_contem "$(cat "$SRC")" "Signed-By: $KEYR/docker.asc" "sources: signed-by com a chave conferida"
assert_contem "$(cat "$SRC")" "Suites: noble" "sources: suite do os-release"
assert_contem "$(cat "$SRC")" "URIs: https://download.docker.com/linux/ubuntu" "sources: HTTPS oficial"
assert_eq 1 "$(chamou 'apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin')" "apt-get install dos 5 pacotes"
assert_eq 1 "$(chamou 'apt-mark hold docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin')" "apt-mark hold dos 5 pacotes"
assert_eq 1 "$(chamou 'apt-get install -y -q unattended-upgrades')" "unattended-upgrades instalado"
assert_eq 0 "$(grep -c 'allow-unauthenticated\|get.docker.com' "$LOGC")" "nunca allow-unauthenticated nem get.docker.com"
assert_eq 0 "$(chamou 'usermod\|gpasswd\|adduser')" "nao mexe em grupo docker de ninguem"

# ---- (3) fingerprint: errado, so-ultimo-hex, formato, confirmacao ----
reset; printf '%s\n%s\nINSTALAR\n' "$FP_PREF" "$FP_PREF" >"$ENT"; base; assert_rc 1 "fp diferindo so no ultimo hex: recusa"
assert_eq 0 "$(chamou 'apt-get install')" "fp errado: NADA instalado"; [[ ! -e $KEYR/docker.asc && ! -e $SRC ]] && ok=1 || ok=0; assert_eq 1 "$ok" "fp errado: nem keyring nem sources"
reset; printf '%s\n%s\n%s\n%s\n%s\nINSTALAR\n' "${FP_OK:0:20}" "$FP_OK" "$FP_PREF" "$FP_OK" "$FP_OK" >"$ENT"; base; assert_rc 0 "formato errado e confirmacao diferente reaproveitam as 3 tentativas"
reset; printf '%s\n%s\nsim\n' "$FP_OK" "$FP_OK" >"$ENT"; base; assert_rc 1 "confirmacao diferente de INSTALAR: cancela"; assert_eq 0 "$(chamou 'apt-get install')" "cancelado: nada instalado"
reset; printf 'a\nb\nc\nd\ne\nf\n' >"$ENT"; base; assert_rc 1 "3 tentativas esgotadas"; assert_eq 0 "$(chamou 'curl')" "3 tentativas: nem baixou a chave"

# ---- (4) chave: duas primarias, versao baixa ----
reset; printf 'pub:x\nfpr:::::::::%s:\npub:y\nfpr:::::::::%s:\n' "$FP_OK" "$FP_OK" >"$ST/gpgout"; base; assert_rc 1 "duas chaves primarias: recusa"; assert_eq 0 "$(chamou 'apt-get install')" "duas chaves: nada instalado"
reset; printf '27.5.1-1~ubuntu.24.04~noble\n' >"$ST/candidato"; base; assert_rc 1 "docker candidato 27: recusa"; assert_eq 0 "$(chamou 'apt-get install')" "versao 27: nada instalado"; assert_eq 0 "$(chamou 'apt-mark hold')" "versao 27: sem hold"

# ---- (4b) C-A1-1: docker-ce JA instalado: a versao INSTALADA tem de ser >= 28 (27 e ilegivel recusam sem hold e sem baixar chave) ----
reset; touch "$ST/instalado"; printf '5:27.5.1-1~ubuntu.24.04~noble\n' >"$ST/versao_instalada"; base; assert_rc 1 "docker instalado 27: recusa"; assert_eq 0 "$(chamou 'apt-mark hold')" "instalado 27: hold NAO reafirmado"; assert_eq 0 "$(chamou 'curl')" "instalado 27: nenhuma chave baixada"; assert_eq 0 "$(chamou 'apt-get install')" "instalado 27: nada instalado"
reset; touch "$ST/instalado"; printf 'lixo\n' >"$ST/versao_instalada"; base; assert_rc 1 "versao instalada ilegivel: recusa"; assert_eq 0 "$(chamou 'apt-mark hold')" "ilegivel: hold NAO reafirmado"
reset; touch "$ST/instalado"; printf '5:28.0.1-1~ubuntu.24.04~noble\n' >"$ST/versao_instalada"; base; assert_rc 0 "docker instalado 28: segue"; assert_eq 1 "$(chamou 'apt-mark hold docker-ce')" "instalado 28: hold reafirmado"; assert_eq 0 "$(chamou 'curl')" "instalado 28: sem baixar chave"
reset; touch "$ST/instalado"; printf '5:29.1.0-1~ubuntu.24.04~noble\n' >"$ST/versao_instalada"; base; assert_rc 0 "docker instalado 29: segue"
# ---- (4c) O-4: needrestart nao interativo SO nas chamadas do apt-get install (a variavel NAO vaza para o resto) ----
reset; base; assert_rc 0 "instalacao completa"; assert_eq 2 "$(chamou 'NEEDRESTART=a')" "NEEDRESTART_MODE=a nas 2 chamadas de apt-get install (Docker e unattended-upgrades)"
assert_eq 0 "$(grep -c 'NEEDRESTART=.\+' "$LOGC" | awk '{print ($1>2)?1:0}')" "nao ha 3a chamada com a variavel (nao foi exportada)"

# ---- (4d) L-A1-2: os descritores 8/9 do terminal NAO chegam a curl, gpg, apt-get nem apt-mark (fechados logo apos a confirmacao) ----
reset; base; assert_rc 0 "instalacao completa"; assert_eq 0 "$(chamou 'FD-ABERTO')" "nenhum curl/gpg/apt herda os descritores do terminal"
reset; touch "$ST/instalado"; base; assert_rc 0 "ja instalado"; assert_eq 0 "$(chamou 'FD-ABERTO')" "ramo ja instalado: apt-mark sem os descritores"
# ---- (4e) L-A1-1: ja instalado SEM o docker.sources/chave do base: so AVISA (origem desconhecida), segue ----
reset; touch "$ST/instalado"; base; assert_rc 0 "ja instalado sem as fontes do base: segue"; assert_contem "$RUN_OUT" 'origem desconhecida' "avisa a origem desconhecida"
reset; base; assert_rc 0 "1a execucao (cria sources e chave)"; touch "$ST/instalado"; : >"$LOGC"; base; assert_nao_contem "$RUN_OUT" 'origem desconhecida' "reexecucao com as fontes do base: sem aviso"
# ---- (4f) B-A1-1: o piso de disco NAO reprova a REEXECUCAO de uma maquina pronta (Docker instalado e swap ativo); so avisa ----
reset; touch "$ST/instalado"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 0 "13 GB livres com Docker e swap prontos: NAO recusa"; assert_contem "$RUN_OUT" 'abaixo de 15 GB' "so avisa"
reset; touch "$ST/instalado"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "13 GB livres, Docker pronto mas SEM swap (RAM < 8 GB): recusa (ainda ha swap por criar)"
reset; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "13 GB livres, swap pronto mas SEM Docker: recusa (ainda ha Docker por instalar)"
reset; printf 'MemTotal:        16384000 kB\n' >"$MEM"; touch "$ST/instalado"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 0 "RAM >= 8 GB, Docker pronto (sem swap necessario): 13 GB passa com aviso"

# ---- (4g) Vigia B-A1-1: 14 GB (numero exato) e FALHA FECHADA ----
reset; touch "$ST/instalado"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 14680064 >"$ST/disco_kb"; base; assert_rc 0 "14 GB, Docker e swap prontos: rc 0"; assert_contem "$RUN_OUT" 'abaixo de 15 GB' "aviso presente"
reset; touch "$ST/instalado"; echo 14680064 >"$ST/disco_kb"; base; assert_rc 1 "14 GB, Docker pronto sem swap, RAM < 8 GB: recusa"
reset; echo 14680064 >"$ST/disco_kb"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; base; assert_rc 1 "14 GB sem Docker: recusa"
reset; touch "$ST/instalado"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 14680064 >"$ST/swapon_erro"; echo 14680064 >"$ST/disco_kb"; base; assert_rc 1 "swapon com erro: conta como trabalho pendente: 14 GB recusa"
# nada le o terminal depois do INSTALAR: entrada com linha EXTRA no fim nao e consumida por ninguem (a execucao termina normalmente)
reset; printf '%s\n%s\nINSTALAR\nEXTRA-NAO-LIDA\n' "$FP_OK" "$FP_OK" >"$ENT"; base; assert_rc 0 "linha extra apos INSTALAR: ignorada, rc 0"

# ---- (4h) BA1-1: fstab SEM newline final: a linha do swap NAO gruda na ultima; S2: disco medido tambem onde fica o Docker ----
reset; printf 'UUID=abc / ext4 defaults 0 1' >"$FST"; base; assert_rc 0 "fstab sem newline final"; assert_eq 1 "$(grep -cxF 'UUID=abc / ext4 defaults 0 1' "$FST")" "linha do / intacta"; assert_eq 1 "$(grep -cxF "$SWF none swap sw 0 0" "$FST")" "linha do swap em linha propria"
reset; printf 'UUID=abc / ext4 defaults 0 1\n' >"$FST"; base; assert_rc 0 "fstab com newline final"; assert_eq 2 "$(wc -l <"$FST" | tr -d ' ')" "sem linha em branco extra"
reset; : >"$FST"; base; assert_eq 1 "$(wc -l <"$FST" | tr -d ' ')" "fstab vazio: so a linha do swap"
reset; echo 104857600 >"$ST/disco_kb"; echo 10485760 >"$ST/disco_docker_kb"; base; assert_rc 1 "/ com 100 GB mas Docker em outro ponto com 10 GB: recusa"
reset; echo 10485760 >"$ST/disco_kb"; echo 104857600 >"$ST/disco_docker_kb"; base; assert_rc 1 "/ com 10 GB (swap) e Docker com 100 GB: recusa (vale o menor)"
reset; echo 104857600 >"$ST/disco_kb"; echo 104857600 >"$ST/disco_docker_kb"; base; assert_rc 0 "ambos com 100 GB: ok"

# ---- (4i) sobreviventes da Ancora na v1.1: A-M02 (trava), A-M03 (guarda do gancho), A-M06 (tmp), A-M08 (os-release sem source), A-M11 (argumento) ----
LOCK="$TMPT/etc/ciocircle-preparar.lock"
reset; : >"$LOCK"; chmod 600 "$LOCK"; flock -n "$LOCK" sleep 30 & HOLD=$!
/usr/bin/sleep 0.3
base; assert_rc 1 "A-M02: trava presa por outro processo: o base RECUSA"; assert_contem "$RUN_OUT" "outro preparar" "A-M02: mensagem da trava"
assert_eq 0 "$(chamou 'fallocate')" "A-M02: trava presa: sem fallocate"; assert_eq 0 "$(chamou 'apt-get')" "A-M02: trava presa: sem apt-get"; assert_eq 0 "$(chamou 'curl')" "A-M02: trava presa: sem curl"; assert_eq 0 "$(chamou 'nproc')" "A-M02: trava presa: nenhum recurso lido"
pkill -KILL -P "$HOLD" 2>/dev/null; kill -KILL "$HOLD" 2>/dev/null; wait "$HOLD" 2>/dev/null
reset; base; assert_rc 0 "A-M02: solta a trava (detentor morto), o base conclui"
# A-M03: TODA linha de gancho INSTALADOR_BASE_* de lib/base.sh traz a guarda inteira (INSTALADOR_TESTE=1 e uid real != 0) NA MESMA linha
assert_eq 8 "$(grep -c 'INSTALADOR_BASE_[A-Z]*-}' lib/base.sh | tr -d ' ')" "A-M03: lib/base.sh tem 8 ganchos (se mudar, a guarda abaixo tem de ser revista)"
# shellcheck disable=SC2016  # $UID e texto literal do padrao
assert_eq 0 "$(grep 'INSTALADOR_BASE_[A-Z]*-}' lib/base.sh | grep -vc 'INSTALADOR_TESTE-} == 1 && \$UID != 0 && -n')" "A-M03: nenhuma linha de gancho sem a guarda inteira"
# A-M08: o root NUNCA faz source: estatico (codigo, sem comentario) E comportamental (um comando dentro do os-release nao roda)
assert_eq 0 "$(sed 's/#.*//' lib/base.sh | grep -cE '(^|[;&|[:space:]])(source|\.)[[:space:]]')" "A-M08: lib/base.sh nao faz source nem ponto"
reset; MARCA="$TMPT/marca-source"; rm -f "$MARCA"; printf 'ID=ubuntu\nVERSION_CODENAME=noble\ntouch %s\n' "$MARCA" >"$OSR"; base; assert_rc 0 "A-M08: os-release com comando: lido como texto"; [[ ! -e $MARCA ]] && ok=1 || ok=0; assert_eq 1 "$ok" "A-M08: o comando dentro do os-release NAO foi executado"
assert_contem "$(cat "$SRC")" "Suites: noble" "A-M08: codename lido do texto"
# A-M06: a pasta temporaria some em TODA saida (fp divergente, duas chaves, sucesso)
reset; rm -rf "${TMPS:?}"/*; FPB="BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"; printf '%s\n%s\nINSTALAR\n' "$FPB" "$FPB" >"$ENT"; base; assert_rc 1 "A-M06: fp divergente: recusa"; assert_eq 1 "$(chamou 'mktemp')" "A-M06: o mktemp foi chamado"; assert_eq 0 "$(find "$TMPS" -mindepth 1 | wc -l | tr -d ' ')" "A-M06: nenhuma pasta temporaria sobrou (divergente)"
reset; rm -rf "${TMPS:?}"/*; printf 'pub:x\nfpr:::::::::%s:\npub:y\nfpr:::::::::%s:\n' "$FP_OK" "$FP_OK" >"$ST/gpgout"; base; assert_rc 1 "A-M06: duas chaves: recusa"; assert_eq 0 "$(find "$TMPS" -mindepth 1 | wc -l | tr -d ' ')" "A-M06: nenhuma pasta temporaria sobrou (duas chaves)"
reset; rm -rf "${TMPS:?}"/*; base; assert_rc 0 "A-M06: sucesso"; assert_eq 0 "$(find "$TMPS" -mindepth 1 | wc -l | tr -d ' ')" "A-M06: nenhuma pasta temporaria sobrou (sucesso)"
# A-M11: argumento extra e RECUSADO com motivo, sem tocar em nada
reset; BASE_ARGS=(--qualquer); base; assert_rc 2 "A-M11: argumento extra: rc 2"; assert_contem "$RUN_OUT" "argumento desconhecido: --qualquer" "A-M11: motivo"; assert_eq 0 "$(chamou 'nproc')" "A-M11: nada rodou"; BASE_ARGS=()

# A-M01: o lib/base.sh NAO e conferido pelo install.sh; quem protege o root e a ORDEM (prep_clone_ok ANTES do source). base.sh gravavel por grupo + linha de topo
# que cria uma marca: o base RECUSA (rc 1) e a marca NAO existe (o arquivo nunca foi carregado)
reset; MARCA1="$TMPT/marca-base-adulterado"; rm -f "$MARCA1"; cp -p "$CL/lib/base.sh" "$TMPT/base.sh.orig"
chmod u+w "$CL/lib/base.sh"; { printf 'touch %s\n' "$MARCA1"; cat "$TMPT/base.sh.orig"; } >"$CL/lib/base.sh"; chmod 664 "$CL/lib/base.sh"
base; assert_rc 1 "A-M01: lib/base.sh gravavel por grupo: o base RECUSA"; assert_contem "$RUN_OUT" "lib/base.sh precisa ser do root e nao gravavel" "A-M01: motivo"
[[ ! -e $MARCA1 ]] && ok=1 || ok=0; assert_eq 1 "$ok" "A-M01: o base.sh adulterado NAO foi executado (marca ausente)"; assert_eq 0 "$(chamou 'nproc')" "A-M01: nada rodou"
cp -p "$TMPT/base.sh.orig" "$CL/lib/base.sh"; chmod 644 "$CL/lib/base.sh"; reset; base; assert_rc 0 "A-M01: restaurado: o base conclui (controle)"

# ---- (4j) ENS-E2 (achado do ensaio na VM): o swap criado pelo PROPRIO base entra na conta do piso (o piso mede como se ele nao existisse) ----
# 1a execucao interrompida (cancelou) com 17 GB livres: cria o swap (disco cai para 13 GB); a 2a execucao NAO pode recusar por disco
reset; echo 17825792 >"$ST/disco_kb"; printf '%s\n%s\nnao\n' "$FP_OK" "$FP_OK" >"$ENT"; base; assert_rc 1 "ENS-E2: 1a execucao interrompida: cancelou"; assert_eq 1 "$(chamou 'fallocate')" "ENS-E2: o swap foi criado"
truncate -s 3915M "$SWF"; printf '%s\n' "$SWF 3915M" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; printf '%s\n%s\nINSTALAR\n' "$FP_OK" "$FP_OK" >"$ENT"; : >"$LOGC"
base; assert_rc 0 "ENS-E2: 2a execucao com 13 GB livres + swap do base de 3,8 GB (= 17 GB): NAO recusa por disco e conclui"; assert_eq 1 "$(chamou 'apt-get install -y -q docker-ce')" "ENS-E2: chegou ao Docker"
# a soma so vale para o swap ATIVO e arquivo comum do base: swapfile existe mas INATIVO = nao soma (13 GB recusa); disco realmente pequeno continua recusando
reset; truncate -s 3915M "$SWF"; printf '/outro/swap 1G\n' >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "ENS-E2: swapfile do base existe mas INATIVO (outro swap ativo): nao entra na conta, 13 GB recusa"
reset; truncate -s 3915M "$SWF"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "ENS-E2: swapfile inativo nao entra na conta: 13 GB recusa"
reset; truncate -s 3915M "$SWF"; printf '%s\n' "$SWF 3915M" >"$ST/swap_ativo"; echo 8388608 >"$ST/disco_kb"; base; assert_rc 1 "ENS-E2: 8 GB + swap de 3,8 GB = 11,8 GB < 15: recusa"
reset; truncate -s 3915M "$SWF"; printf '%s\n' "$SWF 3915M" >"$ST/swap_ativo"; echo 11534336 >"$ST/disco_kb"; base; assert_rc 1 "ENS-E2: 11 GB + swap de 3,8 GB = 14,8 GB (< 15) sem Docker: recusa"

# ---- (4k) ENS-E2b (achado do ensaio na VM, r4): depois do apt-mark hold o dpkg informa "hold ok installed"; a maquina PRONTA nao pede fp nem INSTALAR ----
CT_INST='install ok installed'; CT_HOLD='hold ok installed'
reset; touch "$ST/instalado"; assert_eq "$CT_INST" "$("$FER/dpkg-query" -W -f='${Status}' docker-ce)" "contrato: stub antes do hold = 'install ok installed'"
"$FER/apt-mark" hold docker-ce; assert_eq "$CT_HOLD" "$("$FER/dpkg-query" -W -f='${Status}' docker-ce)" "contrato: stub depois do apt-mark hold = 'hold ok installed'"
reset; touch "$ST/instalado" "$ST/hold_aplicado"; printf '5:28.0.1-1~ubuntu.24.04~noble\n' >"$ST/versao_instalada"; : >"$ENT"; base; assert_rc 0 "ENS-E2b: Docker pronto em hold, sem digitar nada: rc 0"; assert_contem "$RUN_OUT" 'hold reafirmado' "ENS-E2b: imprime 'hold reafirmado'"; assert_eq 0 "$(chamou 'curl')" "ENS-E2b: nao baixa a chave"; assert_eq 0 "$(chamou 'apt-get install -y -q docker-ce')" "ENS-E2b: nao instala o Docker"; assert_eq 1 "$(chamou 'dpkg-query -W -f=${Version} docker-ce')" "ENS-E2b: confere a versao instalada (C-A1-1)"; assert_eq 0 "$(grep -c 'Digite' <<<"$RUN_OUT")" "ENS-E2b: nao pede fingerprint nem INSTALAR"
reset; touch "$ST/instalado" "$ST/hold_aplicado"; printf '5:27.5.1-1~ubuntu.24.04~noble\n' >"$ST/versao_instalada"; : >"$ENT"; base; assert_rc 1 "ENS-E2b: em hold com versao 27: recusa (C-A1-1 vale com hold)"; assert_eq 0 "$(chamou 'apt-mark hold')" "ENS-E2b: versao 27 em hold: hold NAO reafirmado"
reset; touch "$ST/instalado" "$ST/hold_aplicado"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; : >"$ENT"; base; assert_rc 0 "ENS-E2b: 13 GB, Docker em hold e swap prontos: NAO recusa"; assert_contem "$RUN_OUT" 'abaixo de 15 GB' "ENS-E2b: so avisa"
for st in 'install ok installed' 'hold ok installed'; do
  reset; touch "$ST/instalado"; printf '%s' "$st" >"$ST/status_bruto"; : >"$ENT"; base; assert_rc 0 "Status '$st': instalado, rc 0"; assert_contem "$RUN_OUT" 'ja instalado' "Status '$st': ramo ja instalado"
done
for st in 'deinstall ok config-files' 'deinstall ok installed' 'purge ok not-installed' 'install ok half-installed' 'install ok unpacked' 'hold ok config-files' 'install ok installed extra' 'xinstall ok installed' ''; do
  reset; touch "$ST/instalado"; printf '%s' "$st" >"$ST/status_bruto"; base
  assert_eq 0 "$(grep -c 'ja instalado' <<<"$RUN_OUT")" "Status '$st': NAO conta como instalado"; assert_eq 1 "$(chamou 'apt-get install -y -q docker-ce')" "Status '$st': segue para a instalacao"
done
reset; truncate -s 3915M "$SWF"; printf '%s\n' "${SWF}2 3915M" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "O-1: so ${SWF##*/}2 ativo e ${SWF##*/} inativo: nao soma, 13 GB recusa"

for st in 'deinstall ok installed' 'install ok installed extra'; do reset; touch "$ST/instalado"; printf '%s' "$st" >"$ST/status_bruto"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 1 "Status '$st' (nao instalado de verdade): trabalho pendente, 13 GB recusa"; done
reset; echo 28 >"$ST/curl_rc"; base; assert_rc 1 "A1b: curl estourou o tempo (28): recusa"; assert_contem "$RUN_OUT" 'estourou o tempo' "A1b: mensagem clara"; assert_eq 0 "$(chamou 'apt-get install -y -q docker-ce')" "A1b: nada instalado"; reset; echo 6 >"$ST/curl_rc"; base; assert_contem "$RUN_OUT" 'download da chave da Docker falhou' "A1b: outro erro do curl: mensagem geral"; reset; truncate -s 20G "$SWF"; printf '%s\n' "$SWF 20G" >"$ST/swap_ativo"; echo 10485760 >"$ST/disco_kb"; base; assert_rc 1 "O-2: swapfile de 20 GB do operador soma so o teto (RAM 4 GB), disco 10 GB: recusa"; reset; truncate -s 4000M "$SWF"; printf '%s\n' "$SWF 4000M" >"$ST/swap_ativo"; echo 11632640 >"$ST/disco_kb"; base; assert_rc 0 "O-2: limite exato (disco + teto = 15 GB): passa"; reset; truncate -s 4000M "$SWF"; printf '%s\n' "$SWF 4000M" >"$ST/swap_ativo"; echo 11632639 >"$ST/disco_kb"; base; assert_rc 1 "O-2: 1 KB abaixo do limite exato: recusa"; reset; printf 'MemTotal:        8388608 kB\n' >"$MEM"; truncate -s 20G "$SWF"; printf '%s\n' "$SWF 20G" >"$ST/swap_ativo"; echo 12058624 >"$ST/disco_kb"; base; assert_rc 1 "O-2: RAM >= 8 GB: a soma e ZERO (swapfile do operador), 11,5 GB recusa"; reset; truncate -s 2G "$SWF"; printf '%s\n' "$SWF 2G" >"$ST/swap_ativo"; echo 13631488 >"$ST/disco_kb"; base; assert_rc 0 "O-2 (residual registrado): swap alheio MENOR que o teto soma o tamanho real: 13 GB + 2 GB = 15 GB passa"; reset; printf 'MemTotal:        6291456 kB\n' >"$MEM"; truncate -s 6000M "$SWF"; printf '%s\n' "$SWF 6000M" >"$ST/swap_ativo"; echo 11534335 >"$ST/disco_kb"; base; assert_rc 1 "O-2: RAM 6 GB, swapfile de 6000 MB: o teto e min(RAM,4096)=4096 MB (1 KB abaixo do piso: recusa)"; reset; printf 'MemTotal:        6291456 kB\n' >"$MEM"; truncate -s 6000M "$SWF"; printf '%s\n' "$SWF 6000M" >"$ST/swap_ativo"; echo 11534336 >"$ST/disco_kb"; base; assert_rc 0 "O-2: RAM 6 GB: com o teto exato de 4096 MB o piso de 15 GB e atingido: passa"
# ---- (5) recursos ----
reset; echo 0 >"$ST/cpu"; base; assert_rc 1 "0 CPU (nproc ilegivel): recusa"; assert_eq 0 "$(chamou 'fallocate')" "recusa antes de criar swap"
reset; echo 1 >"$ST/cpu"; base; assert_rc 0 "1 CPU: NAO recusa (piso 1, VM da Magalu)"; assert_contem "$RUN_OUT" "1 vCPU" "1 CPU: avisa"
reset; echo 2 >"$ST/cpu"; base; assert_rc 0 "2 CPU: ok"; assert_nao_contem "$RUN_OUT" "vCPU (abaixo" "2 CPU: sem aviso"
reset; printf 'MemTotal:        1024000 kB\n' >"$MEM"; base; assert_rc 1 "RAM de 1 GB: recusa"
reset; printf 'MemTotal:        3583999 kB\n' >"$MEM"; base; assert_rc 1 "RAM 3499 MB: recusa (limite exato, Vigia P-1)"
reset; printf 'MemTotal:        3584000 kB\n' >"$MEM"; base; assert_rc 0 "RAM 3500 MB: passa (limite exato)"
reset; printf 'MemTotal:        4009000 kB\nMemAvailable:      100000 kB\n' >"$MEM"; base; assert_rc 0 "MemTotal 3915 MB e MemAvailable baixo: passa (o piso mede o total)"
reset; printf 'MemTotal:        2048000 kB\nMemAvailable:     9000000 kB\n' >"$MEM"; base; assert_rc 1 "MemTotal baixo e MemAvailable alto: recusa (o piso mede o total)"
reset; echo 8388608 >"$ST/disco_kb"; base; assert_rc 1 "disco livre de 8 GB: recusa (piso 15 GB)"
reset; echo 15728639 >"$ST/disco_kb"; base; assert_rc 1 "disco livre 14,99 GB: recusa"
reset; echo 15728640 >"$ST/disco_kb"; base; assert_rc 0 "disco livre 15 GB: passa (VM de 20 GB)"
reset; printf 'MemTotal:        16384000 kB\n' >"$MEM"; base; assert_rc 0 "RAM 16 GB"; assert_eq 0 "$(chamou 'fallocate')" "RAM >= 8 GB: sem swap"

# ---- (6) idempotencia: segunda execucao ----
reset; base; assert_rc 0 "1a execucao"; : >"$LOGC"; touch "$ST/instalado"; printf '%s\n' "$SWF 1G" >"$ST/swap_ativo"; : >"$ENT"
base; assert_rc 0 "2a execucao com docker instalado e swap ativo"
assert_eq 0 "$(chamou 'fallocate')" "2a: swap nao recriado"; assert_eq 1 "$(grep -c "^$SWF none swap sw 0 0\$" "$FST")" "2a: fstab continua com UMA linha"
assert_eq 0 "$(chamou 'curl')" "2a: nao baixa a chave de novo"; assert_eq 1 "$(chamou 'apt-mark hold')" "2a: hold reafirmado"
reset; : >"$SWF"; base; assert_rc 1 "swapfile existente e nao ativo: recusa sem sobrescrever"

# fstab ja tem a linha e o swap nao esta ativo: nao duplica
reset; printf '%s\n' "$SWF none swap sw 0 0" >"$FST"; base; assert_rc 0 "fstab ja com a linha, swap inativo"; assert_eq 1 "$(grep -c "^$SWF none swap sw 0 0\$" "$FST")" "fstab: continua com UMA linha (sem duplicar)"

# ---- (7) sshd: so avisa por NOME, nunca edita ----
reset; printf 'passwordauthentication yes\npermitrootlogin yes\n' >"$ST/sshd"; base; assert_rc 0 "sshd inseguro nao falha a base"
assert_contem "$RUN_OUT" "PasswordAuthentication" "avisa PasswordAuthentication"; assert_contem "$RUN_OUT" "PermitRootLogin" "avisa PermitRootLogin"
assert_eq 1 "$(chamou 'sshd -T')" "so le (sshd -T)"
# ---- (8) estaticos ----
assert_eq 0 "$(grep -v '^[[:space:]]*#' lib/base.sh | grep -Ec 'get\.docker\.com|allow-unauthenticated|apt-key|--insecure|curl[^|]*\| *(ba)?sh')" "lib/base.sh: nunca get.docker.com, allow-unauthenticated, apt-key, --insecure nem curl|sh"
assert_eq 1 "$(grep -c 'prep_ext curl' lib/base.sh)" "lib/base.sh: UM unico curl"
# ---- (9) a excecao do curl no higiene_test (L-12 #3): UMA linha INTEIRA, exatamente 1 vez, so em lib/base.sh ----
LINHA="  prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2 -o \"\$tmp/docker.asc\" https://download.docker.com/linux/ubuntu/gpg || rc=\$?"
assert_eq 1 "$(grep -Fxc -e "$LINHA" lib/base.sh)" "a linha do download existe EXATAMENTE 1 vez em lib/base.sh"
assert_eq 0 "$(grep -rFxl -e "$LINHA" lib bin install.sh 2>/dev/null | grep -vc '^lib/base.sh$')" "a linha do download nao existe em nenhum outro arquivo de codigo"
assert_eq 0 "$(grep -c -e '-k ' -e '--insecure' -e ' -L ' <<<"$LINHA")" "a linha nao tem -k nem -L"
# hg MUTACAO_PY : copia a arvore, muta lib/base.sh (e outros) e roda o higiene_test DA COPIA; imprime o rc
hg() {
  local d="$TMPT/hg"; rm -rf "$d"; cp -a "$RAIZ" "$d"; rm -rf "$d/.git"; git -C "$d" init -q 2>/dev/null
  python3 - "$d" "$LINHA" "$1" <<'PY'
import sys
d,linha,mut=sys.argv[1:4]
p=d+'/lib/base.sh'; s=open(p).read()
if mut=='sem-proto': s=s.replace("--proto '=https' ","",1)
elif mut=='http': s=s.replace(linha, linha.replace("https://","http://",1),1)
elif mut=='segundo-curl': s=s.replace(linha, linha+"; curl http://x.invalid",1)
elif mut=='prefixo-mais-curl': s=s.replace(linha, "  prep_ext curl --fail --silent --show-error --proto '=https' --tlsv1.2 -o x https://download.docker.com/linux/ubuntu/gpg; curl http://x.invalid",1)
elif mut=='duplicada': s=s.replace(linha, linha+"\n"+linha,1)
elif mut=='wget': s+="\nwget http://x.invalid\n"
elif mut=='outro-arquivo': q=d+'/lib/input.sh'; t=open(q).read(); open(q,'w').write(t+"\n"+linha+"\n")
elif mut=='nenhuma': pass
open(p,'w').write(s)
PY
  timeout 120 bash "$d/test/higiene_test.sh" >/dev/null 2>&1; echo $?
}
assert_eq 0 "$(hg nenhuma)" "higiene VERDE com a excecao intacta (controle)"
for m in sem-proto http segundo-curl prefixo-mais-curl wget; do assert_eq 1 "$(hg "$m")" "higiene REPROVA a variante '$m'"; done
# a linha em OUTRO arquivo passa no filtro por desenho; quem a pega e a contagem acima (aqui provada contra a copia mutada)
hg outro-arquivo >/dev/null
assert_eq 1 "$(grep -rFxl -e "$LINHA" "$TMPT/hg/lib" "$TMPT/hg/bin" "$TMPT/hg/install.sh" 2>/dev/null | grep -vc '/lib/base.sh$')" "a contagem de 'so em lib/base.sh' PEGA a linha copiada em outro arquivo"
# a linha duplicada: o filtro isenta as duas, quem a pega e a contagem de EXATAMENTE 1
hg duplicada >/dev/null
assert_eq 2 "$(grep -Fxc -e "$LINHA" "$TMPT/hg/lib/base.sh")" "a contagem de 'exatamente 1' PEGA a linha duplicada"
resumo
