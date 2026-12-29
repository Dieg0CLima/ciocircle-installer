# shellcheck shell=bash
# RENDER dos templates por perfil (so texto; nunca le segredo). Linhas que comecam com '#HML ' existem SO no perfil hml: em hml o prefixo sai e a linha vale; em prod a linha e
# REMOVIDA; perfil desconhecido = recusa. Sem sed -i: awk le o template e o resultado vai para um temporario no mesmo diretorio e entra por mv (nunca arquivo parcial).
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# render_perfil PERFIL ENTRADA : escreve o resultado em stdout (sem tocar o disco)
render_perfil() {
  local perfil=${1-} entrada=${2-}
  [[ -f $entrada && ! -L $entrada ]] || { erro 'render: template ausente ou e link'; return 1; }
  case $perfil in
    hml) awk '/^[[:space:]]*#HML / { sub(/#HML /, ""); print; next } { print }' "$entrada" ;;
    prod) awk '/^[[:space:]]*#HML / { next } { print }' "$entrada" ;;
    *) erro 'render: perfil invalido (use hml ou prod)'; return 1 ;;
  esac
}

# render_gravar PERFIL ENTRADA DESTINO : renderiza para um temporario 0644 ao lado do destino e o move (atomico). Nao sobrescreve link.
render_gravar() {
  local perfil=${1-} entrada=${2-} dest=${3-} tmp
  [[ ! -L $dest ]] || { erro 'render: destino e link (recusado)'; return 1; }
  tmp="$(umask 022; mktemp "$(dirname -- "$dest")/.render.XXXXXX")" || { erro 'render: nao consegui criar o temporario'; return 1; }
  if ! render_perfil "$perfil" "$entrada" >"$tmp"; then rm -f -- "$tmp"; return 1; fi
  # shellcheck disable=SC2015  # a || cobre a falha de qualquer um dos dois
  chmod 644 "$tmp" && mv -T -- "$tmp" "$dest" || { rm -f -- "$tmp"; erro 'render: falhou ao gravar o destino'; return 1; }
}
