# ciocircle-installer (verificacao de release)

Nucleo de verificacao do instalador. Por enquanto o `install.sh` so tem o subcomando `verificar`; preflight, segredos, login, pull, render e subida vem em fatias proprias.

## Como usar
Clone o repositorio NA TAG de release (`git fetch --tags` antes), leia o `install.sh` e rode a partir do clone:

    bash install.sh verificar --tag vN.N.N --perfil hml --namespace NS --docker-config DIR --saida DIR

Nao use `sh` nem pipe: o script recusa os dois, e nao ha caminho de instalacao por download direto para o shell. `--perfil` aceita so `hml` ou `prod`;
`--saida` e um diretorio NOVO (0700); `--docker-config` e um diretorio 0700 do usuario com a credencial de LEITURA (`config.json`), apagado por quem o criou.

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
- O conteiner do cosign roda com `--read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64` e `--context default`, com TODA variavel `DOCKER_*` do ambiente removida (flags a mais que as dos workflows, so de endurecimento).
- `releases/revogados.txt` e OBRIGATORIO em toda tag e uma linha invalida recusa a verificacao (nunca lista truncada).

## Arquivo de confianca (`trust.env`)
O padrao e `/etc/ciocircle/trust.env`, fora do clone. Se voce passar outro `--trust-env`, o `install.sh` mostra um bloco ATENCAO no inicio e no fim: a ancora
de confianca deixa de ser a do servidor, e so deve ser usada se o PO mandou. Na primeira instalacao (ou se a chave mudar) a confirmacao e DIGITADA num
terminal real: o valor completo vem do canal do PO, e o instalador nunca o mostra na tela.

## Frescor (limite conhecido)
O instalador so conhece as tags que ESTAO no clone. Rode `git fetch --tags` antes; um clone raso (`--depth`) nao vale. Uma tag mais nova que fique escondida
do clone NAO revoga nada: a uniao de revogados usa a maior tag que o clone enxerga. Quando uma tag e ignorada por nao verificar, o `install.sh` repete o aviso
`TAG-IGNORADA` em destaque no FIM, com o nome (so depois de validado), uma vez por tag.

## Para revogar uma release publicada
Publique uma tag nova com `releases/revogados.txt` atualizado (ver `releases/README.md`).
