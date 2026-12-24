# shellcheck shell=bash
# Fatia F1: as ENTRADAS do instalador (tag, perfil, namespace, conta, saida, repo, trust-env), validadas num lugar so. Valor recusado = mensagem so
# com o NOME do campo. Nada aqui le o token, toca o docker ou grava arquivo. Reaproveitada pelo subcomando janela (lib/janela.sh).
_ENT_AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ $(type -t erro) == function ]] || source "$_ENT_AQUI/common.sh"
[[ $(type -t input_caminho) == function ]] || source "$_ENT_AQUI/input.sh"

# entradas_prefixos : ENT_SRV e ENT_ETC. Os ganchos de prefixo so valem com INSTALADOR_TESTE=1 e uid real diferente de 0 (como no preparar).
entradas_prefixos() {
  ENT_SRV=/srv/ciocircle
  ENT_ETC=/etc/ciocircle
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_SRV-} ]] && ENT_SRV=$INSTALADOR_PREFIXO_SRV
  [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 && -n ${INSTALADOR_PREFIXO_ETC-} ]] && ENT_ETC=$INSTALADOR_PREFIXO_ETC
  return 0
}

# input_conta_maquina VALOR : nome de conta de maquina do registro (letras, numeros e hifen; nunca e-mail, ponto, arroba ou barra).
input_conta_maquina() {
  [[ ${1-} =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,38}$ ]] || { erro 'entrada invalida: CONTA'; return 1; }
}

# entradas_ler OPCOES... : preenche ENT_TAG ENT_PERFIL ENT_NS ENT_CONTA ENT_SAIDA ENT_REPO ENT_TRUST. Retorno 2 = entrada invalida (o valor nunca e ecoado).
# $1 do chamador: ENT_AQUI (o clone do instalador). --repo so aceita o proprio clone; --trust-env diferente do padrao so em teste.
entradas_ler() {
  local aqui=${ENT_AQUI:?} real_repo
  ENT_TAG='' ENT_PERFIL='' ENT_NS='' ENT_CONTA='' ENT_SAIDA='' ENT_REPO=$aqui
  entradas_prefixos
  ENT_TRUST=$ENT_ETC/trust.env
  while (( $# > 0 )); do
    if [[ $1 == --* ]]; then [[ $# -ge 2 ]] || { erro "a opcao $1 exige um valor"; return 2; }; fi
    case $1 in
      --tag) ENT_TAG=${2-}; shift 2 ;;
      --perfil) ENT_PERFIL=${2-}; shift 2 ;;
      --namespace) ENT_NS=${2-}; shift 2 ;;
      --conta) ENT_CONTA=${2-}; shift 2 ;;
      --saida) ENT_SAIDA=${2-}; shift 2 ;;
      --repo) ENT_REPO=${2-}; shift 2 ;;
      --trust-env) ENT_TRUST=${2-}; shift 2 ;;
      *) erro "argumento desconhecido: $1"; return 2 ;;
    esac
  done
  verify_tag_regex "$ENT_TAG" || return 2
  case $ENT_PERFIL in hml|prod) ;; *) erro 'perfil invalido (use hml ou prod)'; return 2 ;; esac
  input_nome_ghcr "$ENT_NS" NAMESPACE || return 2
  input_conta_maquina "$ENT_CONTA" || return 2
  input_caminho "$ENT_SAIDA" SAIDA || return 2
  [[ $ENT_SAIDA == "$ENT_SRV"/saida/* && ${ENT_SAIDA#"$ENT_SRV"/saida/} =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*$ ]] || { erro 'entrada invalida: SAIDA (use um nome novo sob a pasta saida do servidor)'; return 2; }
  input_caminho "$ENT_REPO" REPO || return 2
  real_repo="$(cd "$ENT_REPO" 2>/dev/null && pwd -P)" || { erro 'entrada invalida: REPO'; return 2; }
  [[ $real_repo == "$aqui" ]] || { erro 'entrada invalida: REPO (a janela so aceita o proprio clone do instalador)'; return 2; }
  input_caminho "$ENT_TRUST" TRUST_ENV || return 2
  if [[ $ENT_TRUST != "$ENT_ETC/trust.env" ]]; then
    [[ ${INSTALADOR_TESTE-} == 1 && $UID != 0 ]] || { erro 'entrada invalida: TRUST_ENV (a janela so usa a ancora padrao do servidor)'; return 2; }
  fi
  return 0
}

# entradas_slots PERFIL : os dois slots de digest do perfil (hml baixa a web-hml; prod, a web)
entradas_slots() {
  case ${1-} in
    hml) ENT_SLOTS=(API_DIGEST WEB_HML_DIGEST) ;;
    prod) ENT_SLOTS=(API_DIGEST WEB_DIGEST) ;;
    *) return 1 ;;
  esac
}

# servidor_entradas OPCOES... : so confere e relata (campo: ok); nao grava nada, nao le o token, nao mostra valor algum.
servidor_entradas() {
  local rc=0
  [[ $EUID != 0 ]] || { erro 'rode como o usuario ciocircle, nunca como root'; return 2; }
  entradas_ler "$@" || rc=$?
  (( rc == 0 )) || return "$rc"
  printf 'tag: ok\nperfil: ok\nnamespace: ok\nconta: ok\nsaida: ok\nrepo: ok\ntrust-env: ok\ntoken: nao lido (so a janela o le)\n'
}
