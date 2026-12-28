#!/usr/bin/env bash
# shellcheck disable=SC2016  # os padroes dos mutantes sao texto literal com $ de proposito
# fatia A, mutantes do "base" (lib/base.sh) e da excecao do curl (test/higiene_test.sh). Cada mutante altera UM arquivo, roda test/base_test.sh e tem de FALHAR;
# controle antes/depois verde e sha256 dos alvos conferido no fim. NUNCA interromper com a arvore mutada (copias limpas em $BAK).
set -uo pipefail
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -A BAK=()
ALVOS=(lib/base.sh lib/preparar.sh test/higiene_test.sh)
SHA0="$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)"
for a in "${ALVOS[@]}"; do BAK[$a]="$(mktemp)"; cp -p "$RAIZ/$a" "${BAK[$a]}"; done
restaura() { local a; for a in "${ALVOS[@]}"; do cp -p "${BAK[$a]}" "$RAIZ/$a"; done; }
trap restaura EXIT
roda() { timeout 280 bash "$RAIZ/test/base_test.sh" >/dev/null 2>&1; }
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
B=lib/base.sh
mutante B01-fp-por-prefixo $B '  [[ $a == "$b" ]]' '  [[ ${a:0:8} == "${b:0:8}" ]]'
mutante B02-sem-comparar-fp $B 'if ! base_fp_igual "$BASE_FP_PO" "$fp"; then' 'if false; then'
mutante B03-sem-hold-na-instalacao $B '  prep_ext apt-mark hold "${BASE_PACOTES[@]}" >/dev/null || { erro '"'"'base: apt-mark hold falhou'"'"'; return 1; }
  base_dizer "docker: instalado' '  base_dizer "docker: instalado'
