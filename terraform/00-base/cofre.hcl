# Configuração do OpenBao (servidor do cofre). Montada em /openbao/config pelo cofre.tf.
ui            = true
disable_mlock = true # container sem IPC_LOCK; em servidor de verdade, deixe o mlock ligado

api_addr     = "http://172.30.0.13:8200"
cluster_addr = "http://172.30.0.13:8201"

# Tokens podem durar até 1 ano (lab). Em empresa: o mínimo possível, com renovação.
default_lease_ttl = "768h"
max_lease_ttl     = "8760h"

# Raft: armazenamento integrado (o padrão hoje). Com 3 ou 5 nós vira um cluster com HA.
storage "raft" {
  path    = "/openbao/file" # pasta da imagem, já com o dono certo (usuário openbao)
  node_id = "cofre-lab"
}

# Sem TLS só porque é a rede interna do lab. Em empresa: TLS sempre (o token trafega aqui).
listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}
