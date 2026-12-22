# ciocircle-installer (verificacao de release, preflight e segredos)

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
- `--saida` deve ser um diretorio NOVO (0700): `verificado.env` ou residuo anterior recusam, nunca sao sobrescritos. O `verificar` NUNCA grava nem persiste a ancora (`trust.env`; cada rodada sem ela digita os valores de novo, ate o root rodar o `preparar`): `--gravar-trust` e erro orientador (rc 2, sem tocar em arquivo). Quem a grava e o root, com os valores do PO.
- O conteiner do cosign roda com `--read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64` e `--context default`, com TODA variavel `DOCKER_*` do ambiente removida (flags a mais que as dos workflows, so de endurecimento).
- `releases/revogados.txt` e OBRIGATORIO em toda tag e uma linha invalida recusa a verificacao (nunca lista truncada).

## Arquivo de confianca (`trust.env`)
O padrao e `/etc/ciocircle/trust.env`, fora do clone. Se voce passar outro `--trust-env`, o `install.sh` mostra um bloco ATENCAO no inicio e no fim: a ancora
de confianca deixa de ser a do servidor, e so deve ser usada se o PO mandou. Na primeira instalacao (ou se a chave mudar) a confirmacao e DIGITADA num
terminal real: o valor completo vem do canal do PO, e o instalador nunca o mostra na tela.

## Servidor: preflight e segredos (fatia E)
Quem executa e o **usuario de servico da aplicacao** (padrao `ciocircle`, `--usuario-app`): o dono dos segredos e quem executa o instalador, nunca outro usuario e nunca root (`sudo -u ciocircle -- bash install.sh ...` serve). O instalador **nao cria usuario**: crie antes (`useradd`) e coloque-o no grupo `docker`.
**`ciocircle` no grupo `docker` equivale a root (e inerente ao Docker); o modo 0600 protege os segredos dos OUTROS usuarios do servidor.** O preflight avisa se houver OUTRO membro no grupo `docker`.
1. Como root, UMA vez (o instalador so mostra os comandos, nunca os executa; sao DOIS, cada um com dono e modo proprios): `install -d -m 0755 -o root -g root /etc/ciocircle` e `install -d -m 0700 -o ciocircle -g ciocircle /etc/ciocircle/secrets`. O `/etc/ciocircle` fica de root (e onde mora a ancora `trust.env`, root 0644, que o usuario da aplicacao nao pode apagar).
2. **Ancora (provisorio ate a fatia E2, `install.sh preparar`):** o `verificar` nunca grava a ancora. O root a cria A MAO, SO se o arquivo NAO existir (se existir, nunca sobrescreva: troca de chave e decisao do PO), com os valores que o PO mandou: `printf 'TRUST_SIGNER_FP=%s\nTRUST_COSIGN_PUB_SHA256=%s\n' '<fingerprint do PO>' '<sha256 do cosign.pub do PO>' | install -m 0644 -o root -g root /dev/stdin /etc/ciocircle/trust.env`. Sem ela, o `verificar` pede a confirmacao DIGITADA dos mesmos valores, compara, segue se bater, e avisa no fim que a ancora nao esta guardada.
3. `bash install.sh preflight [--perfil hml|prod]` (como `ciocircle`; o perfil e uma lista fechada, padrao `hml`; dele sai SO o nome do banco: `hml` = `ciocircle_hml`, `prod` = `ciocircle_prod`, sem opcao para outro nome): SO leitura (usuario, sistema, ferramentas procuradas em `/usr/sbin:/usr/bin:/sbin:/bin`, portas, diretorio, estado dos arquivos); nao fala com o daemon do docker.
4. `bash install.sh segredos [--perfil hml|prod]` (como `ciocircle`; use o MESMO perfil sempre: um conjunto gerado para outro perfil nao confere e e recusado como mistura): gera o conjunto `api.env`, `db.env`, `garage.env` e `web.env` (tudo ausente = gera; tudo completo = confere sem imprimir; mistura = recusa sem tocar). Nunca sobrescreve e nunca regenera. Ctrl-C, TERM ou HUP no meio removem so os temporarios e os arquivos criados NESTA execucao.
5. O que o OPERADOR escreve (com editor de texto, nunca por argumento de linha de comando): as chaves de storage, e-mails, dominios e, no envio real, o bloco `MAIL_REAL_*`; o `segredos` lista as pendentes (AVISO). Com `MAIL_REAL_DELIVERY` presente (mesmo vazia = ligada para a API) o instalador confere o que a API exige no boot: `MAIL_REAL_DELIVERY=homologacao`, `HUB_AMBIENTE=homologacao`, host da lista do ZeptoMail, porta 587/465 (ou vazia), usuario, senha com ao menos 16 caracteres, FROM e 1 a 10 destinatarios do dominio permitido (minusculas, sem repetidos), teto 1..200 (ou vazio), `APP_PUBLIC_URL` em https sem caminho, `INVITATION_RECIPIENT_DOMAINS` com ate 3 dominios, todos do dominio permitido (regra `invitation_domains_ok?` da API), e que `MAIL_SANDBOX_SMTP_HOST`, `MAIL_SANDBOX_SMTP_PORT`, `SMTP_USERNAME` e `SMTP_PASSWORD` estejam ausentes ou vazias. `TICKET_PREVIOUS_PUBLIC_KEYS` (rotacao) tem o formato `kid:base64,kid:base64`. Alfabeto do valor: letras, numeros e `+ / = . _ -` (a linha aceita ainda espaco, `:`, arroba, `,`, `<`, `>` para `Nome <endereco>` e as listas); aspas, `$`, `#`, `?`, `&`, barra invertida e espaco nas pontas sao recusados (o Compose os leria distorcidos); `~` e `%` do plano v2 foram tirados de proposito.
6. **Copie FORA do servidor (com o PO)** `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT`, `CPF_INDEX_KEY`, `INDICATION_HASH_KEY` e `COMMUNICATION_HASH_KEY`: a perda torna os dados pessoais cifrados ilegiveis (LGPD).
7. Rastro (`bash -x`, `SHELLOPTS=xtrace`, `BASH_XTRACEFD`) e RECUSADO: ele imprimiria valores de segredos. A variavel de teste do instalador, se estiver definida no ambiente, gera um bloco ATENCAO em `preflight`, `segredos` e `verificar`: com valor 1 os ganchos de teste RELAXAM a conferencia de dono, modo e diretorios pais.
**Adendo da fatia E v2 (diferencas para o plano v2 `418f2244` e para o patch v1 `5f585b57`):** (a) o varredor de escrita do preflight cobre `lib/preflight.sh` e `lib/segleitura.sh`; os validadores puros (regex com os sinais de menor, maior e arroba) ficam em `lib/segvalores.sh`; (b) `trust.env` e de root 0644 (decisao do Maestro, parecer da Vigia); (c) alfabeto do operador sem aspas (decisao do Maestro, P4); (d) o `verificar` NUNCA grava a ancora e `--gravar-trust` e erro orientador (decisao do Maestro: mudanca do comportamento publicado da D `7a21820`, sem tag nem instalacao; a opcao some na E2); `trust_gravar` fica na lib para o `preparar` da E2, coberto por teste direto; (e) tres comandos mostrados ao root viraram dois (B-E-1) e a coluna fonte (`arquivo:linha`) cita o commit `75b5ddd3dc9a` da API; (f) o nome do banco sai do `--perfil` (S-E-14: hml = `ciocircle_hml`, prod = `ciocircle_prod`, decisao do Maestro; constantes em `lib/segvalores.sh`); ainda abertos: pisos das chaves AWS/Garage a confirmar com o Garage real; `templates/*.env.example` chegam na fatia G (sem eles a checagem "valor igual ao exemplo" nao prova nada em producao); PATH fixo das ferramentas (docker em `/usr/local/bin` nao e achado: a mensagem diz onde procurou). **Excecoes L-12 em testes antigos da D (declaradas):** `test/helpers.sh` (a ancora de teste pertence a quem roda; `iso()` liga o gancho de teste: os testes que dependem da AUSENCIA dele o removem com `env -u`: `verify_slots_test.sh` (caso PRODUCAO), (o `install_test.sh` ja define a variavel por conta propria e NAO foi editado), e o teste (d) do `preflight_test.sh`), `test/higiene_test.sh` (listas EXATAS de linhas permitidas para o xtrace e para o sinal de arroba (6 linhas de `lib/segvalores.sh`, nao os 2 arquivos); `docker compose` em LISTA BRANCA: so `docker compose version`), `test/verify_tag_real_test.sh` (`tc` liga o gancho de teste), `test/verify_slots_test.sh`, `test/trust_guardado_test.sh` e `test/mutantes_test.sh` (migracao do `--gravar-trust`: `m66` sai; `m12`, `m13` e `m14` mudam SO o texto-alvo, mesma mutacao, porque o texto de `trust_conferir` mudou; total da D = 111), `test/patch_modos_test.sh` (42 arquivos), `test/run.sh` (inclui `mutantes_e_test.sh`) e `test/stubs/docker` (acrescimo: registra os descritores 8/9 herdados).

