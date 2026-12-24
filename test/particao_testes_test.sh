#!/usr/bin/env bash
# Particao dos testes (L-12 do run.sh, forma B): todo test/*_test.sh roda em EXATAMENTE UM modo (normal ou --mutantes), a escolha olha so o NOME-BASE
# (nao o caminho), e a convencao de nome das suites de mutantes (mutantes*_test.sh) e travada. Usa o run.sh REAL numa copia com arquivos de mentira
# (nenhum teste verdadeiro roda) e planta falhas no run.sh copiado: cada uma tem de ser vista.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
shopt -u patsub_replacement 2>/dev/null || true

# monta DIR/test com o run.sh de RUNSH e um arquivo de mentira por NOME (cada um imprime "NOME: 1 asserções, 0 falhas")
monta() { # DIR RUNSH NOME...
  local dir=$1 runsh=$2 n
  shift 2
  mkdir -p "$dir/test"
  cp "$runsh" "$dir/test/run.sh"
  for n in "$@"; do printf '#!/usr/bin/env bash\nprintf "%%s: 1 asserções, 0 falhas\\n" "$(basename "$0")"\n' >"$dir/test/$n"; done
}
# selecionados DIR [--mutantes] : nomes (ordenados, uma linha) que o run.sh REAL do DIR executa
selecionados() {
  (cd "$1/test" && bash ./run.sh "${2-}" 2>&1 | sed -n 's/^\([a-z0-9_]*_test\.sh\): .*/\1/p' | sort | tr '\n' ' ' | sed 's/^/ /')
}
# parte DIR RUNSH NOME... : 0 se a particao esta certa (cada nome em exatamente um modo; so mutantes*_test.sh no modo --mutantes); 1 se nao
parte() {
  local dir=$1 runsh=$2 n a b esperado_m=''
  shift 2
  monta "$dir" "$runsh" "$@"
  a="$(selecionados "$dir")"; b="$(selecionados "$dir" --mutantes)"
  for n in "$@"; do [[ $n == mutantes*_test.sh ]] && esperado_m+="$n "; done
  esperado_m="$(printf '%s' "$esperado_m" | tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/^/ /')"
  [[ $b == "$esperado_m" ]] || return 1
  for n in "$@"; do
    [[ $a == *" $n "* && $b == *" $n "* ]] && return 1  # nos dois = sobreposicao
    [[ $a != *" $n "* && $b != *" $n "* ]] && return 1  # em nenhum = sobra
  done
  return 0
}
# convencao DIR : nomes que contem "mutant" e NAO casam mutantes*_test.sh (um mutante_f_test.sh no singular cairia na rodada normal)
convencao() { local f; for f in "$1"/*_test.sh; do f=${f##*/}; [[ $f == *mutant* && $f != mutantes*_test.sh ]] && printf '%s ' "$f"; done; }

