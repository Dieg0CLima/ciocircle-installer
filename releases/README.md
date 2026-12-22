# releases/

Cada release `vN.N.N` traz aqui `releases/<tag>.digests` (as 5 chaves que o CI imprime no resumo:
`API_SHA`, `API_DIGEST`, `WEB_SHA`, `WEB_DIGEST`, `WEB_HML_DIGEST`) e, opcionalmente, atualiza `revogados.txt`.

- `revogados.txt`: um digest `sha256:<64 hex>` por linha, comparacao de linha EXATA; `#` inicia comentario. Nasce vazio.
- O instalador le `.digests` e `revogados.txt` DO OBJETO DA TAG assinada, nunca da arvore de trabalho.
- Revogacao efetiva = revogados da tag pedida UNIDOS aos da MAIOR tag real que passa na verificacao completa.
- Para revogar uma release ja publicada: publique uma tag NOVA com o `revogados.txt` atualizado.
- Tags `v0.0.0-ensaio.N` sao ensaio do pipeline e nunca sao instalaveis, mesmo fora desta lista.
