# ciocircle-installer (fatia C: verificacao)

Nucleo de verificacao do instalador. Esta fatia traz SO `verify`; `install.sh` e a fatia D.

## O que existe
- `bin/verificar-release`: verifica a tag assinada, le `.digests` e `revogados.txt` da tag, verifica cada imagem com cosign
  (conteiner por digest) e so no fim grava `verificado.env` (0600, atomico). Nao cria credencial, nao faz login nem pull.
- `bin/ultima-versao`: maior tag de release (ordem numerica). `--verificar` falha se a maior nao verifica; nunca volta em silencio.
- `lib/`: `input.sh` (validacao fechada de entradas), `verify.sh` (nucleo). `trust/`: chaves publicas; `tlds-reservados.txt`.
- `test/run.sh`: testes em bash puro, sem rede, sem docker real (stubs estritos).

## Cadeia de confianca
1. A tag e do repositorio do INSTALADOR, com o mesmo nome da tag do produto; anotada, assinada (SSH), cabecalho `tag <nome>` igual ao pedido.
2. A ancora de confianca fica FORA deste repositorio: `trust.env` (fingerprint da chave de tags e sha256 do `cosign.pub`) ou
   confirmacao DIGITADA do valor completo ("sim" nao vale). `trust/` neste repositorio publico NAO e a ancora.
3. Imagens verificadas por digest com anotacoes `ambiente`, `componente`, `tag` e `sha` (`API_SHA` nao e ancora de confianca).

## Notas honestas
- A regex do instalador e mais estrita que a `TAG_REGEX` dos workflows (sem zero a esquerda, ate 9 digitos por campo).
- A tag `v0.0.0` REAL e proibida pelo desenho; o instalador nao decide downgrade.
- Perfil `hml` le o slot web SO de `WEB_HML_DIGEST`; `WEB_DIGEST` nunca e verificado nem usado.
- `.gitleaks.toml` nao e usado (sentinela e varredura por grep nos testes). shellcheck NAO foi validado nesta maquina: e portao do 1o commit publico.
- Prova real de `verify_slot` contra a imagem `v0.0.0-ensaio.1` e item do roteiro (DOCKER_CONFIG de leitura, executado pelo Maestro/PO).

- `ultima-versao` sem `--verificar` apenas lista nomes de tags: uma tag hostil (nome valido, conteudo ruim) pode ser a "maior"; so `--verificar` (ou o `verificar-release`) da confianca. Use sempre a verificacao antes de agir.
- `--saida` deve ser um diretorio NOVO (0700): `verificado.env` ou residuo anterior recusam, nunca sao sobrescritos. `trust.env` so e gravado no FIM, apos tudo passar.
- `TRUST_ENTRADA` so existe para teste (`INSTALADOR_TESTE=1`); em producao a confirmacao vem do terminal. O conteiner do cosign roda com `--read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64` (flags a mais que as dos workflows, so de endurecimento).
- `releases/revogados.txt` e OBRIGATORIO em toda tag e uma linha invalida recusa a verificacao (nunca lista truncada).

## Para revogar uma release publicada
Publique uma tag nova com `releases/revogados.txt` atualizado (ver `releases/README.md`).
