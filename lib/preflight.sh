# shellcheck shell=bash
# PREFLIGHT: SO LEITURA (teste estatico prova que este arquivo nao tem primitiva de escrita). Nao toca o daemon do docker: so "command -v",
# "docker --version" e "docker compose version". Cada item: OK, FALHA ou AVISO; so nomes e contagens, nunca valor.
# shellcheck source=lib/segleitura.sh
source "$(dirname "${BASH_SOURCE[0]}")/segleitura.sh"

PF_FALHAS=0
pf_ok() { printf 'OK     %s\n' "$*"; }
pf_aviso() { printf 'AVISO  %s\n' "$*"; }
pf_falha() { printf 'FALHA  %s\n' "$*"; PF_FALHAS=$((PF_FALHAS + 1)); }

# seg_parse_opcoes ARGS... : define SEG_USUARIO, SEG_DIR_ARG e o PERFIL (--perfil hml|prod, padrao hml; dele sai o nome do banco). Opcao sem valor ou desconhecida = recusa (valor da senha NUNCA por argumento).
seg_parse_opcoes() {
  SEG_USUARIO=$SEG_USUARIO_PADRAO
  seg_define_perfil "$SEG_PERFIL_PADRAO"
  SEG_DIR_ARG=$SEG_DIR_PADRAO
  SEG_EMAIL_FLAG=''
  while [[ $# -gt 0 ]]; do
    case $1 in
      --email|--email=*)  # D180: modo de e-mail EXPLICITO (mailpit|real); lista fechada; o valor nunca e segredo
        if [[ $1 == --email ]]; then
          [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; return 2; }
          SEG_EMAIL_FLAG=$2; shift 2
        else SEG_EMAIL_FLAG=${1#--email=}; shift; fi
        seg_email_modo_valido "$SEG_EMAIL_FLAG" || { erro 'email: valor invalido (use mailpit ou real)'; return 2; } ;;
      --perfil)
        [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; return 2; }
        seg_define_perfil "$2" || { erro 'perfil invalido (use hml ou prod)'; return 2; }
        shift 2 ;;
      --usuario-app|--segredos-dir)
        [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; return 2; }
        if [[ $1 == --usuario-app ]]; then SEG_USUARIO=$2; else SEG_DIR_ARG=$2; fi
        shift 2 ;;
      *) erro "argumento desconhecido: $1"; return 2 ;;
    esac
  done
}

pf_ferramentas() {
  local f
  for f in docker openssl git stat getent realpath id df; do
    if command -v "$f" >/dev/null 2>&1; then pf_ok "ferramenta presente: $f"; else pf_falha "ferramenta ausente: $f (procurada so em /usr/sbin:/usr/bin:/sbin:/bin; o PATH do operador nao e usado)"; fi
  done
  if command -v docker >/dev/null 2>&1; then
    if docker --version >/dev/null 2>&1; then pf_ok 'docker --version responde (cliente)'; else pf_falha 'docker --version falhou'; fi
    if docker compose version >/dev/null 2>&1; then pf_ok 'docker compose version responde (plugin do cliente)'; else pf_falha 'plugin compose do docker ausente (instale o plugin do compose)'; fi
  fi
}

pf_sistema() {
  local osr mem kb dir livre
  osr="$(seg_gancho INSTALADOR_OS_RELEASE /etc/os-release)"
  if [[ -r $osr ]] && grep -q '^ID=ubuntu$' "$osr" && grep -Eq '^VERSION_ID="?[0-9]{2}\.04"?$' "$osr"; then pf_ok 'Ubuntu LTS (.04)'; else pf_falha 'sistema nao e Ubuntu LTS (.04)'; fi
  if [[ ${BASH_VERSINFO[0]} -ge 5 ]]; then pf_ok 'bash 5 ou mais novo'; else pf_falha 'bash anterior ao 5'; fi
  mem="$(seg_gancho INSTALADOR_PROC_MEMINFO /proc/meminfo)"
  kb="$(awk '/^MemTotal:/ {print $2}' "$mem" 2>/dev/null)"
  # 8 GB nominais: o kernel reserva parte, entao o piso e 7,6 milhoes de kB
  if [[ $kb =~ ^[0-9]+$ ]] && [[ $kb -ge 7600000 ]]; then pf_ok 'RAM de 8 GB ou mais'; else pf_falha 'RAM abaixo de 8 GB'; fi
  # os dados ficam sob /srv/ciocircle (C-4, fatia G): mede AQUI (ou no pai existente mais proximo); gancho de teste so com INSTALADOR_TESTE=1
  dir="$(seg_gancho INSTALADOR_PREFIXO_SRV /srv/ciocircle)"
  while [[ ! -d $dir && $dir != / ]]; do dir="$(dirname -- "$dir")"; done
  livre="$(df -Pk -- "$dir" 2>/dev/null | awk 'NR==2 {print $4}')"
  if [[ $livre =~ ^[0-9]+$ ]] && [[ $livre -ge 83886080 ]]; then pf_ok "disco livre de 80 GB ou mais (medido em $dir)"; else pf_falha "disco livre abaixo de 80 GB (medido em $dir)"; fi
}