mutante B04-versao-minima-1 $B 'BASE_DOCKER_MIN=28' 'BASE_DOCKER_MIN=1'
mutante B05-swap-sem-chmod $B '  chmod 600 "$BASE_SWAPFILE" || return 1' '  :'
mutante B06-fstab-duplica $B 'if ! grep -qxF "$BASE_SWAPFILE none swap sw 0 0" "$BASE_FSTAB" 2>/dev/null; then' 'if true; then'
mutante B08-sem-confirmacao $B "[[ \$conf == INSTALAR ]] ||" 'true ||'
mutante B09-duas-chaves-primarias-aceitas $B 'if (( npub == 1 )) && [[ -z $fp ]]; then' 'if [[ -z $fp ]]; then' '(( npub == 1 )) && [[ -n $fp ]] || return 1' '[[ -n $fp ]] || return 1'
# cada um dos dois guardas sozinho e EQUIVALENTE (o outro cobre); o par junto e o mutante real
mutante B10-fp-da-subchave $B 'if (( npub == 1 )) && [[ -z $fp ]]; then' 'if (( npub == 1 )); then'
mutante B11-swap-sem-teto $B '(( r > BASE_SWAP_TETO_MB )) && r=$BASE_SWAP_TETO_MB' ':'
mutante B12-sem-piso-de-disco $B 'if (( disco_kb / 1048576 < BASE_DISCO_MIN_GB )); then' 'if false; then'
mutante B26-piso-de-ram-3501 $B 'BASE_RAM_MIN_MB=3500 ' 'BASE_RAM_MIN_MB=3501 '
mutante B27-piso-mede-memavailable $B "/^MemTotal:/" "/^MemAvailable:/"
mutante B22-piso-de-cpu-2 $B 'BASE_CPU_MIN=1 ' 'BASE_CPU_MIN=2 '
mutante B23-sem-piso-de-cpu $B '(( cpu >= BASE_CPU_MIN )) ||' 'true ||'
mutante B24-aviso-de-cpu-recusa $B '(( cpu >= BASE_CPU_AVISO )) || aviso' '(( cpu >= BASE_CPU_AVISO )) || { erro x; return 1; } || aviso'
mutante B25-piso-de-disco-20 $B 'BASE_DISCO_MIN_GB=15 ' 'BASE_DISCO_MIN_GB=20 '
mutante B36-instalado-sem-checar-versao $B '    (( major >= BASE_DOCKER_MIN )) || { erro "base: docker-ce instalado abaixo' '    true || { erro "base: docker-ce instalado abaixo'
mutante B37-instalado-versao-ilegivel-passa $B "major=\"\$(base_major_versao \"\$vinst\")\" || { erro 'base: nao li a versao instalada do docker-ce: o hold NAO foi reafirmado'; return 1; }" 'major="$(base_major_versao "$vinst")" || major=99'
mutante B38-needrestart-fora-do-docker $B 'prep_ext env NEEDRESTART_MODE=a apt-get install -y -q "${BASE_PACOTES[@]}"' 'prep_ext apt-get install -y -q "${BASE_PACOTES[@]}"'
mutante B39-needrestart-fora-do-uu $B 'prep_ext env NEEDRESTART_MODE=a apt-get install -y -q unattended-upgrades' 'prep_ext apt-get install -y -q unattended-upgrades'
mutante B40-needrestart-exportado $B 'prep_ext env NEEDRESTART_MODE=a apt-get install -y -q unattended-upgrades' 'export NEEDRESTART_MODE=a; prep_ext apt-get install -y -q unattended-upgrades; prep_ext apt-get check'
mutante B41-piso-de-disco-sempre-recusa $B 'if base_trabalho_pendente; then erro' 'if true; then erro'
mutante B42-pendente-ignora-swap-vazio $B '    [[ -n $sw ]] || return 0
' ''
mutante B43-pendente-ignora-docker $B "  prep_ext dpkg-query -W -f='\${Status}' docker-ce 2>/dev/null | grep -qE '^(install|hold) ok installed$' || return 0
  if ((" "  if (("
mutante B44-fd-aberto-apos-confirmacao $B '  exec 8>&- 9<&-   # L-A1-2 (L-D4): terminal fechado logo apos a confirmacao: curl, gpg e apt NAO o herdam
' ''
mutante B45-fd-aberto-no-ramo-instalado $B '    exec 8>&- 9<&-   # L-A1-2: nada a digitar neste ramo: o terminal nao fica aberto para o apt-mark
' ''
mutante B46-sem-aviso-de-origem $B "[[ -f \$BASE_SOURCES && -f \$BASE_KEYRINGS/docker.asc ]] || aviso" "true || aviso"
mutante B47-piso-nunca-recusa $B 'if base_trabalho_pendente; then erro "base: disco livre abaixo do minimo ($BASE_DISCO_MIN_GB GB)"; return 1; fi' 'if false; then erro "base: disco livre abaixo do minimo ($BASE_DISCO_MIN_GB GB)"; return 1; fi'
mutante B48-erro-do-dpkg-query-como-pronto $B "grep -qE '^(install|hold) ok installed$' || return 0
  if (( BASE_RAM_MB" "grep -qE '^(install|hold) ok installed$' || true
  if (( BASE_RAM_MB"
mutante B49-erro-do-swapon-como-pronto $B 'sw="$(prep_ext swapon --show --noheadings 2>/dev/null)" || return 0' 'sw="$(prep_ext swapon --show --noheadings 2>/dev/null)" || return 1'
mutante B50-fstab-sem-guarda-de-newline $B "if [[ -s \$BASE_FSTAB && -n \"\$(tail -c1 -- \"\$BASE_FSTAB\")\" ]]; then printf '\\n' >>\"\$BASE_FSTAB\" || return 1; fi" ":"
mutante B51-disco-so-na-raiz $B '(( dk >= disco_kb )) || disco_kb=$dk' ':'
mutante B52-disco-so-no-docker $B '(( dk >= disco_kb )) || disco_kb=$dk' 'disco_kb=$dk'
mutante B53-base-sem-trava lib/preparar.sh '  prep_trava || return 1' '  [[ $PREP_MODO == base ]] || { prep_trava || return 1; }'
mutante B54-gancho-sources-sem-uid $B '[[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_SOURCES-} ]]' '[[ ${INSTALADOR_TESTE-} == 1 && -n ${INSTALADOR_BASE_SOURCES-} ]]'
mutante B55-tmp-fica-na-divergencia $B "then rm -rf -- \"\$tmp\"; erro 'base: o fingerprint" "then erro 'base: o fingerprint"
mutante B56-osrelease-por-source $B "  codename=\"\$(awk -F= '\$1==\"VERSION_CODENAME\"" "  source \"\$BASE_OSREL\"; codename=\"\$(awk -F= '\$1==\"VERSION_CODENAME\""
mutante B57-base-aceita-argumento lib/preparar.sh '  if [[ ${1-} == base ]]; then PREP_MODO=base; shift; fi' '  if [[ ${1-} == base ]]; then PREP_MODO=base; set --; fi'
mutante B58-source-antes-da-conferencia-do-clone lib/preparar.sh '    source "${PREPARAR_RAIZ:-$raiz}/lib/base.sh" || return 1' '    :' '  prep_clone_ok "$raiz" ||' '  [[ $PREP_MODO == base ]] && source "${PREPARAR_RAIZ:-$raiz}/lib/base.sh"; prep_clone_ok "$raiz" ||'
mutante B59-swap-do-base-fora-da-conta-do-piso $B '      disco_kb=$((disco_kb + sw_kb))' '      :'
mutante B60-soma-swapfile-sem-estar-ativo $B 'prep_ext swapon --show --noheadings 2>/dev/null | awk -v f="$BASE_SWAPFILE" '"'"'$1 == f {achou = 1} END {exit !achou}'"'"'; then' 'true; then'
mutante B61-docker-sem-hold-no-reconhecimento $B "grep -qE '^(install|hold) ok installed$'; then" "grep -qE '^(install) ok installed$'; then"
mutante B62-pendente-sem-hold-no-reconhecimento $B "grep -qE '^(install|hold) ok installed$' || return 0" "grep -qE '^(install) ok installed$' || return 0"
mutante B63-docker-regex-sem-ancora-inicial $B "grep -qE '^(install|hold) ok installed$'; then" "grep -qE '(install|hold) ok installed$'; then"
mutante B64-docker-regex-sem-ancora-final $B "grep -qE '^(install|hold) ok installed$'; then" "grep -qE '^(install|hold) ok installed'; then"
mutante B65-pendente-regex-sem-ancora-inicial $B "grep -qE '^(install|hold) ok installed$' || return 0" "grep -qE '(install|hold) ok installed$' || return 0"
mutante B66-pendente-regex-sem-ancora-final $B "grep -qE '^(install|hold) ok installed$' || return 0" "grep -qE '^(install|hold) ok installed' || return 0"
mutante B67-pendente-sempre-pendente $B 'base_trabalho_pendente() {' 'base_trabalho_pendente() { return 0'
mutante B68-swapon-por-substring $B "awk -v f=\"\$BASE_SWAPFILE\" '\$1 == f {achou = 1} END {exit !achou}'; then" "grep -qF -- \"\$BASE_SWAPFILE\"; then"
mutante B69-curl-sem-q $B "prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2" "prep_ext curl --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2"
mutante B70-curl-q-fora-da-1a-posicao $B "prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2" "prep_ext curl --fail -q --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2"
mutante B71-curl-sem-connect-timeout $B "prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2" "prep_ext curl -q --fail --silent --show-error --max-time 60 --proto '=https' --tlsv1.2"
mutante B72-curl-sem-max-time $B "prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2" "prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --proto '=https' --tlsv1.2"
mutante B73-curl-connect-timeout-outro-valor $B "--connect-timeout 15 --max-time 60" "--connect-timeout 150 --max-time 60"
mutante B74-curl-max-time-outro-valor $B "--connect-timeout 15 --max-time 60" "--connect-timeout 15 --max-time 600"
mutante B75-soma-sem-teto $B '(( sw_kb <= cap_kb )) || sw_kb=$cap_kb' ':'
mutante B76-soma-teto-com-ram-grande $B 'if [[ $sw_b =~ ^[0-9]+$ ]] && (( BASE_RAM_MB < 8192 )); then' 'if [[ $sw_b =~ ^[0-9]+$ ]]; then'
mutante B78-teto-sem-o-min $B 'cap_kb=$(( $(base_swap_mb "$BASE_RAM_MB") * 1024 ))' 'cap_kb=$(( BASE_RAM_MB * 1024 ))'
mutante B77-timeout-sem-mensagem-clara $B 'if (( rc == 28 )); then rm -rf -- "$tmp";' 'if (( rc == 999 )); then rm -rf -- "$tmp";'
mutante B14-swap-com-ram-grande $B '(( BASE_RAM_MB >= 8192 ))' '(( BASE_RAM_MB >= 999999 ))'
mutante B15-sobrescreve-swapfile $B '[[ ! -e $BASE_SWAPFILE && ! -L $BASE_SWAPFILE ]] ||' 'true ||'
mutante B16-curl-sem-proto $B "--proto '=https' --tlsv1.2 -o \"\$tmp/docker.asc\" https://download.docker.com/linux/ubuntu/gpg || rc=\$?" "--tlsv1.2 -o \"\$tmp/docker.asc\" https://download.docker.com/linux/ubuntu/gpg || rc=\$?"
mutante B17-sshd-edita $B "[[ \$pw == no ]] || aviso" "[[ \$pw == no ]] || sed -i s/x/y/ /etc/ssh/sshd_config; aviso"
mutante B18-sem-aviso-root $B "[[ \$root == no ]] || aviso" "[[ \$root == no ]] || true"
mutante B19-docker-instalado-reinstala $B "grep -qE '^(install|hold) ok installed$'; then" "grep -q 'NUNCA-INSTALADO'; then"
mutante B20-filtro-por-trecho test/higiene_test.sh 'grep -Fxv -e' 'grep -Fv -e'
mutante B21-filtro-inoperante test/higiene_test.sh '"  prep_ext curl -q --fail' '"  zzz curl -q --fail'
# ---- mutantes de MODO/CONTAGEM do test/patch_modos_test.sh (L-12 #4): cada um roda o teste numa COPIA da arvore (a arvore real nunca e tocada); o teste TEM de falhar ----
modos_roda() { timeout 280 bash "$1/test/patch_modos_test.sh" >/dev/null 2>&1; }
modos_copia() { local d; d="$(mktemp -d)"; cp -a "$RAIZ/." "$d/"; rm -rf "$d/.git"; printf '%s' "$d"; }
MC="$(modos_copia)"; if modos_roda "$MC"; then echo "controle (modos) antes: verde"; else echo "CONTROLE (MODOS) ANTES: FALHOU"; falhas=$((falhas + 1)); fi; rm -rf "$MC"
mutante_modo() { # NOME ACAO ARQUIVO : acao = semx | maisx | omite
  local d; d="$(modos_copia)"
  case $2 in semx) chmod -x "$d/$3" ;; maisx) chmod +x "$d/$3" ;; omite) rm -f -- "$d/$3" ;; esac
  if modos_roda "$d"; then echo "$1: SOBREVIVEU"; falhas=$((falhas + 1)); else echo "$1: morto"; fi
  rm -rf "$d"
}
mutante_modo B30-base_test-sem-x semx test/base_test.sh
mutante_modo B31-mutantes_base-sem-x semx test/mutantes_base_test.sh
mutante_modo B32-lib-base-com-x maisx lib/base.sh
mutante_modo B33-omite-lib-base omite lib/base.sh
mutante_modo B34-omite-base_test omite test/base_test.sh
mutante_modo B35-omite-mutantes_base omite test/mutantes_base_test.sh
MC="$(modos_copia)"; if modos_roda "$MC"; then echo "controle (modos) depois: verde"; else echo "CONTROLE (MODOS) DEPOIS: FALHOU"; falhas=$((falhas + 1)); fi; rm -rf "$MC"
roda || { echo "CONTROLE DEPOIS: FALHOU"; falhas=$((falhas + 1)); } && echo "controle depois: verde"
[[ "$(for a in "${ALVOS[@]}"; do sha256sum <"$RAIZ/$a"; done)" == "$SHA0" ]] || { echo "ARVORE ALTERADA"; falhas=$((falhas + 1)); }
echo "mutantes: $falhas sobrevivente(s)/erro(s)"
[[ $falhas -eq 0 ]]