REAL=$RAIZ/test/run.sh
FICT=(a_test.sh mutante_f_test.sh mutantes_test.sh mutantes_e_test.sh mutantes_e2_test.sh mutantes_f1_test.sh)
mapfile -t REAIS < <(cd "$RAIZ/test" && ls ./*_test.sh | sed 's#^\./##')

# ---- o run.sh real: particao certa com nomes fictícios, em diretorio comum e em diretorio de nome "mutantes-algo" (controle a) ----
PART=("${FICT[@]}" zmutantes_test.sh)  # zmutantes_test.sh: "mutantes" no MEIO do nome nao e suite (fica no modo normal)
parte "$TMPT/plano2" "$REAL" "${PART[@]}"; RC=$?; assert_eq 0 "$RC" "particao certa em diretorio comum"
parte "$TMPT/mutantes-algo" "$REAL" "${PART[@]}"; RC=$?; assert_eq 0 "$RC" "(a) particao certa MESMO em diretorio chamado mutantes-algo (o caminho nao conta)"
# controle positivo (c): mutantes_f1 entra em --mutantes e sai do normal; o singular fica no normal
monta "$TMPT/c" "$REAL" "${FICT[@]}"
assert_contem "$(selecionados "$TMPT/c" --mutantes)" ' mutantes_f1_test.sh ' "(c) mutantes_f1_test.sh entra em --mutantes"
assert_nao_contem "$(selecionados "$TMPT/c")" ' mutantes_f1_test.sh ' "(c) mutantes_f1_test.sh sai do modo normal"
assert_contem "$(selecionados "$TMPT/c")" ' mutante_f_test.sh ' "(b) o singular fica no normal (e a convencao o acusa abaixo)"
assert_nao_contem "$(selecionados "$TMPT/c" --mutantes)" ' mutante_f_test.sh ' "(b) o singular nao entra em --mutantes"

# ---- (b) convencao de nome: o repositorio real cumpre; um singular plantado e VISTO (controle positivo); um conforme passa (negativo) ----
assert_eq '' "$(convencao "$RAIZ/test")" "(b) nenhum arquivo do repositorio tem 'mutant' fora de mutantes*_test.sh"
assert_eq 'mutante_f_test.sh ' "$(convencao "$TMPT/c/test")" "(b) controle positivo: o singular plantado e acusado"
mkdir -p "$TMPT/ok/test"; : >"$TMPT/ok/test/mutantes_f1_test.sh"
assert_eq '' "$(convencao "$TMPT/ok/test")" "(b) controle negativo: nome conforme nao e acusado"

# ---- os arquivos REAIS de hoje: mesma selecao de antes (3 suites) + nenhum fora, e particao sem sobra nem sobreposicao ----
parte "$TMPT/real" "$REAL" "${REAIS[@]}"; RC=$?; assert_eq 0 "$RC" "(d) os ${#REAIS[@]} nomes reais: cada um em exatamente um modo"
B="$(selecionados "$TMPT/real" --mutantes)"
for n in mutantes_test.sh mutantes_e_test.sh mutantes_e2_test.sh; do assert_contem "$B" " $n " "as 3 suites de hoje seguem em --mutantes ($n)"; done
for n in higiene_test.sh install_test.sh preparar_test.sh particao_testes_test.sh; do assert_nao_contem "$B" " $n " "$n NAO e suite de mutantes"; done
assert_eq 1 "$([[ -x $RAIZ/test/particao_testes_test.sh ]] && echo 1 || echo 0)" "este teste e executavel (higiene_test exige -x em test/*_test.sh)"

# ---- mutantes do proprio run.sh (copia): cada um tem de deixar a particao ERRADA (o teste vermelho) ----
mut() { # ID ANTIGO NOVO : planta UMA falha em copia do run.sh e exige que a particao a veja
  local id=$1 c
  c="$(cat "$REAL"; printf x)"; c=${c%x}
  [[ $c == *"$2"* ]] || { falha "mutante $id sem alvo em run.sh"; return; }
  printf '%s' "${c//"$2"/"$3"}" >"$TMPT/run.$id"
  parte "$TMPT/m.$id/mutantes-algo" "$TMPT/run.$id" "${PART[@]}"; local rc=$?
  afirma; [[ $rc != 0 ]] || falha "SOBREVIVEU $id (a particao nao viu a falha)"
}
mut A_caminho_inteiro '${t##*/} == mutantes*_test.sh' '$t == */mutantes*_test.sh'
mut B_igual_vira_diferente_no_normal '[[ ${t##*/} != mutantes*_test.sh ]]' '[[ ${t##*/} == mutantes*_test.sh ]]'
mut C_apaga_ramo_mutantes '[[ ${t##*/} == mutantes*_test.sh ]] || continue; else' 'true; else'
mut D_lista_antiga_de_3_nomes '[[ ${t##*/} == mutantes*_test.sh ]] || continue' '[[ $t == */mutantes_test.sh || $t == */mutantes_e_test.sh || $t == */mutantes_e2_test.sh ]] || continue'
mut E_padrao_entre_aspas '[[ ${t##*/} == mutantes*_test.sh ]] || continue' '[[ ${t##*/} == "mutantes*_test.sh" ]] || continue'
mut F_normal_exclui_tudo '[[ ${t##*/} != mutantes*_test.sh ]] || continue; fi' 'false || continue; fi'
mut G_sem_o_asterisco_depois_de_mutantes '[[ ${t##*/} == mutantes*_test.sh ]] || continue' '[[ ${t##*/} == mutantes_test.sh ]] || continue'
# controle do proprio mutante: o run.sh sem mutacao passa (se isso falhasse, os mutantes acima seriam vermelhos por outro motivo)
parte "$TMPT/ctl/mutantes-algo" "$REAL" "${PART[@]}"; RC=$?; assert_eq 0 "$RC" "controle: o run.sh real, sem mutacao, passa no mesmo cenario dos mutantes"

resumo