pf_portas() {
  local p saida
  saida="$(ss -ltn 2>/dev/null)" || { pf_aviso 'nao foi possivel listar portas (ss)'; return 0; }
  for p in 80 443; do
    if grep -Eq "[:.]${p}[[:space:]]" <<<"$saida"; then pf_aviso "porta $p em escuta: sem root nao ha como provar que e a stack do Hub (confira)"; else pf_ok "porta $p livre"; fi
  done
  if command -v ufw >/dev/null 2>&1; then pf_aviso 'ufw presente (apenas relatado; o instalador nao o altera)'; fi
}

pf_grupo_docker() {
  local linha membros m outros=0
  linha="$(getent group docker 2>/dev/null)" || { pf_falha 'grupo docker nao existe'; return 0; }
  membros=${linha##*:}
  if [[ ,$membros, == *",$SEG_USUARIO,"* ]]; then pf_ok 'o usuario da aplicacao esta no grupo docker (equivale a root: o 0600 protege dos OUTROS usuarios do servidor)'; else pf_falha "o usuario da aplicacao nao esta no grupo docker (adicione: usermod -aG docker USUARIO)"; fi
  IFS=, read -r -a mm <<<"$membros"
  for m in "${mm[@]}"; do [[ -z $m || $m == "$SEG_USUARIO" || $m == root ]] || outros=$((outros + 1)); done
  if [[ $outros -gt 0 ]]; then pf_aviso "ha $outros OUTRO(s) membro(s) no grupo docker alem do usuario da aplicacao e de root"; fi
}

pf_diretorio() {
  local dir=$1
  if segdir_validar "$dir" 2>/dev/null; then pf_ok 'diretorio de segredos: dono, modo 0700, sem link, pais de root, disco local'; return 0; fi
  if [[ ! -d $dir ]]; then
    pf_falha "diretorio de segredos ausente: $(seg_comando_criar_dir "$SEG_USUARIO")"
  else
    pf_falha "diretorio de segredos recusado: $(segdir_validar "$dir" 2>&1 | sed 's/^erro: //' | head -1)"
  fi
  return 1
}

pf_arquivos() {
  local a
  seg_estado_conjunto
  seg_classe_conjunto
  for a in "${SEG_ARQUIVOS[@]}"; do pf_ok "arquivo $a: ${SEG_ST[$a]}"; done
  if [[ $SEG_PERFIL == prod && -f $SEG_DIR/api.env && ! -L $SEG_DIR/api.env ]]; then
    seg_prod_sem_envio_real "$SEG_DIR/api.env" || pf_falha 'perfil prod: api.env com envio real ligado (Decisao 180)'
  fi
  case $SEG_CLASSE in
    ausente) pf_ok 'conjunto de segredos: ausente (o comando segredos os cria)' ;;
    completo) pf_ok 'conjunto de segredos: completo' ;;
    *) pf_falha 'conjunto de segredos em MISTURA (parte existe, parte nao ou invalida): o comando segredos recusara' ;;
  esac
}

pf_rastreados() {
  local raiz=$1 achados
  if ! git -C "$raiz" rev-parse --is-inside-work-tree >/dev/null 2>&1; then pf_aviso 'o instalador nao esta em um clone git: rastreio de *.env nao conferido'; return 0; fi
  achados="$(git -C "$raiz" ls-files -- '*.env' 2>/dev/null | grep -vc '^$' || true)"
  if [[ ${achados:-0} == 0 ]]; then pf_ok 'nenhum *.env rastreado pelo git do clone'; else pf_falha "$achados arquivo(s) *.env rastreado(s) pelo git do clone"; fi
}

servidor_preflight() {
  local rc=0 raiz uid
  recusa_xtrace || return 2
  aviso_teste_servidor
  seg_path_seguro
  seg_parse_opcoes "$@" || return 2
  pf_ok "perfil: $SEG_PERFIL (banco $SEG_DB_BASE)"
  seg_usuario_valido "$SEG_USUARIO" || return 1
  input_caminho "$SEG_DIR_ARG" SEGREDOS_DIR || return 2
  raiz="$(raiz_do_instalador)"
  uid="$(seg_euid)"
  if [[ $(id -un) == "$SEG_USUARIO" ]]; then pf_ok 'quem executa e o usuario da aplicacao'; else pf_falha "execute como o usuario da aplicacao ($SEG_USUARIO), por exemplo sudo -u $SEG_USUARIO -- bash install.sh ...: o dono dos segredos e quem executa"; fi
  [[ $uid != 0 ]] || pf_falha 'nao execute como root: o dono dos segredos e quem executa'
  pf_sistema
  pf_ferramentas
  pf_portas
  pf_grupo_docker
  if pf_diretorio "$SEG_DIR_ARG"; then SEG_DIR=$SEG_DIR_ARG; pf_arquivos; fi
  pf_rastreados "$raiz"
  if [[ $PF_FALHAS -gt 0 ]]; then printf 'RESULTADO: %d FALHA(S)\n' "$PF_FALHAS"; rc=1; else printf 'RESULTADO: OK\n'; fi
  return "$rc"
}
