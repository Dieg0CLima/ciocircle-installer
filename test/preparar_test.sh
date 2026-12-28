#!/usr/bin/env bash
# fatia E2, install.sh preparar: SEM root real e sem tocar o host. Tudo numa arvore mktemp; stubs de getent/useradd/install/stat sobre um passwd e um group
# FALSOS; o stub de install e um ENVELOPE (registra -o/-g e executa o install -d -m REAL sem eles). O gate roda como usuario comum: a suite RECUSA EUID 0.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1

# guarda: a suite nao roda como root (em root real os ganchos sao ignorados e o teste operaria em /etc DE VERDADE)
guarda_nao_root() { [[ ${1-} != 0 ]]; }
assert_eq 1 "$(guarda_nao_root 1000 && echo 1 || echo 0)" "guarda: uid 1000 pode rodar a suite"
assert_eq 0 "$(guarda_nao_root 0 && echo 1 || echo 0)" "guarda: uid 0 e RECUSADO (EUID injetado)"
if ! guarda_nao_root "$EUID"; then printf 'erro: a suite do preparar nao roda como root\n' >&2; exit 2; fi

FP="SHA256:$(printf 'A%.0s' $(seq 43))"; FP2="SHA256:$(printf 'B%.0s' $(seq 43))"
SHA="$(printf 'a%.0s' $(seq 64))"; SHA2="$(printf 'b%.0s' $(seq 64))"
ETC="$TMPT/etc/ciocircle"; SRV="$TMPT/srv/ciocircle"; FER="$TMPT/fer"; CL="$TMPT/clone"; mkdir -p "$TMPT/etc" "$TMPT/srv" "$FER"; chmod 755 "$TMPT/etc" "$TMPT/srv"
PW="$TMPT/passwd"; GR="$TMPT/group"; TAB="$TMPT/stat.tab"; LOGU="$TMPT/useradd.log"; LOGI="$TMPT/install.log"; ENT="$TMPT/entrada"; SAI="$TMPT/saida-tty"; NOL="$TMPT/nologin"
: >"$NOL"; chmod 755 "$NOL"
# copia do clone (sem .git): o preparar confere dono/modo do clone e os testes alteram a copia
cp -a "$RAIZ" "$CL"; rm -rf "$CL/.git"; chmod -R go-w "$CL"
cat >"$FER/getent" <<STUB
#!/bin/bash
case "\$1" in
  passwd) grep -E "^\$2:" "$PW" ;;
  group) if [[ -z \${2-} ]]; then cat "$GR"; else grep -E "^\$2:|^[^:]*:[^:]*:\$2:" "$GR"; fi ;;
  *) exit 2 ;;
