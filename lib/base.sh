# shellcheck shell=bash
# lib/base.sh : subcomando "base" (D188 §4.1; fatia A). Roda como ROOT, uma vez, dentro do invólucro do preparar (mesma trava, mesmo ambiente em lista branca,
# mesma conferência do clone: install.sh preparar base). Faz: recursos (CPU, RAM, disco), swap, Docker por repositório OFICIAL com o fingerprint COMPLETO digitado
# pelo PO e comparado por IGUALDADE, versão >= 28, apt-mark hold, unattended-upgrades e conferência do sshd (só avisa, nunca edita).
# Nunca get.docker.com | sh, nunca --allow-unauthenticated, nunca adiciona ninguém ao grupo docker (o preparar cria o usuário já com o grupo).
# Ganchos de teste (só com INSTALADOR_TESTE=1 e uid real != 0, ver base_ganchos): caminhos de meminfo, swapfile, fstab, keyrings, sources, os-release e do disco.
BASE_MEMINFO=/proc/meminfo
BASE_SWAPFILE=/swapfile
BASE_FSTAB=/etc/fstab
BASE_KEYRINGS=/etc/apt/keyrings
BASE_SOURCES=/etc/apt/sources.list.d/docker.sources
BASE_OSREL=/etc/os-release
BASE_DISCO=/
BASE_DOCKER_DIR=/var/lib/docker
BASE_DOCKER_URL=https://download.docker.com/linux/ubuntu
BASE_DOCKER_MIN=28
BASE_CPU_MIN=1              # piso 1: a VM da Magalu tem 1 vCPU (Maestro 26/12); abaixo de BASE_CPU_AVISO so avisa
BASE_CPU_AVISO=2
BASE_RAM_MIN_MB=3500        # ~4 GB nominais; abaixo disso recusa (Maestro 26/12; Vigia P-1/P-2 confirmou)
BASE_DISCO_MIN_GB=15        # recusa abaixo disso; disco de 20 GB mostra ~18-19 GB livres (Maestro 26/12; o Garage ainda exige >= 8 GB livres, §4.5)
BASE_SWAP_TETO_MB=4096
BASE_PACOTES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)

base_ganchos() {
  # cada gancho so vale na MESMA linha da guarda (INSTALADOR_TESTE=1 e uid real != 0)
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_MEMINFO-} ]] && BASE_MEMINFO=$INSTALADOR_BASE_MEMINFO
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_SWAPFILE-} ]] && BASE_SWAPFILE=$INSTALADOR_BASE_SWAPFILE
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_FSTAB-} ]] && BASE_FSTAB=$INSTALADOR_BASE_FSTAB
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_KEYRINGS-} ]] && BASE_KEYRINGS=$INSTALADOR_BASE_KEYRINGS
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_SOURCES-} ]] && BASE_SOURCES=$INSTALADOR_BASE_SOURCES
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_OSREL-} ]] && BASE_OSREL=$INSTALADOR_BASE_OSREL
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_DISCO-} ]] && BASE_DISCO=$INSTALADOR_BASE_DISCO
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_BASE_DOCKERDIR-} ]] && BASE_DOCKER_DIR=$INSTALADOR_BASE_DOCKERDIR
  return 0
}

# base_normalizar_fp TEXTO : PURA. Tira espaços e dois-pontos, põe em maiúsculas; imprime 40 hex ou nada (rc 1).
base_normalizar_fp() {
  local v=${1-}
  v="${v//[[:space:]]/}"; v="${v//:/}"; v="${v^^}"
  [[ $v =~ ^[0-9A-F]{40}$ ]] || return 1
  printf '%s' "$v"
}

# base_fp_igual DIGITADO CALCULADO : PURA. Igualdade EXATA dos 40 hex normalizados (nunca prefixo, nunca substring, nunca glob).
base_fp_igual() {
  local a b
  a="$(base_normalizar_fp "${1-}")" || return 1
  b="$(base_normalizar_fp "${2-}")" || return 1
  [[ $a == "$b" ]]
}

# base_fp_do_gpg SAIDA_COLONS : PURA. Fingerprint da chave PRIMÁRIA: exige exatamente UMA linha pub e devolve a PRIMEIRA fpr depois dela (as das subchaves ficam de fora).
base_fp_do_gpg() {
  local linha npub=0 fp=
  while IFS= read -r linha; do
    case $linha in
      pub:*) npub=$((npub + 1)); fp= ;;
      fpr:*) if (( npub == 1 )) && [[ -z $fp ]]; then IFS=: read -r _ _ _ _ _ _ _ _ _ fp _ <<<"$linha"; fi ;;
    esac
  done <<<"${1-}"
  (( npub == 1 )) && [[ -n $fp ]] || return 1
  printf '%s' "$fp"
}

