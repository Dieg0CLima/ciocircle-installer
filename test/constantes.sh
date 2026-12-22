# shellcheck shell=bash
# UM unico lugar para as constantes de sha256 (valores FIXOS; nunca comparar contra arquivo de outro repositorio).
# shellcheck disable=SC2034
ALLOWED_SIGNERS_SHA256=8a6b9aad29c95493123ba96fd7f1f028a1ec2406fb38870e5b4df2795babb5e5
COSIGN_PUB_SHA256=ecf6f4bfbd197fa5bc740522c7e033623f5912935aabcacfd63554a419d0cf05
TLDS_SHA256=4bb2320d2bda0815aa49194cfc75f0a606494f2515ebcc8e0d085a40e1a6426f
# Chaves REVOGADAS: so aparecem em testes NEGATIVOS (o mutante que as copia para trust/ tem de reprovar).
ALLOWED_SIGNERS_REVOGADO_SHA256=033355596140accaabad4ba2109ac21897690cd7997011ec8a1e693c4926ef50
COSIGN_PUB_REVOGADA_SHA256=ace024d0620c705d86f00780098a8a5df18d4d82e4e08a49f8114beea1b7d63e
# Origem das fixtures de paridade (workflows de release; N-1): se o workflow mudar, a paridade falha e a T-9 reconfere.
ORIGEM_API=b311e0e
ORIGEM_WEB=fbff65b6c0fb