esac
STUB
cat >"$FER/useradd" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGU"
printf 'ciocircle:x:999:999::/nonexistent:$NOL\n' >>"$PW"
printf 'ciocircle:x:999:\n' >>"$GR"
sed -i 's/^docker:x:998:.*/docker:x:998:ciocircle/' "$GR"
STUB
# envelope do install: registra os argumentos, executa o install -d -m REAL sem -o/-g e grava dono/grupo/modo na tabela do stat
cat >"$FER/install" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$LOGI"
if [[ -n \${INSTALADOR_STUB_INSTALL_FALHA-} && \$(wc -l <"$LOGI") == \$INSTALADOR_STUB_INSTALL_FALHA ]]; then exit 1; fi
modo=''; dono=''; grupo=''; args=()
while (( \$# )); do case \$1 in -d) shift ;; -m) modo=\$2; shift 2 ;; -o) dono=\$2; shift 2 ;; -g) grupo=\$2; shift 2 ;; --) shift ;; *) args+=("\$1"); shift ;; esac; done
/usr/bin/install -d -m "\$modo" -- "\${args[@]}" || exit 1
printf '%s %s %s %s\n' "\${args[0]}" "\$dono" "\$grupo" "\$((8#\$modo))" | sed 's/ \([0-9]*\)\$/ \1/' >>"$TAB"
STUB
cat >"$FER/stat" <<STUB
#!/bin/bash
fmt=\$2; p=\${@: -1}
if [[ \$fmt == '%u %a' ]] && ovr=\$(grep -F -m1 "\$p " "$TMPT/stat.ovr" 2>/dev/null) && [[ -n \$ovr ]]; then read -r _ u m <<<"\$ovr"; printf '%s %s\n' "\$u" "\$m"; exit 0; fi
if [[ \$fmt == '%u:%g %a' ]] && ovr=\$(grep -F -m1 "\$p " "$TMPT/stat.ovr2" 2>/dev/null) && [[ -n \$ovr ]]; then read -r _ ug m <<<"\$ovr"; printf '%s %s\n' "\$ug" "\$m"; exit 0; fi
linha=\$(grep -F "\$p " "$TAB" 2>/dev/null | tail -1)
if [[ -n \$linha ]]; then
  read -r _ dono grupo modo <<<"\$linha"; modo=\$(printf '%o' "\$modo")
  # CORR-ENS-1 (L-12): '%u:%g %a' = NUMEROS da mesma linha da tabela + passwd/group falsos; root = uid do runner de teste (PREP_RAIZ_UID, o runner nao e root) e gid do grupo root falso
  if [[ \$fmt == '%u:%g %a' ]]; then if [[ \$dono == root ]]; then u=\$(id -u); else u=\$(grep -m1 "^\$dono:" "$PW" | cut -d: -f3); fi; g=\$(grep -m1 "^\$grupo:" "$GR" | cut -d: -f3); printf '%s:%s %s\n' "\$u" "\$g" "\$modo"; exit 0; fi
  case "\$fmt" in '%U %G %a') printf '%s %s %s\n' "\$dono" "\$grupo" "\$modo"; exit 0 ;; '%U %a') printf '%s %s\n' "\$dono" "\$modo"; exit 0 ;; esac
