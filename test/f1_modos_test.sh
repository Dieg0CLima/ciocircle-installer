#!/usr/bin/env bash
# F1: modos dos arquivos NOVOS (Balanca C-F1-6, Vigia L-F1-3): scripts de teste e TODO o test/stubs-f/ executaveis; bibliotecas lib/entradas.sh e
# lib/janela.sh NAO executaveis; a lista dos arquivos novos da F1 existe inteira. (Nao edita patch_modos_test.sh.)
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
for f in test/entradas_test.sh test/janela_test.sh test/janela_sinais_test.sh test/janela_remocao_test.sh test/f1_modos_test.sh test/mutantes_f1_test.sh test/stubs-f/docker test/stubs-f/docker-credential-fake; do
  assert_eq 1 "$([[ -f $f && ! -L $f && -x $f ]] && echo 1 || echo 0)" "$f existe e e executavel"
done
n=0; for f in test/stubs-f/*; do n=$((n + 1)); assert_eq 1 "$([[ -x $f ]] && echo 1 || echo 0)" "$f executavel"; done
assert_eq 2 "$n" "test/stubs-f tem exatamente os 2 stubs"
for f in lib/entradas.sh lib/janela.sh test/helpers_f.sh; do assert_eq 1 "$([[ -f $f && ! -x $f ]] && echo 1 || echo 0)" "$f existe e NAO e executavel (biblioteca)"; done
# se o repositorio e um checkout git, o indice tambem diz 100755 para os arquivos novos que ja foram adicionados
if iso git -C "$RAIZ" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  while read -r modo _ _ nome; do
    case $nome in test/stubs-f/*|test/entradas_test.sh|test/janela_*_test.sh|test/f1_modos_test.sh|test/mutantes_f1_test.sh) assert_eq 100755 "$modo" "$nome: 100755 no indice" ;; esac
  done < <(iso git -C "$RAIZ" ls-files -s)
fi
for f in test/entradas_test.sh test/janela_test.sh test/janela_sinais_test.sh test/janela_remocao_test.sh test/f1_modos_test.sh test/mutantes_f1_test.sh; do
  assert_eq 1 "$([[ $(wc -l <"$f") -le 300 ]] && echo 1 || echo 0)" "$f dentro de 300 linhas"
done
resumo
