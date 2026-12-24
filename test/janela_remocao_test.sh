#!/usr/bin/env bash
# F1, janela_remover_dir (B-FV-3 + C-F1-3 da Vigia): so config.json e o proprio diretorio da janela saem; qualquer outra variavel/caminho NAO apaga nada
# (hash da arvore de controle igual antes e depois); arquivo extra: so a credencial e apagada e o rmdir FALHA com ERRO ALTO.
set -uo pipefail
# shellcheck source=test/helpers_f.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers_f.sh"
f1_monta
BASE="$SRV/home/.docker"; ARV="$TMPT/arvore-controle"
mkdir -p "$ARV/a/b" "$ARV/home"; : >"$ARV/a/b/arquivo"; : >"$ARV/home/seu"; : >"$SRV/saida/dado"
hash_arv() { find "$ARV" "$SRV" -path "$BASE/janela.*" -prune -o -print0 | sort -z | xargs -0 stat -c '%n %F %s' | sha256sum | cut -c1-16; }
# rm_com VAR_JAN_DIR : roda janela_remover_dir (no shell do harness) com JAN_DIR/JAN_BASE dados; imprime rc e a mensagem
rm_com() { run env "HOME=$ARV/home" bash -c 'source "$1/lib/verify.sh"; source "$1/lib/janela.sh"; JAN_BASE=$2; JAN_DIR=$3; janela_remover_dir; echo "RC=$?"' _ "$CP" "$BASE" "$1"; }
novo() { mktemp -d "$BASE/janela.XXXXXX"; }
ANTES="$(hash_arv)"

# casos que NAO podem apagar nada (o diretorio de controle e o servidor ficam iguais)
cd "$ARV"
prep() { mkdir -p "$TMPT/janela.WRONG1" "$BASE/janela.ABC123" "$BASE/outra.ABC123" "$BASE/janela.curto" "$BASE/janela.ABC1234"; }
prep
for v in "." "/" "$ARV/home" "$HOME" "$BASE/.." "$BASE/janela.ABC123/../.." "$BASE//janela.ABC123" "$BASE/janela.ABC123/" "$SRV/home" "$SRV" "$ARV/a" "$BASE/outra.ABC123" "$BASE/janela.curto" "$BASE/janela.ABC1234" "$TMPT/janela.WRONG1"; do
  rm_com "$v"; assert_contem "$RUN_OUT" 'RC=1' "recusa (existe, mas nao e o diretorio da janela): '${v: -22}'"
  assert_eq 1 "$([[ -d $ARV/a/b && -e $ARV/home/seu && -e $SRV/saida/dado && -d $SRV/home && -d $BASE && -d $BASE/outra.ABC123 && -d $BASE/janela.curto && -d $BASE/janela.ABC1234 && -d $TMPT/janela.WRONG1 ]] && echo 1 || echo 0)" "'${v: -22}': nada fora da janela foi apagado"
done
for v in "relativo" "-rf" "$BASE/x/janela.ABC123" "$TMPT/janela.ABC123"; do
  rm_com "$v"; assert_contem "$RUN_OUT" 'RC=0' "caminho inexistente: nada a apagar: '${v: -22}'"
  assert_eq 1 "$([[ -d $ARV/a/b && -e $SRV/saida/dado && -d $BASE ]] && echo 1 || echo 0)" "'${v: -22}': nada apagado"
done
rmdir "$BASE/janela.ABC123" "$BASE/outra.ABC123" "$BASE/janela.curto" "$BASE/janela.ABC1234"
rm_com ""; assert_contem "$RUN_OUT" 'RC=0' "variavel vazia: nada a fazer (nunca apaga)"; assert_eq "$ANTES" "$(hash_arv)" "variavel vazia: a arvore de controle nao mudou"
assert_eq "$ANTES" "$(hash_arv)" "apos todos os casos recusados: arvore de controle igual"
# link para diretorio com nome valido: recusa e nao apaga o alvo
mkdir "$TMPT/alvo"; : >"$TMPT/alvo/config.json"; ln -s "$TMPT/alvo" "$BASE/janela.LINK12"
rm_com "$BASE/janela.LINK12"; assert_contem "$RUN_OUT" 'RC=1' "link recusado"; assert_arquivo "$TMPT/alvo/config.json" "o alvo do link NAO foi tocado"; rm -f "$BASE/janela.LINK12"
# o caso certo: so config.json
D="$(novo)"; printf '{"auths":{}}\n' >"$D/config.json"; rm_com "$D"; assert_contem "$RUN_OUT" 'RC=0' "config.json so: remove"; assert_sem_arquivo "$D" "diretorio da janela removido"
assert_eq "$ANTES" "$(hash_arv)" "e o resto da arvore ficou igual"
D="$(novo)"; rm_com "$D"; assert_contem "$RUN_OUT" 'RC=0' "diretorio vazio (login que nao chegou a gravar): remove"; assert_sem_arquivo "$D" "removido"
# arquivo extra (C-F1-3): a credencial sai, o diretorio fica, ERRO ALTO; o arquivo extra NAO e apagado
D="$(novo)"; printf 'x\n' >"$D/config.json"; : >"$D/extra.txt"; rm_com "$D"; assert_contem "$RUN_OUT" 'RC=1' "arquivo extra: falha"; assert_contem "$RUN_OUT" 'ERRO ALTO' "mensagem alta"
assert_sem_arquivo "$D/config.json" "a credencial foi apagada mesmo assim"; assert_arquivo "$D/extra.txt" "o arquivo extra NAO e apagado (nada de rm -r)"; assert_contem "$RUN_OUT" 'REVOGUE' "manda revogar"
rm -f "$D/extra.txt"; rmdir "$D"
# subdiretorio dentro: idem
D="$(novo)"; mkdir "$D/sub"; : >"$D/sub/f"; rm_com "$D"; assert_contem "$RUN_OUT" 'RC=1' "subdiretorio dentro: falha"; assert_arquivo "$D/sub/f" "conteudo do subdiretorio intacto"; rm -rf "$D"
# config.json como link: remove so o link
D="$(novo)"; : >"$TMPT/alvo/outro"; ln -s "$TMPT/alvo/outro" "$D/config.json"; rm_com "$D"; assert_contem "$RUN_OUT" 'RC=0' "config.json link: removido so o link"; assert_arquivo "$TMPT/alvo/outro" "o alvo do link ficou"
assert_eq 0 "$(grep -c 'rm -r\|rm -rf\|rm -fr' "$CP/lib/janela.sh")" "a janela nao tem rm recursivo (C-F1-3)"
resumo
