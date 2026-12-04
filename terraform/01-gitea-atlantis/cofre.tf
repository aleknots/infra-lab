# Senhas dos usuários do Gitea: lidas do cofre (gravadas pela camada 00).
# "ephemeral" = o Terraform usa o valor durante o plan/apply e NÃO grava no estado.
# É o jeito certo para segredos que só servem para configurar um provider.
ephemeral "vault_kv_secret_v2" "gitea_admin" {
  mount = "lab"
  name  = "plataforma/gitea-admin"
}

ephemeral "vault_kv_secret_v2" "gitea_atlantis" {
  mount = "lab"
  name  = "plataforma/gitea-atlantis"
}

# O que esta camada cria de secreto também vai para o cofre: assim, quem precisar
# (outro time, um script de diagnóstico) lê de um lugar só, com permissão e auditoria.
resource "vault_kv_secret_v2" "atlantis" {
  mount = "lab"
  name  = "plataforma/atlantis"
  data_json = jsonencode({
    gitea_token    = gitea_token.atlantis.token
    webhook_secret = random_password.webhook.result
  })
}
