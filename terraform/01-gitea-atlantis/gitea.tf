# ---------------------------------------------------------------------------
# Gitea como código: nada de clicar na tela para criar repositório, usuário ou webhook.
# ---------------------------------------------------------------------------
resource "gitea_org" "lab" {
  name        = "lab"
  full_name   = "Laboratório de infraestrutura"
  description = "Código do infra-lab: Terraform, Ansible e apps"
  visibility  = "public"
}

resource "gitea_repository" "infra_lab" {
  username       = gitea_org.lab.name
  name           = "infra-lab"
  description    = "Cópia de trabalho do infra-lab. Toda mudança de infra entra por pull request."
  private        = false
  auto_init      = false
  default_branch = "main"

  # O provider supõe "true"; o servidor guarda "false". Declarado para o plan ficar limpo.
  ignore_whitespace_conflicts = false

  lifecycle {
    # Campo só de repositórios espelho: o provider preenche, o servidor não devolve.
    # Sem isto, todo plan mostraria uma diferença falsa (ruído no detector de drift).
    ignore_changes = [migration_mirror_interval]
  }
}

# ---------------------------------------------------------------------------
# Branch main protegida: a main é a "fonte da verdade" do que deve existir.
# Se qualquer um pudesse dar push nela, o código e a infraestrutura se separariam
# (drift no Git). Por isso:
#   - mudança entra só por PR, com o plan do Atlantis passando (status atlantis/plan);
#   - o PR precisa estar atualizado com a main (nada de aplicar código velho);
#   - push direto, só da conta de emergência (break-glass) lab-admin, que o
#     01-publicar-no-gitea.sh usa para publicar a primeira versão.
# Numa empresa: required_approvals = 1 ou 2, CODEOWNERS e a conta de emergência
# guardada no cofre, com alerta a cada uso.
# ---------------------------------------------------------------------------
resource "gitea_repository_branch_protection" "main" {
  username  = gitea_org.lab.name
  name      = gitea_repository.infra_lab.name
  rule_name = "main"

  enable_push          = true
  push_whitelist_users = ["lab-admin"]

  status_check_patterns          = ["atlantis/plan"]
  block_merge_on_outdated_branch = true
  dismiss_stale_approvals        = true
  required_approvals             = 0 # lab de uma pessoa só; na empresa, 1 ou mais
}

# Usuário de serviço do Atlantis (criado na camada 00): só escreve neste repositório,
# o suficiente para comentar no PR e marcar o status do commit.
resource "gitea_repository_collaborator" "atlantis" {
  owner      = gitea_org.lab.name
  repo       = gitea_repository.infra_lab.name
  username   = "atlantis"
  permission = "write"
}

resource "gitea_token" "atlantis" {
  provider = gitea.atlantis
  name     = "atlantis-lab"
  scopes   = ["write:repository", "write:issue", "read:user", "read:organization"]

  depends_on = [gitea_repository_collaborator.atlantis]
}

# Segredo que assina cada webhook: o Atlantis rejeita chamadas sem a assinatura certa.
resource "random_password" "webhook" {
  length  = 32
  special = false
}

resource "gitea_repository_webhook" "atlantis" {
  username     = gitea_org.lab.name
  name         = gitea_repository.infra_lab.name
  type         = "gitea"
  url          = "http://${local.ip.atlantis}:4141/events"
  content_type = "json"
  secret       = random_password.webhook.result
  events       = ["pull_request", "issue_comment", "push"]
  active       = true

  lifecycle {
    # O Gitea expande "pull_request" em vários subeventos e devolve a lista em ordem
    # diferente a cada leitura; "config" repete url e content_type. As duas coisas fariam
    # todo plan acusar uma diferença falsa. O que importa (url, segredo, ativo) segue vigiado.
    ignore_changes = [events, config]
  }

  depends_on = [docker_container.atlantis]
}