## Frescor (limite conhecido)
O instalador so conhece as tags que ESTAO no clone. Rode `git fetch --tags` antes; um clone raso (`--depth`) nao vale. Uma tag mais nova que fique escondida
do clone NAO revoga nada: a uniao de revogados usa a maior tag que o clone enxerga. Quando uma tag e ignorada por nao verificar, o `install.sh` repete o aviso
`TAG-IGNORADA` em destaque no FIM, com o nome (so depois de validado), uma vez por tag.

## Para revogar uma release publicada
Publique uma tag nova com `releases/revogados.txt` atualizado (ver `releases/README.md`).

## Adendo da fatia E v3 (diferencas para a v2 `f54cb49a`)
- **Perfil prod (Decisao 180, item 6: na producao o envio real continua DESLIGADO):** com `--perfil prod`, `MAIL_REAL_DELIVERY` presente (mesmo VAZIA) e `HUB_AMBIENTE=homologacao` no `api.env` sao INVALIDOS, no `segredos` e no `preflight` (a mensagem cita so o NOME da variavel). O perfil `hml` segue aceitando.
- **Mensagens do envio real:** a API e o juiz no boot; o instalador so antecipa. Uma credencial fora do alfabeto fechado do Compose nao e consertada: gere outra. `HUB_AMBIENTE` e exigida no `api.env` da hml com o envio real, mesmo o `.env.example` da API dizendo que o arquivo nao a define (alinhar la, fora desta fatia).
- **kid das chaves anteriores de ticket:** `TICKET_PREVIOUS_PUBLIC_KEYS` aceita o kid no formato da API (`[a-z0-9][a-z0-9-]{0,15}`).
- **Limpeza por sinal:** o arquivo e registrado para a limpeza ANTES do `mv`; destino que ja existia nunca entra na limpeza.
- **Contagem oficial dos mutantes:** `SO_ALVO` e `SO_MUTANTE` (modos de desenvolvimento) fazem a suite recusar a contagem.
- **REQUISITO ESCRITO para a fatia G (L-V2-1):** o Compose do servidor de producao deve CRIAR os bancos `ciocircle_prod` (e as filas/cache/cable com os sufixos que a API usa) com o dono `ciocircle`; esta fatia so valida os nomes nas URLs, nao cria banco algum.
