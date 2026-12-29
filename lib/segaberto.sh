# shellcheck shell=bash
# D188 A2.2: regras do envio ABERTO da homologacao (D195/D197/D199/D200). SO funcoes de validacao: sem primitiva de escrita, nunca imprime valor, tamanho ou prefixo.
# Espelham a API (real_mail_policy / P-1 / P-2b da Trilha): MAIL_REAL_FROM tambem em hml.ciocircle.com.br (ACRESCENTA ao dominio permitido); MAIL_REAL_RECIPIENT_SCOPE so
# hml + modo real e so o literal exato; HML_PURGE_CONFIRMED so hml e so o literal exato; MAIL_REAL_DAILY_CAP >= 10 no modo aberto; tetos diarios por IP (2 ENV).
# Producao NUNCA herda valor da hml: as duas primeiras variaveis em prod = recusa por NOME; os tetos em prod so valem 1..1000 se presentes (ausentes = padrao da API, 20 e 100).

SEG_TETO_PARTICIPE=MAIL_TRIGGER_DAILY_PARTICIPE_PER_IP
SEG_TETO_CODIGO=MAIL_TRIGGER_DAILY_CODE_PER_IP

# remetente: o mesmo formato do seg_mail_endereco_ok; SO com SEG_PERFIL=hml o dominio pode ter o subdominio hml. (nunca outro subdominio, nunca sufixo solto)
seg_ab_from_ok() {
  local at=$'\x40' sub=
  [[ ${SEG_PERFIL-} == hml ]] && sub='(hml\.)?'   # o subdominio so vale na homologacao; producao NUNCA herda (usa so o dominio raiz)
  [[ ${1-} != *$'\n'* && ${1-} =~ ^[a-z0-9][a-z0-9._+-]{0,63}${at}${sub}ciocircle\.com\.br$ ]]
}
# literais EXATOS (vazio, espaco, caixa diferente ou outro valor = invalido)
seg_ab_scope_ok() { [[ ${1-} == any-homologacao ]]; }
seg_ab_purge_ok() { [[ ${1-} == sim ]]; }
# inteiro decimal estrito 1..1000 (a API: \A([1-9][0-9]{0,2}|1000)\z): sem zero a esquerda, sinal, espaco, octal, hex nem 1_0
seg_ab_teto_ok() { [[ ${1-} != *$'\n'* && ${1-} =~ ^([1-9][0-9]{0,2}|1000)$ ]]; }

# seg_aberto ARRAY_DO_API_ENV : retorno 1 se algo INVALIDO. Diz so NOMES. Chamar depois do seg_email_par (usa SEG_PERFIL e SEG_EMAIL_MODO).
seg_aberto() {
  local -n _ab=$1
  local rc=0 aberto=0 k
  if [[ $SEG_PERFIL == prod ]]; then
    for k in MAIL_REAL_RECIPIENT_SCOPE HML_PURGE_CONFIRMED; do
      [[ -z ${_ab[$k]+x} ]] || { erro "INVALIDA: api.env: $k (producao: esta variavel so existe na homologacao; remova a linha)"; rc=1; }
    done
  else
    if [[ -n ${_ab[MAIL_REAL_RECIPIENT_SCOPE]+x} ]]; then
      if [[ ${SEG_EMAIL_MODO-} != real ]]; then erro 'INVALIDA: api.env: MAIL_REAL_RECIPIENT_SCOPE (so existe no modo de e-mail REAL da homologacao; remova a linha)'; rc=1
      elif seg_ab_scope_ok "${_ab[MAIL_REAL_RECIPIENT_SCOPE]}"; then aberto=1
      else erro 'INVALIDA: api.env: MAIL_REAL_RECIPIENT_SCOPE (so o valor exato any-homologacao; para o modo fechado apague a linha)'; rc=1; fi
    fi
    if [[ -n ${_ab[HML_PURGE_CONFIRMED]+x} ]] && ! seg_ab_purge_ok "${_ab[HML_PURGE_CONFIRMED]}"; then
      erro 'INVALIDA: api.env: HML_PURGE_CONFIRMED (so o valor exato sim; para nao apagar apague a linha)'; rc=1
    fi
    # a API so le a variavel com HUB_AMBIENTE=homologacao e RECUSA o boot com ela presente fora da homologacao: o instalador exige o par (por NOME)
    if [[ -n ${_ab[HML_PURGE_CONFIRMED]+x} && ${_ab[HUB_AMBIENTE]-} != homologacao ]]; then
      erro 'FALTA: api.env: HUB_AMBIENTE (deve valer homologacao quando HML_PURGE_CONFIRMED esta presente: a API recusa subir sem o par)'; rc=1
    fi
  fi
  # tetos diarios por IP: presente = inteiro 1..1000 (inclusive vazia = invalida); ausente = padrao da API
  for k in "$SEG_TETO_PARTICIPE" "$SEG_TETO_CODIGO"; do
    if [[ -n ${_ab[$k]+x} ]] && ! seg_ab_teto_ok "${_ab[$k]}"; then erro "INVALIDA: api.env: $k (inteiro decimal de 1 a 1000, sem zero a esquerda)"; rc=1; fi
  done
  if (( aberto )); then
    # modo ABERTO: os dois tetos sao OBRIGATORIOS (sem eles a hml herdaria 20 e 100): Participe <= 19 e codigo <= 10
    [[ -n ${_ab[$SEG_TETO_PARTICIPE]+x} ]] || { erro "FALTA: api.env: $SEG_TETO_PARTICIPE (modo aberto: obrigatoria, de 1 a 19)"; rc=1; }
    [[ -n ${_ab[$SEG_TETO_CODIGO]+x} ]] || { erro "FALTA: api.env: $SEG_TETO_CODIGO (modo aberto: obrigatoria, de 1 a 10)"; rc=1; }
    if seg_ab_teto_ok "${_ab[$SEG_TETO_PARTICIPE]-}" && (( 10#${_ab[$SEG_TETO_PARTICIPE]} > 19 )); then erro "INVALIDA: api.env: $SEG_TETO_PARTICIPE (modo aberto: no maximo 19)"; rc=1; fi
    if seg_ab_teto_ok "${_ab[$SEG_TETO_CODIGO]-}" && (( 10#${_ab[$SEG_TETO_CODIGO]} > 10 )); then erro "INVALIDA: api.env: $SEG_TETO_CODIGO (modo aberto: no maximo 10)"; rc=1; fi
    # teto diario global no modo aberto: >= 10 (a API recusa o boot abaixo disso)
    if [[ -n ${_ab[MAIL_REAL_DAILY_CAP]-} ]] && [[ ${_ab[MAIL_REAL_DAILY_CAP]} =~ ^[0-9]{1,3}$ ]] && (( 10#${_ab[MAIL_REAL_DAILY_CAP]} < 10 )); then
      erro 'INVALIDA: api.env: MAIL_REAL_DAILY_CAP (modo aberto: no minimo 10)'; rc=1
    fi
  fi
  return "$rc"
}
