#!/usr/bin/env bash
# fatia E2: varreduras ESTATICAS do preparar (o que ele chama, quem escreve, README = bloco impresso, --gravar-trust fora). Sem executar o preparar.
set -uo pipefail
# shellcheck source=test/helpers.sh
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
cd "$RAIZ" || exit 1
sem_comentario() { grep -Ev '^[[:space:]]*#' | sed "/<<'BLOCO'/,/^BLOCO\$/d; s/'[^']*'//g; s/\"[^\"]*\"//g"; }
# ---- bloco impresso == bloco do README (L-E2Q-4) ----
BLOCO_COD="$(sed -n "/<<'BLOCO'/,/^BLOCO\$/p" lib/preparar.sh | sed '1d;$d')"
BLOCO_DOC="$(awk '/^```$/ {d=!d; next} d' README.md | sed -n '/^PROXIMOS PASSOS/,/^AVISO/p')"
assert_eq 10 "$(wc -l <<<"$BLOCO_COD" | tr -d ' ')" "o bloco do codigo tem 10 linhas (cabecalho, 8 passos, aviso)"
assert_eq "$BLOCO_COD" "$BLOCO_DOC" "o bloco do README e IGUAL ao que o preparar imprime"
assert_contem "$(cat README.md)" 'env -i /bin/bash -p /root/ciocircle-installer/install.sh preparar' "README: como rodar (caminho absoluto, env -i, bash -p)"
assert_contem "$(cat README.md)" 'checkout --detach' "README: passo 0 manual (checkout --detach do hash do PO)"
assert_contem "$(cat README.md)" 'status --porcelain --ignored --untracked-files=all' "README: passo 0 confere arvore limpa"
assert_contem "$(cat README.md)" 'nunca executa codigo' "README: C-1 (o root nunca executa o clone do usuario)"
assert_contem "$(cat README.md)" 'ciocircle_prod' "README: requisito da fase G (bancos e volumes)"
assert_contem "$(cat README.md)" 'a confirmar' "README: URL do repositorio marcada a confirmar"
assert_nao_contem "$(cat README.md)" 'provisorio ate a fatia E2' "L-V3-3: o passo manual provisorio saiu do README"
for passo in 'checkout --detach' 'rev-parse HEAD' 'git clone' 'fetch --tags' 'install.sh preflight' 'install -d -m 0700 /srv/ciocircle/saida' 'install.sh verificar' 'install.sh segredos'; do assert_contem "$BLOCO_COD" "$passo" "bloco: $passo"; done
assert_eq 0 "$(grep -c -- '--gravar-trust' README.md install.sh bin/* lib/*.sh | awk -F: '{s+=$2} END {print s+0}')" "a opcao --gravar-trust nao existe em README, install.sh, bin, lib"
# ---- o preparar nao chama git/docker/cosign/ssh-keygen/rede (arvore de chamadas: preparar.sh, ancora.sh e o ramo do install.sh) ----
PROIBIDOS='(^|[;&|(`{!]|\$\(|then|do|else)[[:space:]]*(git|docker|cosign|ssh-keygen|ssh|scp|curl|wget|nc|ncat|socat|openssl|gpg|apt|apt-get|systemctl|usermod|userdel|groupmod|groupadd|groupdel|sudo|su)([[:space:]]|$)'
for f in lib/preparar.sh lib/ancora.sh; do
  assert_eq 0 "$(sem_comentario <"$f" | grep -Ec "$PROIBIDOS")" "$f: nenhuma ferramenta de git/docker/cosign/ssh/rede nem usermod/userdel (so useradd/install/stat/getent)"
