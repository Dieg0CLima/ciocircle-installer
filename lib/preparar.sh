# shellcheck shell=bash
# install.sh preparar (fatia E2): UMA execucao como ROOT. Cria o usuario de sistema ciocircle (ja com o grupo docker), as pastas de /etc/ciocircle e de
# /srv/ciocircle e a ancora trust.env com os valores que o PO mandou e o root DIGITA. Nao instala pacote, nao mexe em firewall, nao cria o grupo docker,
# nao gera segredo, nao roda git, docker, cosign, ssh-keygen nem rede. CAMINHOS FIXOS (C-3): so os ganchos de teste (INSTALADOR_TESTE=1 e uid real != 0) os trocam.
# Duas fases: A (so leitura: estado de TUDO, depois a digitacao e a comparacao) e B (escrita, so se a fase A nao achou "diferente").
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/ancora.sh
source "$(dirname "${BASH_SOURCE[0]}")/ancora.sh"

PREP_USUARIO=ciocircle
PREP_ETC=/etc/ciocircle
PREP_SRV=/srv/ciocircle
PREP_NOLOGIN=/usr/sbin/nologin
PREP_RAIZ_UID=0
PREP_DIF=()
PREP_CRIADOS=()

# prep_ganchos : so com INSTALADOR_TESTE=1 e uid real DIFERENTE de 0 (em root real todos os ganchos sao ignorados, R-E2-3)
prep_ganchos() {
  # cada gancho so vale na MESMA linha da guarda (INSTALADOR_TESTE=1 e uid real != 0)
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_ETC-} ]] && PREP_ETC=$INSTALADOR_PREFIXO_ETC
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_SRV-} ]] && PREP_SRV=$INSTALADOR_PREFIXO_SRV
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_NOLOGIN-} ]] && PREP_NOLOGIN=$INSTALADOR_NOLOGIN
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && ${INSTALADOR_UID_RAIZ-} =~ ^[0-9]+$ ]] && PREP_RAIZ_UID=$INSTALADOR_UID_RAIZ
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && ${INSTALADOR_FERRAMENTAS-} == /* ]] && PATH="$INSTALADOR_FERRAMENTAS:$PATH"
  # a confirmacao digitada de teste vem por arquivo (nomes proprios do preparar; o ambiente reexecutado so carrega INSTALADOR_*)
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_TRUST_ENTRADA-} ]] && { TRUST_ENTRADA=$INSTALADOR_TRUST_ENTRADA; TRUST_SAIDA=${INSTALADOR_TRUST_SAIDA:-/dev/null}; }
  export PATH
  return 0
}

# preparar_euid_valido UID EUID TESTE HOOK : PURA. 0 se pode agir como root: uid real E efetivo 0 (nunca por "id -u"); ou, so em teste com uid real != 0,
# o gancho INSTALADOR_EUID_TESTE=0 (simula root); em root real o gancho e ignorado.
preparar_euid_valido() {
  local uid=${1-} euid=${2-} teste=${3-} hook=${4-}
  if [[ $uid == 0 && $euid == 0 ]]; then return 0; fi
  if [[ $teste == 1 && $uid != 0 && $hook == 0 ]]; then return 0; fi
  return 1
}

# prep_dir_tabela : CAMINHO|DONO|GRUPO|MODO (os 7 diretorios; pai antes de filho)
prep_dir_tabela() {
  printf '%s\n' \
    "$PREP_ETC|root|root|755" \
    "$PREP_ETC/secrets|$PREP_USUARIO|$PREP_USUARIO|700" \
    "$PREP_SRV|root|root|755" \
    "$PREP_SRV/home|$PREP_USUARIO|$PREP_USUARIO|700" \
    "$PREP_SRV/home/.docker|$PREP_USUARIO|$PREP_USUARIO|700" \
    "$PREP_SRV/instalador|$PREP_USUARIO|$PREP_USUARIO|755" \
    "$PREP_SRV/saida|$PREP_USUARIO|$PREP_USUARIO|750"
}

prep_dif() { PREP_DIF+=("$1"); }

# prep_sob_srv CAMINHO : 0 se o caminho (ja resolvido) esta dentro de /srv/ciocircle (C-1: o root nunca executa codigo dali)
prep_sob_srv() { [[ ${1-} == "$PREP_SRV" || ${1-} == "$PREP_SRV"/* ]]; }

# prep_clone_ok RAIZ : S-5 e C-1: o clone que o root executa: install.sh, cada lib/*.sh, o diretorio e TODOS os pais ate / (ou o limite de teste):
# dono root e NAO gravavel por grupo/outros; nada sob /srv/ciocircle
prep_clone_ok() {
  local raiz=${1-} f d info uid modo ate=/ ok=0
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PAIS_ATE-} ]] && ate=$INSTALADOR_PAIS_ATE
  raiz="$(cd -P "$raiz" 2>/dev/null && pwd -P)" || { prep_dif "clone: diretorio do install.sh ilegivel"; return 1; }
  if prep_sob_srv "$raiz"; then
    erro "o preparar nao roda de dentro de $PREP_SRV: o root nunca executa codigo de uma pasta que o usuario da aplicacao pode alterar (use o clone do root)"
    return 1
  fi
  for f in "$raiz/install.sh" "$raiz"/lib/*.sh; do
    if [[ -L $f ]]; then prep_dif "clone: $f e um link: recusado (o root so carrega arquivos comuns do proprio clone)"; ok=1; continue; fi
    info="$(stat -c '%u %a' -- "$f" 2>/dev/null)" || { prep_dif "clone: $f ilegivel"; ok=1; continue; }
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$PREP_RAIZ_UID" ]] || (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: $f precisa ser do root e nao gravavel por grupo/outros"; ok=1; fi
  done
  d=$raiz/lib
  info="$(stat -c '%u %a' -- "$d" 2>/dev/null)" || { prep_dif "clone: $d ilegivel"; ok=1; }
  if [[ -n $info ]]; then
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$PREP_RAIZ_UID" ]] || (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: o diretorio $d precisa ser do root e nao gravavel por grupo/outros"; ok=1; fi
  fi
  d=$raiz
  while :; do
    info="$(stat -c '%u %a' -- "$d" 2>/dev/null)" || { prep_dif "clone: $d ilegivel"; ok=1; break; }
    uid=${info%% *}; modo=${info#* }
    if [[ $uid != "$PREP_RAIZ_UID" ]] || (( (8#$modo & 8#022) != 0 )); then prep_dif "clone: o diretorio $d precisa ser do root e nao gravavel por grupo/outros"; ok=1; fi
    [[ $d == "$ate" || $d == / ]] && break
    d="$(dirname "$d")"
  done
  return "$ok"
}

# ---- fase A: leitura ----
prep_estado_usuario() {
  local linha uid gid home shell nome_grupo g sup=()
  if ! linha="$(getent passwd "$PREP_USUARIO" 2>/dev/null)"; then
    if getent group "$PREP_USUARIO" >/dev/null 2>&1; then prep_dif "o grupo $PREP_USUARIO existe SEM o usuario (orfao): o operador decide; o preparar nao o apaga nem o reaproveita"; fi
    PREP_USUARIO_AUSENTE=1; return 0
  fi
  PREP_USUARIO_AUSENTE=0
  IFS=: read -r _ _ uid gid _ home shell <<<"$linha"
  (( uid >= 1 && uid <= 999 )) || prep_dif "usuario $PREP_USUARIO: uid de LOGIN (nao de sistema)"
  [[ $shell == "$PREP_NOLOGIN" ]] || prep_dif "usuario $PREP_USUARIO: shell diferente de $PREP_NOLOGIN"
  [[ $home == /nonexistent ]] || prep_dif "usuario $PREP_USUARIO: home diferente de /nonexistent"
  nome_grupo="$(getent group "$gid" 2>/dev/null | cut -d: -f1)"
  [[ $nome_grupo == "$PREP_USUARIO" ]] || prep_dif "usuario $PREP_USUARIO: grupo primario diferente de $PREP_USUARIO"
  while IFS=: read -r g _ _ membros; do
    case ",$membros," in *",$PREP_USUARIO,"*) sup+=("$g") ;; esac
  done < <(getent group 2>/dev/null)
  if [[ ${#sup[@]} -ne 1 || ${sup[0]-} != docker ]]; then
    prep_dif "usuario $PREP_USUARIO: grupos suplementares diferentes de exatamente docker; o operador decide e, se concordar, roda por conta propria: usermod -aG docker $PREP_USUARIO (o preparar NUNCA executa usermod)"
  fi
}

prep_estado_sistema() {
  [[ -x $PREP_NOLOGIN ]] || prep_dif "$PREP_NOLOGIN ausente: instale o pacote que o fornece antes de rodar o preparar"
  getent group docker >/dev/null 2>&1 || prep_dif "o grupo docker nao existe: instale o docker antes de rodar o preparar (ele nao cria o grupo)"
  prep_estado_usuario
}

# prep_estado_dir CAMINHO DONO GRUPO MODO : 0 = igual, 2 = ausente, 1 = diferente (registra a acao)
prep_estado_dir() {
  local c=$1 dono=$2 grupo=$3 modo=$4 info pai
  if [[ -L $c ]]; then prep_dif "$c e um LINK: o operador o remove e confere antes de rodar de novo"; return 1; fi
  if [[ ! -e $c ]]; then return 2; fi
  if [[ ! -d $c ]]; then prep_dif "$c existe e NAO e diretorio: o operador o remove ou move e confere"; return 1; fi
  info="$(stat -c '%U %G %a' -- "$c" 2>/dev/null)" || { prep_dif "$c ilegivel"; return 1; }
  if [[ $info != "$dono $grupo $modo" ]]; then
    prep_dif "$c com dono, grupo ou modo diferentes do esperado ($dono:$grupo, modo 0$modo): o operador confere e corrige por conta propria"
    return 1
  fi
  pai="$(dirname "$c")"
  if [[ $pai != "$c" ]]; then
    info="$(stat -c '%U %a' -- "$pai" 2>/dev/null)" || true
    if [[ -n $info ]] && (( (8#${info#* } & 8#022) != 0 )); then prep_dif "o pai de $c e gravavel por grupo/outros: o operador corrige"; return 1; fi
  fi
  return 0
}

prep_fase_a_sistema() {
  local c dono grupo modo rc
  PREP_DIF=()
  prep_estado_sistema
  while IFS='|' read -r c dono grupo modo; do
    prep_estado_dir "$c" "$dono" "$grupo" "$modo" || true
  done < <(prep_dir_tabela)
}

# prep_ler_campo ROTULO REGEX : le o valor DUAS vezes (digitacao + confirmacao) pelo terminal (fd 9), apara as pontas (espaco, CR, LF), ate 3 tentativas
# SEM escrever nada; o erro diz o CAMPO, nunca o valor. O valor fica em PREP_VALOR.
prep_ler_campo() {
  local rotulo=$1 re=$2 tent v1 v2
  for tent in 1 2 3; do
    trust_dizer "Digite $rotulo (canal do PO): "
    IFS= read -r -u 9 v1 || { erro "entrada ausente: $rotulo"; return 1; }
    v1="${v1#"${v1%%[![:space:]]*}"}"; v1="${v1%"${v1##*[![:space:]]}"}"
    if [[ ! $v1 =~ $re ]]; then erro "formato invalido: $rotulo (tentativa $tent de 3)"; continue; fi
    trust_dizer "Digite $rotulo de novo (confirmacao): "
    IFS= read -r -u 9 v2 || { erro "confirmacao ausente: $rotulo"; return 1; }
    v2="${v2#"${v2%%[![:space:]]*}"}"; v2="${v2%"${v2##*[![:space:]]}"}"
    if [[ $v1 != "$v2" ]]; then erro "confirmacao diferente: $rotulo (tentativa $tent de 3)"; continue; fi
    PREP_VALOR=$v1
    return 0
  done
  erro "3 tentativas esgotadas: $rotulo; nada foi escrito"
  return 1
}

# ---- fase B: escrita ----
prep_criar() {
  local c dono grupo modo rc
  umask 077
  if [[ $PREP_USUARIO_AUSENTE == 1 ]]; then
    useradd --system --user-group --no-create-home --home-dir /nonexistent --shell "$PREP_NOLOGIN" -G docker "$PREP_USUARIO" || return 1
    PREP_CRIADOS+=("usuario $PREP_USUARIO")
  fi
  while IFS='|' read -r c dono grupo modo; do
    rc=0; prep_estado_dir "$c" "$dono" "$grupo" "$modo" || rc=$?
    if (( rc == 2 )); then
      install -d -m "0$modo" -o "$dono" -g "$grupo" -- "$c" || return 1
      PREP_CRIADOS+=("$c")
    elif (( rc != 0 )); then return 1; fi
  done < <(prep_dir_tabela)
}

# proximos passos: o MESMO bloco do README (teste de igualdade, L-E2Q-4)
prep_proximos_passos() {
  cat <<'BLOCO'
PROXIMOS PASSOS (o root nunca executa nada de /srv/ciocircle/instalador):
1. no clone do root, antes de qualquer coisa: git -C /root/ciocircle-installer checkout --detach <hash completo de 40 hexadecimais do PO>
2. conferir: git -C /root/ciocircle-installer rev-parse HEAD (igual ao hash do PO) e git -C /root/ciocircle-installer status --porcelain --ignored --untracked-files=all (vazio)
3. como ciocircle, clonar uma vez: sudo -u ciocircle -- env HOME=/srv/ciocircle/home git clone <URL do repositorio> /srv/ciocircle/instalador
4. atualizar antes de verificar: sudo -u ciocircle -- env HOME=/srv/ciocircle/home git -C /srv/ciocircle/instalador fetch --tags
5. conferir o servidor: sudo -u ciocircle -- bash /srv/ciocircle/instalador/install.sh preflight --perfil <hml|prod>
6. criar a pasta da verificacao: sudo -u ciocircle -- install -d -m 0700 /srv/ciocircle/saida/<tag>
7. verificar a release: sudo -u ciocircle -- env HOME=/srv/ciocircle/home bash /srv/ciocircle/instalador/install.sh verificar --perfil <hml|prod> --saida /srv/ciocircle/saida/<tag> --docker-config /srv/ciocircle/home/.docker ...
8. segredos: sudo -u ciocircle -- bash /srv/ciocircle/instalador/install.sh segredos --perfil <hml|prod>
AVISO: o usuario no grupo docker equivale a root; o modo 0600 protege os segredos dos OUTROS usuarios.
BLOCO
}

# servidor_preparar RAIZ_DO_INSTALADOR : codigo de saida 0 = tudo igual ou criado; 1 = PAROU (nada escrito na fase A); 2 = uso/ambiente
servidor_preparar() {
  local raiz=${1-} trust fp sha rc=0
  shift
  recusa_xtrace || return 2
  prep_ganchos
  aviso_teste_servidor
  [[ $# -eq 0 ]] || { erro "argumento desconhecido: $1"; return 2; }
  preparar_euid_valido "$UID" "$EUID" "${INSTALADOR_TESTE-}" "${INSTALADOR_EUID_TESTE-}" || { erro 'o preparar exige root de verdade (uid real e efetivo 0)'; return 2; }
  PREP_DIF=()
  prep_clone_ok "$raiz" || { local d; for d in "${PREP_DIF[@]}"; do erro "$d"; done; return 1; }
  trust="$PREP_ETC/trust.env"
  # A1: leitura de TUDO do sistema, SEM pedir digitacao
  prep_fase_a_sistema
  if [[ ${#PREP_DIF[@]} -gt 0 ]]; then
    local d; for d in "${PREP_DIF[@]}"; do erro "$d"; done
    erro 'PAROU: nada foi escrito e nenhuma digitacao foi pedida'
    return 1
  fi
  # A2: digitacao (duas vezes cada campo); sem terminal = recusa
  trust_abrir_entrada || { exec 8>&- 9<&- 2>/dev/null; return 1; }
  if ! prep_ler_campo 'o fingerprint da chave de tags (SHA256:...)' '^SHA256:[A-Za-z0-9+/]{43}$'; then exec 8>&- 9<&-; return 1; fi
  fp=$PREP_VALOR
  if ! prep_ler_campo 'o sha256 do cosign.pub (64 hexadecimais)' '^[0-9a-f]{64}$'; then exec 8>&- 9<&-; return 1; fi
  sha=$PREP_VALOR
  exec 8>&- 9<&-
  # A3: comparacao com a ancora existente (nunca sobrescreve)
  PREP_TRUST_EXISTE=0
  if trust_ler "$trust"; then
    if [[ $fp == "$TRUST_FP" && $sha == "$TRUST_PUB_SHA" ]]; then PREP_TRUST_EXISTE=1; else
      erro "PAROU: $trust existe e e DIFERENTE do digitado; nada foi escrito. Troca de chave e decisao escrita do PO: o root apaga o arquivo e roda de novo"
      return 1
    fi
  elif [[ ${TRUST_ESTADO-} == recusada ]]; then
    erro "PAROU: $trust existe mas foi RECUSADO (dono, modo ou link errados); nada foi escrito: o operador o corrige"
    return 1
  fi
  # B: escrita
  PREP_CRIADOS=()
  prep_criar || { erro "FALHA no meio da escrita; ja criado nesta execucao: ${PREP_CRIADOS[*]:-nada}"; return 1; }
  if [[ $PREP_TRUST_EXISTE == 0 ]]; then
    # L-E2-4: o trust.env NAO pode ter surgido desde a fase A (nunca sobrescreve)
    if [[ -e $trust || -L $trust ]]; then erro "PAROU: $trust surgiu durante a execucao; nada foi sobrescrito (ja criado: ${PREP_CRIADOS[*]:-nada})"; return 1; fi
    trust_gravar "$trust" "$fp" "$sha" || { erro "FALHA ao gravar $trust; ja criado nesta execucao: ${PREP_CRIADOS[*]:-nada}"; return 1; }
    PREP_CRIADOS+=("$trust")
  fi
  if [[ ${#PREP_CRIADOS[@]} -eq 0 ]]; then printf 'tudo ja estava igual: nada a fazer\n'; else printf 'criado nesta execucao: %s\n' "${PREP_CRIADOS[*]}"; fi
  prep_proximos_passos
  return "$rc"
}