fi
exec /usr/bin/stat "\$@"
STUB
chmod 755 "$FER"/*

# estado inicial "limpo": passwd/group de um servidor com docker e sem ciocircle; nada nas pastas
reset() {
  : >"$TMPT/stat.ovr"
  printf 'root:x:0:0::/root:/bin/bash\n' >"$PW"; printf 'root:x:0:\ndocker:x:998:\n' >"$GR"
  rm -rf "${TMPT:?}/etc" "${TMPT:?}/srv"; mkdir -p "$TMPT/etc" "$TMPT/srv"; chmod 755 "$TMPT/etc" "$TMPT/srv"; : >"$TAB"; : >"$LOGU"; : >"$LOGI"; : >"$SAI"
  printf '%s\n%s\n%s\n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"
}
# prep [VAR=valor...] : roda o preparar como o roteiro manda (env -i /bin/bash -p CAMINHO), so com os ganchos de teste
prep() {
  run setsid -w env -i INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_FERRAMENTAS=$FER" "INSTALADOR_NOLOGIN=$NOL" \
    "INSTALADOR_UID_RAIZ=$(id -u)" INSTALADOR_EUID_TESTE=0 "INSTALADOR_UID_ANCORA=$(id -u)" "INSTALADOR_PAIS_ATE=$CL" "INSTALADOR_TRUST_ENTRADA=$ENT" "INSTALADOR_TRUST_SAIDA=$SAI" \
    "$@" /bin/bash -p "$CL/install.sh" preparar ${PREP_ARGS-}
}
nlog() { wc -l <"$1" | tr -d ' '; }

# ---- (1) tudo ausente: cria na ordem, useradd EXATO ja com -G docker, modos REAIS, ancora 0644 ----
reset; prep; assert_rc 0 "tudo ausente: cria"
assert_eq "--system --user-group --no-create-home --home-dir /nonexistent --shell $NOL -G docker ciocircle" "$(cat "$LOGU")" "useradd com a forma EXATA (N-E2-1), 1 chamada"
assert_eq "$(printf '%s\n' "-d -m 0755 -o root -g root -- $ETC" "-d -m 0700 -o ciocircle -g ciocircle -- $ETC/secrets" "-d -m 0755 -o root -g root -- $SRV" "-d -m 0700 -o ciocircle -g ciocircle -- $SRV/home" "-d -m 0700 -o ciocircle -g ciocircle -- $SRV/home/.docker" "-d -m 0755 -o ciocircle -g ciocircle -- $SRV/instalador" "-d -m 0750 -o ciocircle -g ciocircle -- $SRV/saida")" "$(cat "$LOGI")" "7 install -d na ordem pai-antes-de-filho, com dono e modo EXPLICITOS"
for d in "$ETC:755" "$ETC/secrets:700" "$SRV:755" "$SRV/home:700" "$SRV/home/.docker:700" "$SRV/instalador:755" "$SRV/saida:750"; do assert_eq "${d##*:}" "$(/usr/bin/stat -c %a "${d%%:*}")" "modo REAL de ${d%%:*}"; done
assert_eq "TRUST_SIGNER_FP=$FP
TRUST_COSIGN_PUB_SHA256=$SHA" "$(cat "$ETC/trust.env")" "trust.env com os valores digitados"
assert_eq 644 "$(/usr/bin/stat -c %a "$ETC/trust.env")" "trust.env 0644"
assert_contem "$RUN_OUT" 'PROXIMOS PASSOS' "imprime o bloco de proximos passos"
assert_nao_contem "$RUN_OUT" "$FP" "nunca ecoa o fingerprint"; assert_nao_contem "$RUN_OUT" "$SHA" "nunca ecoa o sha256"

# ---- (2) tudo igual: segunda execucao nao escreve nada ----
: >"$LOGU"; : >"$LOGI"; HASH1="$(find "$TMPT/etc" "$TMPT/srv" -type f -exec sha256sum {} + | sort | sha256sum)"
printf '%s\n%s\n%s\n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"
prep; assert_rc 0 "tudo igual: confirma"; assert_contem "$RUN_OUT" 'nada a fazer' "diz que nada ha a fazer"
assert_eq 0 "$(nlog "$LOGU")" "tudo igual: useradd NAO chamado"; assert_eq 0 "$(nlog "$LOGI")" "tudo igual: nenhum install"
assert_eq "$HASH1" "$(find "$TMPT/etc" "$TMPT/srv" -type f -exec sha256sum {} + | sort | sha256sum)" "tudo igual: arquivos intactos"
# ---- (3) ancora existente DIFERENTE: PARA sem escrever; troca de chave e decisao do PO ----
printf '%s\n%s\n%s\n%s\n' "$FP2" "$FP2" "$SHA2" "$SHA2" >"$ENT"; prep; assert_rc 1 "ancora diferente: para"
assert_contem "$RUN_OUT" 'DIFERENTE' "diz que e diferente"; assert_nao_contem "$RUN_OUT" "$FP2" "nao ecoa o digitado"; assert_nao_contem "$RUN_OUT" "$FP" "nao ecoa o existente"
assert_eq "TRUST_SIGNER_FP=$FP
TRUST_COSIGN_PUB_SHA256=$SHA" "$(cat "$ETC/trust.env")" "ancora diferente: trust.env NAO foi tocado"

# ---- (4) cada estado "diferente" para ANTES de pedir digitacao e sem escrever ----
# caso NOME PREPARO-do-estado (funcao) -> rc 1, mensagem cita ALVO, nada escrito, entrada nao lida
nada_escrito() { assert_eq 0 "$(nlog "$LOGU")" "$1: useradd NAO chamado"; assert_eq 0 "$(nlog "$LOGI")" "$1: nenhum install"; assert_eq 0 "$(nlog "$SAI")" "$1: nenhuma digitacao pedida"; }
para() { # NOME ALVO
  prep; assert_rc 1 "$1: para"; assert_contem "$RUN_OUT" "$2" "$1: cita $2"; nada_escrito "$1"; assert_contem "$RUN_OUT" 'PAROU' "$1: diz PAROU"
}
base_usuario() { reset; printf 'ciocircle:x:999:999::/nonexistent:%s\n' "$NOL" >>"$PW"; printf 'ciocircle:x:999:\n' >>"$GR"; sed -i 's/^docker:x:998:.*/docker:x:998:ciocircle/' "$GR"; }
base_usuario; sed -i 's/^ciocircle:x:999:999/ciocircle:x:0:999/' "$PW"; para "uid 0" ciocircle
base_usuario; sed -i "s|:$NOL\$|:/bin/bash|" "$PW"; para "shell de login" shell
base_usuario; sed -i 's|:/nonexistent:|:/home/x:|' "$PW"; para "home" home
base_usuario; sed -i 's/^ciocircle:x:999:999/ciocircle:x:999:998/' "$PW"; para "grupo primario" grupo
base_usuario; sed -i 's/^docker:x:998:.*/docker:x:998:/' "$GR"; para "docker faltando" docker
base_usuario; printf 'extra:x:997:ciocircle\n' >>"$GR"; para "suplementar a mais" suplementar
reset; printf 'ciocircle:x:999:\n' >>"$GR"; para "grupo orfao" orfao
base_usuario; rm -f "$NOL"; para "nologin ausente" nologin; : >"$NOL"; chmod 755 "$NOL"
reset; printf 'root:x:0:\n' >"$GR"; para "grupo docker ausente" docker
# diretorios: cada um dos 7 por atributo, com o usuario ja criado
base_dirs() { base_usuario; mkdir -p "$ETC/secrets" "$SRV/home/.docker" "$SRV/instalador" "$SRV/saida"; chmod 755 "$ETC" "$SRV" "$SRV/instalador"; chmod 700 "$ETC/secrets" "$SRV/home" "$SRV/home/.docker"; chmod 750 "$SRV/saida"
  : >"$TAB"; for d in "$ETC root root 493" "$ETC/secrets ciocircle ciocircle 448" "$SRV root root 493" "$SRV/home ciocircle ciocircle 448" "$SRV/home/.docker ciocircle ciocircle 448" "$SRV/instalador ciocircle ciocircle 493" "$SRV/saida ciocircle ciocircle 488"; do printf '%s\n' "$d" >>"$TAB"; done; : >"$LOGU"; : >"$LOGI"; : >"$SAI"
  printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\n' "$FP" "$SHA" >"$ETC/trust.env"; chmod 644 "$ETC/trust.env"; printf 'x\n' >"$TAB.s"; }
tab_set() { sed -i "s|^$1 .*|$1 $2|" "$TAB"; }
base_dirs; prep; assert_rc 0 "controle: tudo igual com o usuario e as 7 pastas confere"
for alvo in "$ETC" "$ETC/secrets" "$SRV" "$SRV/home" "$SRV/home/.docker" "$SRV/instalador" "$SRV/saida"; do
  base_dirs; tab_set "$alvo" "outrem outrem 493"; para "dono de ${alvo#"$TMPT"/}" "${alvo#"$TMPT"/}"
  base_dirs; tab_set "$alvo" "$(grep -F "$alvo " "$TAB" | cut -d' ' -f2,3) 511"; para "modo de ${alvo#"$TMPT"/}" "${alvo#"$TMPT"/}"
done
base_dirs; rm -rf "$SRV/saida"; ln -s "$TMPT" "$SRV/saida"; para "link no lugar da pasta" saida
base_dirs; rm -rf "$SRV/saida"; : >"$SRV/saida"; para "arquivo no lugar da pasta" saida
base_dirs; chmod 777 "$TMPT/srv"; para "pasta pai gravavel por outros" "$TMPT/srv"; chmod 755 "$TMPT/srv"


# ---- (5) digitacao: sem terminal, formato, confirmacao, tentativas; nada escrito; valores nunca ecoados ----
sem_escrita() { assert_eq 0 "$(nlog "$LOGU")" "$1: useradd NAO chamado"; assert_eq 0 "$(nlog "$LOGI")" "$1: nenhum install"; assert_sem_arquivo "$ETC/trust.env" "$1: sem trust.env"; }
reset; prep INSTALADOR_TRUST_ENTRADA=/nao/existe; assert_rc 1 "sem entrada (sem terminal): recusa"; assert_contem "$RUN_OUT" 'sem terminal' "diz sem terminal"; sem_escrita "sem terminal"
reset; printf '%s\n' 'SHA256:curto' 'SHA256:curto' 'SHA256:curto' 'x' 'x' 'x' >"$ENT"; prep; assert_rc 1 "formato invalido 3x: recusa"; assert_contem "$RUN_OUT" '3 tentativas' "diz 3 tentativas"; sem_escrita "formato"
assert_nao_contem "$RUN_OUT" 'curto' "o valor invalido nao e ecoado"
reset; printf '%s\n' "$FP" "$FP2" "$FP" "$FP2" "$FP" "$FP2" >"$ENT"; prep; assert_rc 1 "confirmacao diferente 3x: recusa"; sem_escrita "confirmacao"; assert_nao_contem "$RUN_OUT" "$FP" "nao ecoa o fingerprint"
reset; printf '%s\n' "$FP" "$FP" "$SHA" "$SHA2" "$SHA" "$SHA2" "$SHA" "$SHA2" >"$ENT"; prep; assert_rc 1 "confirmacao diferente com valores BEM FORMADOS (sha): recusa"; sem_escrita "confirmacao bem formada"
reset; printf '%s\n' "$FP" "$FP" "$SHA" >"$ENT"; prep; assert_rc 1 "entrada acaba no meio: recusa"; sem_escrita "entrada curta"
reset; printf '  %s  \n  %s\t\n %s \n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"; prep; assert_rc 0 "espacos nas pontas sao aparados"
assert_contem "$(cat "$ETC/trust.env")" "TRUST_SIGNER_FP=$FP" "valor gravado sem os espacos"
reset; printf '%s\n' "$FP" "$FP2" "$FP" "$FP" "$SHA" "$SHA" >"$ENT"; prep; assert_rc 0 "um erro e depois certo (dentro das 3 tentativas)"
reset; printf '%s\n' "$FP" "$FP" "${SHA^^}" "${SHA^^}" "$SHA" "$SHA" >"$ENT"; prep; assert_rc 0 "sha em maiusculas e rejeitado e a 2a tentativa passa"
reset; PREP_ARGS=sobra prep; unset PREP_ARGS; assert_rc 2 "argumento a mais: recusa (rc 2)"; assert_contem "$RUN_OUT" 'argumento desconhecido' "mensagem"; sem_escrita "argumento"

# ---- (6) falha no MEIO da escrita: diz o que ja criou; a 2a execucao completa o que falta ----
reset; prep INSTALADOR_STUB_INSTALL_FALHA=4; assert_rc 1 "install #4 falha: rc 1"; assert_contem "$RUN_OUT" 'ja criado nesta execucao' "diz o que ja criou"
assert_eq 1 "$(nlog "$LOGU")" "useradd chamado 1x"; assert_sem_arquivo "$ETC/trust.env" "a ancora so e gravada depois das pastas"
# 2a execucao: o usuario e as 3 primeiras pastas existem (passwd/group do stub) e a tabela guarda seus atributos: a rodada completa o resto
prep; assert_rc 0 "2a execucao completa o que faltou"; assert_eq 1 "$(nlog "$LOGU")" "useradd NAO repetido"
assert_eq "TRUST_SIGNER_FP=$FP
TRUST_COSIGN_PUB_SHA256=$SHA" "$(cat "$ETC/trust.env")" "ancora gravada na 2a execucao"
# trust.env que SURGE entre a fase A e a gravacao nao e sobrescrito (L-E2-4): gancho via stub de install que cria o arquivo na ultima pasta
reset; printf '#!/bin/bash\nif [[ ${@: -1} == */saida ]]; then printf "TRUST_SIGNER_FP=x\\n" >"%s/trust.env"; fi\nexec "%s/install.real" "$@"\n' "$ETC" "$FER" >"$FER/install.novo"
mv "$FER/install" "$FER/install.real"; mv "$FER/install.novo" "$FER/install"; chmod 755 "$FER/install" "$FER/install.real"
prep; assert_rc 1 "trust.env surgiu no meio: recusa"; assert_contem "$RUN_OUT" 'PAROU' "diz PAROU (a checagem da fase A, nao so o mv -n da gravacao)"; assert_eq "TRUST_SIGNER_FP=x" "$(cat "$ETC/trust.env")" "o arquivo que surgiu NAO foi sobrescrito"
mv "$FER/install.real" "$FER/install"

# ---- (7) C-1: o root nunca executa o clone da pasta do usuario da aplicacao; S-5: o clone do root nao pode ser gravavel por outros ----
reset; mkdir -p "$SRV/instalador"; cp -a "$CL/." "$SRV/instalador/"
run setsid -w env -i INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_FERRAMENTAS=$FER" INSTALADOR_EUID_TESTE=0 "INSTALADOR_UID_RAIZ=$(id -u)" "INSTALADOR_TRUST_ENTRADA=$ENT" /bin/bash -p "$SRV/instalador/install.sh" preparar
assert_rc 1 "C-1: de dentro de /srv/ciocircle o preparar RECUSA"; assert_contem "$RUN_OUT" 'nunca executa codigo' "C-1: mensagem"; sem_escrita "C-1"
reset; chmod 666 "$CL/lib/ancora.sh"; prep; assert_rc 1 "S-5: lib gravavel por outros: recusa"; assert_contem "$RUN_OUT" 'lib/ancora.sh' "S-5: cita o arquivo"; sem_escrita "S-5 lib"; chmod 644 "$CL/lib/ancora.sh"
reset; chmod 775 "$CL"; prep; assert_rc 1 "S-5: pasta do clone gravavel por grupo: recusa"; sem_escrita "S-5 pasta"; chmod 755 "$CL"
reset; chmod 775 "$TMPT"; prep INSTALADOR_PAIS_ATE="$TMPT"; assert_rc 1 "S-5: pasta PAI do clone gravavel por grupo (limite de teste acima do clone): recusa"; assert_contem "$RUN_OUT" "$TMPT" "S-5: cita o pai"; sem_escrita "S-5 pai"; chmod 700 "$TMPT"
reset; printf '%s 4242 644\n' "$CL/lib/ancora.sh" >"$TMPT/stat.ovr"; prep; assert_rc 1 "S-5: SO um arquivo da lib com dono estranho: recusa"; assert_contem "$RUN_OUT" 'lib/ancora.sh' "S-5: cita o arquivo"; sem_escrita "S-5 dono do arquivo"
reset; printf '%s 4242 755\n' "$CL" >"$TMPT/stat.ovr"; prep; assert_rc 1 "S-5: SO a pasta do clone com dono estranho: recusa"; assert_contem "$RUN_OUT" 'o diretorio' "S-5: cita a pasta"; sem_escrita "S-5 dono da pasta"
reset; prep INSTALADOR_UID_RAIZ=0; assert_rc 1 "S-5: dono diferente do root: recusa (uid do root injetado 0)"; sem_escrita "S-5 dono"

# ---- (8) M-E2P-1: a conferencia do clone roda ANTES de qualquer source (o root nunca carrega codigo que outro usuario pode ter alterado) ----
# "marca": um comando plantado no fim de lib/ancora.sh que cria um arquivo SE o arquivo for carregado (source). Controle positivo: com o clone correto a marca aparece.
MARCA="$TMPT/marca-source"; ORIG="$TMPT/orig"; mkdir -p "$ORIG"; cp -a "$CL/lib/." "$ORIG/"
com_marca() { printf ': >"%s"\n' "$MARCA" >>"$CL/lib/ancora.sh"; rm -f "$MARCA"; }
sem_marca() { cp -a "$ORIG/." "$CL/lib/"; chmod -R go-w "$CL"; rm -f "$MARCA"; }
reset; com_marca; prep; assert_rc 0 "controle da marca: com o clone correto o preparar roda"; assert_arquivo "$MARCA" "controle da marca: o source do ancora.sh criou a marca (a marca funciona)"; sem_marca
reset; com_marca; chmod 664 "$CL/lib/ancora.sh"; prep; assert_rc 1 "M-E2P-1: lib/ancora.sh gravavel por GRUPO: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: o codigo do ancora.sh NAO foi carregado (marca ausente)"; assert_contem "$RUN_OUT" 'lib/ancora.sh' "M-E2P-1: cita o arquivo"; sem_escrita "M-E2P-1 ancora"; sem_marca
reset; com_marca; chmod 664 "$CL/lib/common.sh"; prep; assert_rc 1 "M-E2P-1: lib/common.sh gravavel por grupo: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado (common.sh)"; assert_contem "$RUN_OUT" 'lib/common.sh' "M-E2P-1: cita common.sh"; sem_escrita "M-E2P-1 common"; sem_marca
reset; com_marca; chmod 664 "$CL/lib/preparar.sh"; prep; assert_rc 1 "M-E2P-1: lib/preparar.sh gravavel por grupo: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado (preparar.sh)"; assert_contem "$RUN_OUT" 'lib/preparar.sh' "M-E2P-1: cita preparar.sh"; sem_escrita "M-E2P-1 preparar"; sem_marca
reset; com_marca; chmod 664 "$CL/install.sh"; prep; assert_rc 1 "M-E2P-1: install.sh gravavel por grupo: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado (install.sh)"; assert_contem "$RUN_OUT" 'install.sh' "M-E2P-1: cita install.sh"; sem_escrita "M-E2P-1 install"; chmod 755 "$CL/install.sh"; sem_marca
reset; com_marca; chmod 775 "$CL/lib"; prep; assert_rc 1 "L-E2T-2: a pasta lib/ gravavel por grupo: recusa"; assert_sem_arquivo "$MARCA" "L-E2T-2: nada carregado (lib/ gravavel)"; assert_contem "$RUN_OUT" "$CL/lib" "L-E2T-2: cita lib/"; chmod 755 "$CL/lib"; sem_marca
reset; com_marca; chmod 775 "$TMPT"; prep INSTALADOR_PAIS_ATE="$TMPT"; assert_rc 1 "M-E2P-1: pasta PAI gravavel por grupo: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado (pai gravavel)"; assert_contem "$RUN_OUT" "$TMPT" "M-E2P-1: cita o pai"; chmod 700 "$TMPT"; sem_marca
reset; com_marca; prep INSTALADOR_UID_RAIZ=0; assert_rc 1 "M-E2P-1: dono diferente do root: recusa"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado (dono estranho)"; sem_marca
reset; com_marca; mkdir -p "$SRV/instalador"; cp -a "$CL/." "$SRV/instalador/"
run setsid -w env -i INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_ETC=$ETC" "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_FERRAMENTAS=$FER" INSTALADOR_EUID_TESTE=0 "INSTALADOR_UID_RAIZ=$(id -u)" "INSTALADOR_TRUST_ENTRADA=$ENT" /bin/bash -p "$SRV/instalador/install.sh" preparar
assert_rc 1 "M-E2P-1: de dentro de /srv/ciocircle RECUSA"; assert_sem_arquivo "$MARCA" "M-E2P-1: nada carregado de dentro de /srv/ciocircle"; assert_contem "$RUN_OUT" 'nunca executa codigo' "M-E2P-1: mensagem do /srv"; sem_marca
# falha do stat = recusa: um arquivo que o stat nao le (lib/preparar.sh ausente) e recusado pela conferencia previa (mensagem "ilegivel"), nao pelo source
reset; mv "$CL/lib/preparar.sh" "$TMPT/preparar.guardado"; prep; assert_rc 1 "M-E2P-1: arquivo que o stat nao le: recusa"; assert_contem "$RUN_OUT" 'ilegivel' "M-E2P-1: falha do stat = recusa (conferencia previa)"; mv "$TMPT/preparar.guardado" "$CL/lib/preparar.sh"

# S-E2P-1: arquivo do clone que e LINK e recusado de forma explicita (antes do source; o stat sem -L mostraria so o modo do link)
reset; com_marca; cp "$CL/lib/ancora.sh" "$TMPT/ancora.alvo"; chmod 644 "$TMPT/ancora.alvo"; rm -f "$CL/lib/ancora.sh"; ln -s "$TMPT/ancora.alvo" "$CL/lib/ancora.sh"; prep; assert_rc 1 "S-E2P-1: lib/ancora.sh e link: recusa"
assert_contem "$RUN_OUT" 'e um link' "S-E2P-1: diz que e link"; assert_sem_arquivo "$MARCA" "S-E2P-1: o alvo do link NAO foi carregado"; rm -f "$CL/lib/ancora.sh"; sem_marca
# M-E2P2-2 (Lupa): link em lib/verify.sh, que a conferencia previa NAO cobre (so os 4 que o preparar carrega); quem recusa e o prep_clone_ok (checagem completa de lib/*.sh); a mensagem 'e um link' distingue (o stat sem -L ja recusaria pelo modo 777 do link)
reset; cp "$CL/lib/verify.sh" "$TMPT/verify.alvo"; chmod 644 "$TMPT/verify.alvo"; rm -f "$CL/lib/verify.sh"; ln -s "$TMPT/verify.alvo" "$CL/lib/verify.sh"; prep; assert_rc 1 "M-E2P2-2: lib/verify.sh e link: recusa (prep_clone_ok)"
assert_contem "$RUN_OUT" 'lib/verify.sh e um link' "M-E2P2-2: a mensagem diz que o verify.sh e LINK"; sem_escrita "M-E2P2-2 link no verify.sh"; rm -f "$CL/lib/verify.sh"; sem_marca
reset; prep; assert_rc 0 "M-E2P2-2 (controle positivo): restaurado o verify.sh comum, o mesmo caso roda"
# S-E2P-2: trust.env existente e RECUSADO (modo 0666, link) e nao e sobrescrito nem usado (cria tudo uma vez, estraga a ancora e roda de novo)
reset; prep; assert_rc 0 "S-E2P-2 (preparo): cria tudo"; chmod 666 "$ETC/trust.env"; : >"$LOGU"; : >"$LOGI"; printf '%s\n%s\n%s\n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"
prep; assert_rc 1 "S-E2P-2: trust.env com modo 0666: recusa"
assert_contem "$RUN_OUT" 'RECUSADO' "S-E2P-2: diz RECUSADO"; assert_eq 0 "$(nlog "$LOGU")" "S-E2P-2: useradd NAO chamado"; assert_eq 0 "$(nlog "$LOGI")" "S-E2P-2: nenhum install"
reset; prep; assert_rc 0 "S-E2P-2 (preparo 2): cria tudo"; cp "$ETC/trust.env" "$TMPT/alvo.env"; rm -f "$ETC/trust.env"; ln -s "$TMPT/alvo.env" "$ETC/trust.env"; : >"$LOGU"; : >"$LOGI"; printf '%s\n%s\n%s\n%s\n' "$FP" "$FP" "$SHA" "$SHA" >"$ENT"
prep; assert_rc 1 "S-E2P-2: trust.env que e link: recusa"
assert_contem "$RUN_OUT" 'RECUSADO' "S-E2P-2: link diz RECUSADO"; assert_eq 0 "$(nlog "$LOGU")" "S-E2P-2: link: useradd NAO chamado"

resumo