done
assert_eq 0 "$(sed -n '/^if \[\[ ${1-} == preparar \]\]; then/,/^fi$/p' install.sh | sem_comentario | grep -Ec "$PROIBIDOS")" "ramo preparar do install.sh: nenhuma ferramenta proibida"
# controles positivos do varredor
assert_eq 1 "$(printf 'git clone x\n' | grep -Ec "$PROIBIDOS")" "controle: git e pego"; assert_eq 1 "$(printf 'x; docker ps\n' | grep -Ec "$PROIBIDOS")" "controle: docker apos ; e pego"
assert_eq 1 "$(printf 'x && usermod -aG docker y\n' | grep -Ec "$PROIBIDOS")" "controle: usermod e pego"; assert_eq 0 "$(printf '[[ $g != docker ]]\n' | grep -Ec "$PROIBIDOS")" "sem falso positivo: docker como palavra"
assert_eq 1 "$(printf 'ssh-keygen -Y x\n' | grep -Ec "$PROIBIDOS")" "controle: ssh-keygen e pego"; assert_eq 0 "$(printf 'trust_gravar x\n' | grep -Ec "$PROIBIDOS")" "controle: sem falso positivo"
# ---- quem escreve (R-3): em ancora.sh as primitivas de escrita so existem dentro de trust_gravar; em preparar.sh so em prep_criar ----
ESC='(>[^&>|]|>>|[[:space:]]mv[[:space:]]|[[:space:]]install[[:space:]]|useradd|mkdir|touch|[[:space:]]tee[[:space:]]|chmod|chown)'
fora_de() { # ARQUIVO FUNCAO : linhas de escrita fora da funcao
  local arq=$1 fn=$2; awk -v fn="$fn" '$0 ~ "^"fn"\\(\\) \\{" {d=1} !d {print} d && /^}/ {d=0}' "$arq" | sem_comentario | grep -Ev '>&[0-9-]|[0-9]>&|>/dev/null|<<|2>&1|>&2|^[[:space:]]*exec [0-9]>>' | grep -Ec "$ESC"
}
assert_eq 0 "$(fora_de lib/ancora.sh trust_gravar)" "ancora.sh: nenhuma escrita fora de trust_gravar (abrir_entrada usa exec 8>> do terminal, descartado acima)"
AM="$TMPT/amostra.sh"; printf 'outra() {
  echo x >/tmp/f
}
trust_gravar() {
  echo y >/tmp/g
}
' >"$AM"
assert_eq 1 "$(fora_de "$AM" trust_gravar)" "controle: a escrita FORA da funcao e pega e a de dentro nao"
assert_eq 1 "$(declare -f >/dev/null; sed -n '/^trust_gravar() {/,/^}/p' lib/ancora.sh | grep -Ec 'mv -T -n --')" "trust_gravar grava por mv -T -n -- de temporario (atomico, sem sobrescrever)"
assert_eq 1 "$(grep -c 'useradd' lib/preparar.sh | tr -d ' ' | awk '{print ($1>=1)?1:0}')" "preparar.sh chama useradd"
assert_eq 0 "$(fora_de lib/preparar.sh prep_criar | grep -Ec 'useradd|install -d' )" "preparar.sh: useradd e install -d so em prep_criar"
assert_eq 1 "$(sed -n '/^prep_criar() {/,/^}/p' lib/preparar.sh | grep -Ec 'useradd')" "prep_criar chama useradd uma vez"
assert_eq 0 "$(sed -n '/^prep_criar() {/,/^}/p' lib/preparar.sh | grep -Ec 'usermod|userdel')" "prep_criar nao altera usuario existente"
# o verificar NAO escreve a ancora (L-12 D-2 do plano E): trust_gravar so e chamada no preparar e nos testes
assert_eq 0 "$(grep -rn 'trust_gravar' lib/verify.sh bin install.sh | grep -Ec '[^_]trust_gravar [^(]')" "ninguem alem de preparar.sh chama trust_gravar (verify.sh, bin, install.sh)"
assert_eq 1 "$(grep -n 'trust_gravar "' lib/preparar.sh | wc -l | tr -d ' ')" "preparar.sh chama trust_gravar uma vez"
# ---- M-E2P-1 / L-E2P-1 / L-E2P-2: ordem da conferencia previa, builtin exit, EUID e mv -T -n ----
RAMO_INST="$(sed -n '/^if \[\[ ${1-} == preparar \]\]; then/,/^fi$/p' install.sh)"
L_CONF="$(grep -n 'preparar_confere_clone "\$AQUI"' <<<"$RAMO_INST" | head -1 | cut -d: -f1)"; L_SRC="$(grep -n 'source "\$PREPARAR_RAIZ/lib/preparar.sh"' <<<"$RAMO_INST" | head -1 | cut -d: -f1)"
assert_eq 1 "$([[ -n $L_CONF && -n $L_SRC && $L_CONF -lt $L_SRC ]] && echo 1 || echo 0)" "M-E2P-1: a conferencia previa vem ANTES do source de preparar.sh no ramo"
assert_eq 0 "$(grep -c 'AQUI/lib' <<<"$RAMO_INST" | tr -d ' ')" "S-E2P-5: nada do ramo preparar carrega lib/ pelo AQUI (nao resolvido)"
assert_eq 1 "$(grep -c 'servidor_preparar "\$PREPARAR_RAIZ"' <<<"$RAMO_INST" | tr -d ' ')" "S-E2P-5: servidor_preparar recebe o caminho resolvido"
assert_eq 0 "$(grep -Pc '(?<!builtin )\bexit\b' <<<"$RAMO_INST" | tr -d ' ')" "L-E2P-1: todo exit do ramo preparar e builtin exit"
FUNC_CONF="$(sed -n '/^preparar_confere_clone() {/,/^}/p' install.sh | grep -Ev '^[[:space:]]*#')"
assert_eq 1 "$([[ -n $FUNC_CONF ]] && echo 1 || echo 0)" "a funcao previa existe"
assert_eq 0 "$(sed "s/'[^']*'//g; s/\"[^\"]*\"//g" <<<"$FUNC_CONF" | grep -Ec '(^|[;&|(`{!]|\$\(|then|do|else)[[:space:]]*(realpath|readlink|id|dirname|basename|cat|grep|sed|awk|sort|env|git|docker|date|mktemp|ls|cp|mv|rm|install)([[:space:]]|$)')" "funcao previa: nenhum externo alem do /usr/bin/stat absoluto"
assert_eq 1 "$(grep -c '/usr/bin/stat -c' <<<"$FUNC_CONF" | awk '{print ($1>=2)?1:0}')" "funcao previa: usa /usr/bin/stat absoluto (arquivos e pastas)"
assert_eq 0 "$(grep -Ec '\$\(id|`id' lib/ancora.sh)" "L-E2P-2: ancora.sh nao usa id -u"
assert_contem "$(sed -n '/^trust_gravar() {/,/^}/p' lib/ancora.sh)" '"$EUID"' "L-E2P-2: trust_gravar compara o EUID do bash"
assert_contem "$(sed -n '/^trust_gravar() {/,/^}/p' lib/ancora.sh)" 'mv -T -n' "L-E2P-2: mv -T -n (nunca sobrescreve)"
# ---- S-E2P-3 / P27: SEG_PRESERVADOS e zerado a cada execucao: e a 1a instrucao (depois dos local) de seg_limpar_execucao ----
primeira_instrucao() { sed -n '/^seg_limpar_execucao() {/,/^}/p' "$1" | sed '1d' | grep -Ev '^[[:space:]]*(#|local )' | grep -Ev '^[[:space:]]*$' | head -1 | sed 's/^[[:space:]]*//'; }
assert_eq 'SEG_PRESERVADOS=()' "$(primeira_instrucao lib/segredos.sh)" "P27: a 1a instrucao de seg_limpar_execucao zera SEG_PRESERVADOS (nao acumula entre execucoes)"
printf 'seg_limpar_execucao() {\n  local p a\n  for a in x; do :; done\n}\n' >"$TMPT/sem-zerar.sh"
assert_eq 'for a in x; do :; done' "$(primeira_instrucao "$TMPT/sem-zerar.sh")" "controle: sem o zeramento a 1a instrucao e outra (a varredura distingue)"
# ---- L-E2P-5: ensaio com root real como pre-requisito ESCRITO no README ----
assert_contem "$(cat README.md)" 'maquina descartavel' "L-E2P-5: README exige o ensaio com root real em maquina descartavel antes de producao"
# ---- uso/ajuda mencionam o preparar ----
run bash install.sh ajuda; assert_contem "$RUN_OUT" 'preparar' "ajuda cita o preparar"; assert_contem "$RUN_OUT" 'env -i /bin/bash -p' "ajuda cita o modo de rodar"
assert_nao_contem "$RUN_OUT" INSTALADOR_TESTE "ajuda nao cita variavel de teste"
resumo
