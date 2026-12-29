#!/usr/bin/env bash
# O patch contra a arvore vazia preserva os modos: scripts 100755, bibliotecas/dados 100644 (provado com git apply em repo vazio).
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

gera_e_aplica() { # ORIGEM DESTINO_LS : patch da ORIGEM (indice temporario, arvore vazia) aplicado em repo vazio; ls-files -s em DESTINO_LS
  local src=$1 out=$2 w="$TMPT/w.$((++N))"
  mkdir -p "$w/dst"
  cp -a "$src" "$w/src"
  rm -rf -- "$w/src/.git"
  iso git -C "$w/src" init -q -b main
  iso git -C "$w/src" add -A
  iso git -C "$w/src" diff --cached --binary --no-color --no-ext-diff 4b825dc642cb6eb9a060e54bf8d69288fbee4904 >"$w/p.diff"
  iso git -C "$w/dst" init -q -b main
  iso git -C "$w/dst" apply --index "$w/p.diff" || return 1
  iso git -C "$w/dst" ls-files -s >"$out"
}
N=0
gera_e_aplica "$RAIZ" "$TMPT/ls.txt"; assert_eq 0 $? "patch aplica em repositorio vazio"
assert_eq 1 "$([[ -s $TMPT/ls.txt ]] && echo 1 || echo 0)" "ls-files -s nao vazio"
modo() { awk -v f="$2" '$4==f {print $1}' "$1"; }
for f in test/segredos_superadmin_test.sh test/render_test.sh test/certificado_test.sh test/mutantes_a2_test.sh test/mutantes_a2b_test.sh test/base_test.sh test/mutantes_base_test.sh test/preparar_trava_test.sh test/mutantes_preparar_trava_test.sh test/preparar_test.sh test/preparar_ambiente_test.sh test/preparar_estatico_test.sh test/mutantes_e2_test.sh test/ancora_nao_grava_test.sh test/mutantes_e_test.sh test/segredos_test.sh test/segredos_valores_test.sh test/preflight_test.sh test/trust_ancora_ld4_test.sh test/install_test.sh install.sh bin/verificar-release bin/ultima-versao test/run.sh test/stubs/docker test/stubs/cosign test/verify_slots_test.sh test/verify_tag_real_test.sh test/higiene_test.sh test/mutantes_test.sh test/patch_modos_test.sh test/install_test.sh; do
  assert_eq 100755 "$(modo "$TMPT/ls.txt" "$f")" "$f no patch: 100755"
done
for f in lib/render.sh lib/certificado.sh templates/nginx/hub.conf.template test/fixtures/superadmin-emails-casos.tsv lib/ancora.sh lib/base.sh lib/preparar.sh lib/preflight.sh lib/segleitura.sh lib/segredos.sh lib/segvalores.sh lib/common.sh lib/input.sh lib/verify.sh test/helpers.sh test/constantes.sh trust/allowed_signers trust/cosign.pub tlds-reservados.txt releases/revogados.txt README.md .gitignore; do
  assert_eq 100644 "$(modo "$TMPT/ls.txt" "$f")" "$f no patch: 100644"
done
assert_eq 78 "$(wc -l <"$TMPT/ls.txt" | tr -d " ")" "o patch leva os 78 arquivos (74 ate a A2 v1.7, + 4 da A2.2: lib/segaberto.sh, test/segaberto_test.sh, test/mutantes_a2c_test.sh e .gitleaksignore; antes: 65 ate a A1, + 9 da fatia A2: lib/render.sh, lib/certificado.sh, templates/nginx/hub.conf.template, test/fixtures/superadmin-emails-casos.tsv, test/segredos_superadmin_test.sh, test/render_test.sh, test/certificado_test.sh, test/mutantes_a2_test.sh e test/mutantes_a2b_test.sh; antes: 60 do v6, E2 e F1, ver abaixo; + 3 da fatia A1: lib/base.sh, test/base_test.sh e test/mutantes_base_test.sh; era: 49 da E2 e do v6 + 11 da F1: lib/entradas.sh, lib/janela.sh, test/helpers_f.sh, test/entradas_test.sh, test/janela_test.sh, test/janela_sinais_test.sh, test/janela_remocao_test.sh, test/f1_modos_test.sh, test/mutantes_f1_test.sh, test/stubs-f/docker, test/stubs-f/docker-credential-fake; nada removido; + 2 do CORR-ENS-1: test/preparar_trava_test.sh e test/mutantes_preparar_trava_test.sh)"
for f in test/segaberto_test.sh test/mutantes_a2c_test.sh; do assert_eq 100755 "$(modo "$TMPT/ls.txt" "$f")" "$f no patch: 100755"; done
for f in lib/segaberto.sh .gitleaksignore; do assert_eq 100644 "$(modo "$TMPT/ls.txt" "$f")" "$f no patch: 100644"; done

# CONTROLE: se um script perde o bit de execucao, o teste de modos ve 100644 (o teste nao e cego)
cp -a "$RAIZ" "$TMPT/ctl"; chmod -x "$TMPT/ctl/bin/verificar-release"
gera_e_aplica "$TMPT/ctl" "$TMPT/ls-ctl.txt"
assert_eq 100644 "$(modo "$TMPT/ls-ctl.txt" bin/verificar-release)" "controle: sem +x o patch registra 100644 (o teste de modos detectaria)"

resumo
