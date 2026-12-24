#!/usr/bin/env bash
# F1, install.sh entradas: so confere e relata (nao grava, nao le token, nao ecoa valor). Uso/ajuda cita os subcomandos novos; os antigos seguem.
set -uo pipefail
# shellcheck source=test/helpers_f.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers_f.sh"
f1_monta
ENT() { run env INSTALADOR_TESTE=1 "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_PREFIXO_ETC=$ETC" "$@"; }
BASE=(--tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida "$SRV/saida/nova")
antes="$(so_dir "$SRV/saida")$(so_dir "$SRV/home/.docker")"

ENT bash "$CP/install.sh" entradas "${BASE[@]}"; assert_rc 0 "entradas validas"
for c in tag perfil namespace conta saida repo trust-env; do assert_contem "$RUN_OUT" "$c: ok" "relata o campo $c"; done
assert_contem "$RUN_OUT" 'token: nao lido' "diz que nao leu o token"
assert_eq "$antes" "$(so_dir "$SRV/saida")$(so_dir "$SRV/home/.docker")" "entradas nao grava nada em saida nem em home/.docker"
assert_eq "" "$(so_dir "$SRV/saida")" "a saida nao foi criada"
ENT bash "$CP/install.sh" entradas "${BASE[@]/hml/prod}"; assert_rc 0 "perfil prod"

# cada campo invalido recusa com rc 2, so com o NOME do campo, sem ecoar o valor (a sentinela serve de valor)
S=$SENTINELA_SEGREDO
bad() { # CAMPO VALOR : troca o valor da opcao CAMPO
  local -a a=("${BASE[@]}"); local i
  for ((i = 0; i < ${#a[@]}; i++)); do [[ ${a[i]} == "$1" ]] && a[i + 1]=$2; done
  ENT bash "$CP/install.sh" entradas "${a[@]}"
}
bad --tag "$S"; assert_rc 2 "tag invalida"; assert_nao_contem "$RUN_OUT" "$S" "tag: valor nao ecoado"
bad --tag v1.0.0-rc1; assert_rc_diferente_de_zero "tag fora da regex de release"
bad --perfil "$S"; assert_rc 2 "perfil invalido"; assert_nao_contem "$RUN_OUT" "$S" "perfil: valor nao ecoado"
bad --namespace "$S"; assert_rc 2 "namespace invalido"; assert_nao_contem "$RUN_OUT" "$S" "namespace: valor nao ecoado"
for v in 'a@b' 'a.b' 'a/b' '-x' 'a b' '' "$(printf 'a%.0s' $(seq 41))"; do bad --conta "$v"; assert_rc 2 "conta invalida: '${v:0:12}'"; assert_contem "$RUN_OUT" CONTA "conta: mensagem com o NOME do campo"; done
bad --conta "$S"; assert_nao_contem "$RUN_OUT" "$S" "conta: valor nao ecoado"
for v in "$SRV/saida" "$SRV/saida/" "$SRV/saida/a/b" "$SRV/saida/.." "$SRV/saida/." "$SRV/outra/x" "/tmp/x" "relativo" "$SRV/saida/a b"; do bad --saida "$v"; assert_rc 2 "saida fora de saida/<nome>: '${v: -14}'"; done
bad --saida "$SRV/saida/$S"; assert_nao_contem "$RUN_OUT" "$S" "saida: valor nao ecoado"
ENT bash "$CP/install.sh" entradas "${BASE[@]}" --repo /tmp; assert_rc 2 "repo que nao e o clone do instalador"
ENT bash "$CP/install.sh" entradas "${BASE[@]}" --repo "$CP"; assert_rc 0 "repo = o proprio clone e aceito"
ENT bash "$CP/install.sh" entradas "${BASE[@]}" --trust-env "$TMPT/outro.env"; assert_rc 0 "trust-env diferente SO com o gancho de teste (aqui: INSTALADOR_TESTE=1)"
run env "INSTALADOR_PREFIXO_SRV=$SRV" "INSTALADOR_PREFIXO_ETC=$ETC" bash "$CP/install.sh" entradas "${BASE[@]}" --trust-env "$TMPT/outro.env"
assert_rc 2 "sem INSTALADOR_TESTE: trust-env diferente do padrao recusa"
# sem nenhum gancho e com TUDO o mais valido (saida sob o servidor real), so a ancora diferente do padrao recusa (isola a guarda)
run env -u INSTALADOR_TESTE -u INSTALADOR_PREFIXO_SRV -u INSTALADOR_PREFIXO_ETC bash "$CP/install.sh" entradas --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida /srv/ciocircle/saida/nova --trust-env "$TMPT/outro.env"
assert_rc 2 "producao: trust-env diferente do padrao recusa"; assert_contem "$RUN_OUT" 'ancora padrao' "producao: a mensagem e a da ancora padrao (a guarda, nao outra regra)"
run env -u INSTALADOR_TESTE -u INSTALADOR_PREFIXO_SRV -u INSTALADOR_PREFIXO_ETC bash "$CP/install.sh" entradas --tag v1.0.0 --perfil hml --namespace exemplo-ns --conta conta-maquina --saida /srv/ciocircle/saida/nova
assert_rc 0 "controle: sem --trust-env a mesma entrada de producao passa"
run env "INSTALADOR_PREFIXO_SRV=$SRV" bash "$CP/install.sh" entradas "${BASE[@]}"
assert_rc 2 "sem INSTALADOR_TESTE o prefixo de teste nao vale (o servidor real e /srv/ciocircle)"
run env INSTALADOR_TESTE=1 bash "$CP/install.sh" entradas "${BASE[@]}" --tag; assert_rc 2 "opcao sem valor"
run env INSTALADOR_TESTE=1 bash "$CP/install.sh" entradas --nada x; assert_rc 2 "opcao desconhecida"
run env INSTALADOR_TESTE=1 bash "$CP/install.sh" entradas; assert_rc 2 "sem opcoes recusa"

# uso: os subcomandos novos aparecem; os testes antigos dependem de 'bash install.sh verificar' e do rc 2 de subcomando desconhecido (continuam)
run bash "$CP/install.sh" ajuda; assert_rc 0 "ajuda"
assert_contem "$RUN_OUT" 'bash install.sh entradas' "ajuda cita entradas"; assert_contem "$RUN_OUT" 'bash install.sh janela' "ajuda cita janela"
assert_contem "$RUN_OUT" 'bash install.sh verificar' "ajuda segue citando verificar"
assert_nao_contem "$RUN_OUT" INSTALADOR_ "ajuda nao cita variavel de teste"; assert_nao_contem "$RUN_OUT" INSTALADOR_TOKEN_ARQ "ajuda nao cita o gancho do token"
run bash "$CP/install.sh" instalar; assert_rc 2 "subcomando desconhecido segue recusando (install_test.sh l.28)"
assert_eq 0 "$(grep -rc 'INSTALADOR_TOKEN_ARQ' "$CP/README.md" "$CP/releases/README.md" | awk -F: '{s+=$2} END {print s}')" "README nao documenta o gancho do token"
resumo
