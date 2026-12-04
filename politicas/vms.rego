# Políticas das "VMs" do laboratório (OPA/Rego, conferidas pelo conftest no Atlantis).
#
# Entrada: o plano do Terraform em JSON (terraform show -json). Cada regra "deny" que
# casar bloqueia o apply. Exceção consciente: um dono comenta "atlantis approve_policies".
#
# Teste local, sem subir nada:  bash scripts/politicas.sh
# Guia: docs/09-drift-e-reconciliacao.md
package main

import rego.v1

# Containers que o plano vai criar, mudar ou apagar (no-op e leitura ficam de fora)
vms contains rc if {
	some rc in input.resource_changes
	rc.type == "docker_container"
	some acao in rc.change.actions
	acao in {"create", "update", "delete"}
}

recriada(rc) if {
	"delete" in rc.change.actions
	"create" in rc.change.actions
}

# 1. VM recriada = disco novo, vazio. O que o Ansible instalou e os dados se perdem.
#    É o que acontece se alguém aplicar com a stack PARADA (parar.sh): o Docker não
#    informa as portas de um container parado e o Terraform acha que precisa recriar.
deny contains msg if {
	some rc in vms
	recriada(rc)
	msg := sprintf(
		"%s seria RECRIADA (apagada e criada vazia). Causas comuns: stack parada (ligue com 'bash scripts/parar.sh --ligar' e rode o plan de novo), mudança de label, porta ou imagem. Se é isso mesmo, comente 'atlantis approve_policies' e rode o playbook depois.",
		[rc.address],
	)
}

# 2. Apagar VM também é uma decisão explícita, mesmo num "plan -- -destroy".
deny contains msg if {
	some rc in vms
	rc.change.actions == ["delete"]
	msg := sprintf("%s seria APAGADA. Se é isso mesmo, comente 'atlantis approve_policies'.", [rc.address])
}

# 3. FinOps: toda VM diz de quem é e quem paga.
tags_obrigatorias := {"lab.projeto", "lab.ambiente", "lab.centro-custo", "lab.dono"}

deny contains msg if {
	some rc in vms
	rc.change.after != null
	presentes := {l.label | some l in rc.change.after.labels}
	faltando := tags_obrigatorias - presentes
	count(faltando) > 0
	msg := sprintf("%s sem as tags obrigatórias: %s", [rc.address, concat(", ", sort(faltando))])
}

# 4. Rightsizing: toda VM tem limite de memória, e nenhuma passa de 4 GB (notebook de 8 GB).
deny contains msg if {
	some rc in vms
	rc.change.after != null
	not rc.change.after.memory > 0
	msg := sprintf("%s sem limite de memória: defina memoria_mb", [rc.address])
}

deny contains msg if {
	some rc in vms
	rc.change.after != null
	rc.change.after.memory > 4096
	msg := sprintf("%s com %d MB: o limite do lab é 4096 MB por VM", [rc.address, rc.change.after.memory])
}

# 5. Imagem com versão fixa: "latest" muda sozinha e é drift de fábrica.
deny contains msg if {
	some rc in vms
	rc.change.after != null
	imagem := rc.change.after.image
	is_string(imagem)
	not contains(imagem, "sha256:")
	not regex.match(`:[^/]+$`, imagem)
	msg := sprintf("%s usa a imagem '%s' sem versão: fixe a tag", [rc.address, imagem])
}

deny contains msg if {
	some rc in vms
	rc.change.after != null
	endswith(rc.change.after.image, ":latest")
	msg := sprintf("%s usa a imagem ':latest': fixe a versão", [rc.address])
}