# base_major_versao CANDIDATO : PURA. "5:28.0.1-1~ubuntu.24.04~noble" -> 28 (tira a época e pega o primeiro número).
base_major_versao() {
  local v=${1-}
  v="${v#*:}"
  [[ $v =~ ^([0-9]+)\. ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}

# base_swap_mb RAM_MB : PURA. Tamanho do swap em MB = RAM, teto 4096.
base_swap_mb() {
  local r=${1-0}
  [[ $r =~ ^[0-9]+$ ]] || return 1
  (( r > BASE_SWAP_TETO_MB )) && r=$BASE_SWAP_TETO_MB
  printf '%s' "$r"
}

base_dizer() { printf '%s\n' "$*"; }

# base_trabalho_pendente : 0 se o base ainda tem trabalho que consome disco (docker-ce nao instalado, OU RAM < 8 GB sem swap ativo); 1 se a maquina ja esta pronta
base_trabalho_pendente() {
  local sw
  # ENS-E2b (ensaio na VM): depois do apt-mark hold o dpkg informa 'hold ok installed' (nao 'install ok installed'); os dois contam como instalado
  # shellcheck disable=SC2016  # ${...} e formato do dpkg-query, nao expansao do shell
  prep_ext dpkg-query -W -f='${Status}' docker-ce 2>/dev/null | grep -qE '^(install|hold) ok installed$' || return 0
  if (( BASE_RAM_MB < 8192 )); then
    # FALHA FECHADA (Vigia): erro do swapon ou saida vazia contam como "sem swap" = trabalho pendente
    sw="$(prep_ext swapon --show --noheadings 2>/dev/null)" || return 0
    [[ -n $sw ]] || return 0
  fi
  return 1
}

# base_recursos : lê CPU, RAM e disco (só leitura); recusa abaixo do piso. Define BASE_RAM_MB.
base_recursos() {
  local cpu kb disco_kb dd_ dk sw_b sw_kb cap_kb
  cpu="$(prep_ext nproc 2>/dev/null)" || cpu=0
  [[ $cpu =~ ^[0-9]+$ ]] || cpu=0
  # O piso mede a MEMORIA TOTAL (MemTotal), que define a maquina; MemAvailable varia com o que roda e NAO entra (Maestro 26/12).
  kb="$(awk '/^MemTotal:/ {print $2}' "$BASE_MEMINFO" 2>/dev/null)"
  [[ $kb =~ ^[0-9]+$ ]] || { erro 'base: nao consegui ler a memoria total'; return 1; }
  BASE_RAM_MB=$((kb / 1024))
  disco_kb="$(prep_ext df -Pk -- "$BASE_DISCO" 2>/dev/null | awk 'NR==2 {print $4}')"
  [[ $disco_kb =~ ^[0-9]+$ ]] || { erro 'base: nao consegui ler o espaco em disco'; return 1; }
  # S2 (Balanca): se /var/lib/docker (ou o ancestral que existe) estiver em OUTRO ponto de montagem, mede-se la tambem e vale o MENOR dos dois
  dd_="$BASE_DOCKER_DIR"; while [[ ! -e $dd_ && $dd_ != / ]]; do dd_="$(dirname -- "$dd_")"; done
  dk="$(prep_ext df -Pk -- "$dd_" 2>/dev/null | awk 'NR==2 {print $4}')"
  [[ $dk =~ ^[0-9]+$ ]] || { erro 'base: nao consegui ler o espaco em disco do Docker'; return 1; }
  (( dk >= disco_kb )) || disco_kb=$dk
  # ENS-E2 (ensaio na VM): o piso mede o disco COMO SE o swap do proprio base ainda nao existisse. Sem isso, uma 1a execucao interrompida (ou so a de swap)
  # deixa a maquina abaixo de 15 GB e NENHUMA execucao seguinte chegaria ao Docker. So soma o /swapfile do base quando ele e arquivo comum E esta ativo.
  if [[ -f $BASE_SWAPFILE && ! -L $BASE_SWAPFILE ]] && prep_ext swapon --show --noheadings 2>/dev/null | awk -v f="$BASE_SWAPFILE" '$1 == f {achou = 1} END {exit !achou}'; then
    sw_b="$(stat -c %s -- "$BASE_SWAPFILE" 2>/dev/null)"
    # O-2 (Vigia, A1b): soma NO MAXIMO o que o base criaria (base_swap_mb: min(RAM,4096) MB, so com RAM < 8 GB); com RAM >= 8 GB o base nao cria swap, entao o
    # /swapfile e do operador e a soma e ZERO. Um swapfile grande do operador nao infla o piso de disco.
    if [[ $sw_b =~ ^[0-9]+$ ]] && (( BASE_RAM_MB < 8192 )); then
      sw_kb=$((sw_b / 1024)); cap_kb=$(( $(base_swap_mb "$BASE_RAM_MB") * 1024 ))
      (( sw_kb <= cap_kb )) || sw_kb=$cap_kb
      disco_kb=$((disco_kb + sw_kb))
    fi
  fi
  base_dizer "recursos: cpu=$cpu ram_mb=$BASE_RAM_MB disco_livre_gb=$((disco_kb / 1048576))"
  (( cpu >= BASE_CPU_MIN )) || { erro "base: CPU abaixo do minimo ($BASE_CPU_MIN)"; return 1; }
  (( cpu >= BASE_CPU_AVISO )) || aviso "base: $cpu vCPU (abaixo de $BASE_CPU_AVISO): segue, mas builds e atualizacoes ficam lentos"
  (( BASE_RAM_MB >= BASE_RAM_MIN_MB )) || { erro "base: RAM abaixo do minimo (~4 GB)"; return 1; }
  if (( disco_kb / 1048576 < BASE_DISCO_MIN_GB )); then
    # B-A1-1 (Ancora): o piso vale ENQUANTO ainda ha trabalho pesado (Docker por instalar ou swap por criar). Na REEXECUCAO de uma maquina ja pronta o swap e as imagens
    # ja comeram o disco: recusar ali reprovaria uma maquina certa; so avisa.
    if base_trabalho_pendente; then erro "base: disco livre abaixo do minimo ($BASE_DISCO_MIN_GB GB)"; return 1; fi
    aviso "base: disco livre abaixo de $BASE_DISCO_MIN_GB GB, mas o Docker e o swap ja estao prontos: segue (monitore o disco)"
  fi
}

# base_swap : sem swap e RAM < 8 GB: cria o swapfile (0600, uma linha no fstab sem duplicar). Idempotente.
base_swap() {
  local ativo mb
  ativo="$(prep_ext swapon --show --noheadings 2>/dev/null)" || ativo=
  if [[ -n $ativo ]]; then base_dizer 'swap: ja existe swap ativo: nada a fazer'; return 0; fi
  if (( BASE_RAM_MB >= 8192 )); then base_dizer 'swap: RAM >= 8 GB: nao cria swap'; return 0; fi
  [[ ! -e $BASE_SWAPFILE && ! -L $BASE_SWAPFILE ]] || { erro "base: $BASE_SWAPFILE ja existe e nao esta ativo: o operador confere (nao e sobrescrito)"; return 1; }
  mb="$(base_swap_mb "$BASE_RAM_MB")" || return 1
  ( umask 077; prep_ext fallocate -l "${mb}M" "$BASE_SWAPFILE" ) || { erro 'base: fallocate do swapfile falhou'; return 1; }
  chmod 600 "$BASE_SWAPFILE" || return 1
  prep_ext mkswap "$BASE_SWAPFILE" >/dev/null || { erro 'base: mkswap falhou'; return 1; }
  prep_ext swapon "$BASE_SWAPFILE" || { erro 'base: swapon falhou'; return 1; }
  if ! grep -qxF "$BASE_SWAPFILE none swap sw 0 0" "$BASE_FSTAB" 2>/dev/null; then
    # BA1-1 (Balanca): fstab sem newline final colaria a linha do swap na ultima (corrompe o boot): se o ultimo byte nao e newline, escreve um antes
    if [[ -s $BASE_FSTAB && -n "$(tail -c1 -- "$BASE_FSTAB")" ]]; then printf '\n' >>"$BASE_FSTAB" || return 1; fi
    printf '%s\n' "$BASE_SWAPFILE none swap sw 0 0" >>"$BASE_FSTAB" || return 1
  fi
  base_dizer "swap: criado $BASE_SWAPFILE (${mb} MB, 0600) e registrado no fstab"
}

# base_ler_fp : o PO digita o fingerprint COMPLETO duas vezes (canal separado: documentação oficial da Docker); resultado em BASE_FP_PO (40 hex maiúsculos).
base_ler_fp() {
  local t v1 v2 n1 n2
  for t in 1 2 3; do
    trust_dizer 'Digite o fingerprint COMPLETO (40 hex) da chave da Docker, obtido na documentacao oficial da Docker (nunca neste repositorio): '
    IFS= read -r -u 9 v1 || { erro 'entrada ausente: fingerprint'; return 1; }
    n1="$(base_normalizar_fp "$v1")" || { erro "formato invalido: fingerprint da Docker (tentativa $t de 3)"; continue; }
    trust_dizer 'Digite de novo (confirmacao): '
    IFS= read -r -u 9 v2 || { erro 'confirmacao ausente: fingerprint'; return 1; }
    n2="$(base_normalizar_fp "$v2")" || { erro "formato invalido na confirmacao (tentativa $t de 3)"; continue; }
    [[ $n1 == "$n2" ]] || { erro "confirmacao diferente (tentativa $t de 3)"; continue; }
    BASE_FP_PO=$n1
    return 0
  done
  erro '3 tentativas esgotadas: fingerprint; nada foi instalado'
  return 1
}

# base_docker : repositório oficial, chave conferida por IGUALDADE com o que o PO digitou, versão >= 28, hold. Idempotente (docker-ce já instalado = só reafirma o hold).
base_docker() {
  local tmp codename arq candidato major conf saida fp rc vinst
  # shellcheck disable=SC2016  # ${...} e formato do dpkg-query, nao expansao do shell
  if prep_ext dpkg-query -W -f='${Status}' docker-ce 2>/dev/null | grep -qE '^(install|hold) ok installed$'; then
    # C-A1-1 (Vigia): a versao INSTALADA tambem tem de ser >= 28; abaixo disso (ou ilegivel) recusa SEM reafirmar o hold e sem baixar chave
    exec 8>&- 9<&-   # L-A1-2: nada a digitar neste ramo: o terminal nao fica aberto para o apt-mark
    # shellcheck disable=SC2016  # ${...} e formato do dpkg-query, nao expansao do shell
    vinst="$(prep_ext dpkg-query -W -f='${Version}' docker-ce 2>/dev/null)"
    major="$(base_major_versao "$vinst")" || { erro 'base: nao li a versao instalada do docker-ce: o hold NAO foi reafirmado'; return 1; }
    (( major >= BASE_DOCKER_MIN )) || { erro "base: docker-ce instalado abaixo da versao $BASE_DOCKER_MIN: o hold NAO foi reafirmado (atualize o Docker por decisao do operador)"; return 1; }
    # L-A1-1: origem diferente da do base (sem o docker.sources ou sem a chave) so AVISA por NOME; o operador confere
    [[ -f $BASE_SOURCES && -f $BASE_KEYRINGS/docker.asc ]] || aviso 'base: docker-ce ja instalado SEM o docker.sources e a chave do base (origem desconhecida): o operador confere de onde veio'
    prep_ext apt-mark hold "${BASE_PACOTES[@]}" >/dev/null || { erro 'base: apt-mark hold falhou'; return 1; }
    base_dizer "docker: docker-ce ja instalado (versao principal $major): hold reafirmado"
    return 0
  fi
  base_ler_fp || return 1
  trust_dizer 'Digite INSTALAR para instalar o Docker pelo repositorio oficial (qualquer outra coisa cancela): '
  IFS= read -r -u 9 conf || { erro 'confirmacao ausente'; return 1; }
  [[ $conf == INSTALAR ]] || { erro 'cancelado: nada foi instalado'; return 1; }
  exec 8>&- 9<&-   # L-A1-2 (L-D4): terminal fechado logo apos a confirmacao: curl, gpg e apt NAO o herdam
  codename="$(awk -F= '$1=="VERSION_CODENAME" {gsub(/"/, "", $2); print $2; exit}' "$BASE_OSREL" 2>/dev/null)"  # lido como TEXTO: o root nunca faz source de arquivo
  [[ $codename =~ ^[a-z]{3,20}$ ]] || { erro 'base: VERSION_CODENAME ilegivel no os-release'; return 1; }
  arq="$(prep_ext dpkg --print-architecture 2>/dev/null)"
  [[ $arq =~ ^[a-z0-9]{3,10}$ ]] || { erro 'base: arquitetura ilegivel'; return 1; }
  tmp="$(umask 077; prep_ext mktemp -d)" || { erro 'base: nao consegui criar a pasta temporaria'; return 1; }
  # a chave só vai para o keyring DEPOIS de conferida; a pasta temporária some em qualquer saída
  rc=0
  prep_ext curl -q --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto '=https' --tlsv1.2 -o "$tmp/docker.asc" https://download.docker.com/linux/ubuntu/gpg || rc=$?
  if (( rc == 28 )); then rm -rf -- "$tmp"; erro 'base: o download da chave da Docker estourou o tempo (conexao 15 s, total 60 s): confira a rede da maquina e rode de novo; nada foi instalado'; return 1; fi
  if (( rc != 0 )); then rm -rf -- "$tmp"; erro 'base: download da chave da Docker falhou'; return 1; fi
  saida="$(prep_ext gpg --batch --no-tty --show-keys --with-colons "$tmp/docker.asc" 2>/dev/null)" || { rm -rf -- "$tmp"; erro 'base: gpg nao leu a chave'; return 1; }
  fp="$(base_fp_do_gpg "$saida")" || { rm -rf -- "$tmp"; erro 'base: a chave baixada nao tem exatamente uma chave primaria'; return 1; }
  if ! base_fp_igual "$BASE_FP_PO" "$fp"; then rm -rf -- "$tmp"; erro 'base: o fingerprint da chave baixada e DIFERENTE do digitado: nada foi instalado'; return 1; fi
  install -d -m 0755 -- "$BASE_KEYRINGS" || { rm -rf -- "$tmp"; return 1; }
  install -m 0644 -- "$tmp/docker.asc" "$BASE_KEYRINGS/docker.asc" || { rm -rf -- "$tmp"; return 1; }
  rm -rf -- "$tmp"
  printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: stable\nArchitectures: %s\nSigned-By: %s/docker.asc\n' "$BASE_DOCKER_URL" "$codename" "$arq" "$BASE_KEYRINGS" >"$BASE_SOURCES" || return 1
  chmod 644 "$BASE_SOURCES"
  prep_ext apt-get update -q >/dev/null || { erro 'base: apt-get update falhou (se o apt disse "not valid yet", confira o relogio da maquina com date e timedatectl)'; return 1; }
  candidato="$(prep_ext apt-cache policy docker-ce 2>/dev/null | awk '/Candidate:/ {print $2}')"
  major="$(base_major_versao "$candidato")" || { erro 'base: nao li a versao candidata do docker-ce'; return 1; }
  (( major >= BASE_DOCKER_MIN )) || { erro "base: docker-ce candidato abaixo da versao $BASE_DOCKER_MIN: nada foi instalado"; return 1; }
  prep_ext env NEEDRESTART_MODE=a apt-get install -y -q "${BASE_PACOTES[@]}" >/dev/null || { erro 'base: instalacao do Docker falhou'; return 1; }
  prep_ext apt-mark hold "${BASE_PACOTES[@]}" >/dev/null || { erro 'base: apt-mark hold falhou'; return 1; }
  base_dizer "docker: instalado (versao principal $major) e mantido com apt-mark hold; a atualizacao do Docker e ato do operador"
}

# base_atualizacoes : unattended-upgrades instalado (o Docker fica em hold, entao ele nao o reinicia).
base_atualizacoes() {
  prep_ext env NEEDRESTART_MODE=a apt-get install -y -q unattended-upgrades >/dev/null || { erro 'base: instalacao do unattended-upgrades falhou'; return 1; }
  base_dizer 'unattended-upgrades: instalado (Docker em hold: so o operador o atualiza)'
}

# base_sshd : só confere e AVISA por NOME; não edita (risco de se trancar).
base_sshd() {
  local cfg pw root
  cfg="$(prep_ext sshd -T 2>/dev/null)" || { aviso 'sshd: nao consegui ler a configuracao (sshd -T): o operador confere PasswordAuthentication e PermitRootLogin'; return 0; }
  pw="$(awk '$1=="passwordauthentication" {print $2}' <<<"$cfg")"
  root="$(awk '$1=="permitrootlogin" {print $2}' <<<"$cfg")"
  [[ $pw == no ]] || aviso 'sshd: PasswordAuthentication nao esta em no: o operador corrige (o instalador nao edita o sshd)'
  [[ $root == no ]] || aviso 'sshd: PermitRootLogin nao esta em no: o operador corrige (o instalador nao edita o sshd)'
  return 0
}

# base_executar : o corpo do "base". Terminal obrigatório (a digitação do fingerprint).
base_executar() {
  base_ganchos
  trust_abrir_entrada || { exec 8>&- 9<&- 2>/dev/null; return 1; }
  trust_dizer 'base: recursos, swap, Docker (repositorio oficial), atualizacoes automaticas e conferencia do sshd'
  base_recursos || { exec 8>&- 9<&-; return 1; }
  base_swap || { exec 8>&- 9<&-; return 1; }
  base_docker || { exec 8>&- 9<&-; return 1; }
  exec 8>&- 9<&-
  base_atualizacoes || return 1
  base_sshd
  base_dizer 'base: concluido. Proximo passo: o preparar (o grupo docker ja existe).'
}
