# Testes das políticas: conftest verify -p politicas   (ou: bash scripts/politicas.sh)
# Cada teste monta um pedaço de plano em JSON e confere se a regra bloqueia ou deixa passar.
package main

import rego.v1

tags_ok := [
	{"label": "lab.projeto", "value": "infra-lab"},
	{"label": "lab.ambiente", "value": "lab"},
	{"label": "lab.centro-custo", "value": "sre-estudos"},
	{"label": "lab.dono", "value": "estudante"},
]

vm(acoes, depois) := {"resource_changes": [{
	"address": "module.vm[\"lb\"].docker_container.vm",
	"type": "docker_container",
	"change": {"actions": acoes, "after": depois},
}]}

vm_ok := {"memory": 256, "image": "infra-lab/vm-ubuntu:24.04", "labels": tags_ok}

test_vm_nova_correta_passa if {
	count(deny) == 0 with input as vm(["create"], vm_ok)
}

test_mudanca_em_lugar_passa if {
	count(deny) == 0 with input as vm(["update"], object.union(vm_ok, {"memory": 512}))
}

test_recriar_vm_bloqueia if {
	some msg in deny with input as vm(["delete", "create"], vm_ok)
	contains(msg, "RECRIADA")
}

test_apagar_vm_bloqueia if {
	some msg in deny with input as vm(["delete"], null)
	contains(msg, "APAGADA")
}

test_sem_tag_de_dono_bloqueia if {
	sem_dono := [t | some t in tags_ok; t.label != "lab.dono"]
	some msg in deny with input as vm(["create"], object.union(vm_ok, {"labels": sem_dono}))
	contains(msg, "lab.dono")
}

test_sem_limite_de_memoria_bloqueia if {
	some msg in deny with input as vm(["create"], object.union(vm_ok, {"memory": 0}))
	contains(msg, "sem limite de memória")
}

test_memoria_acima_do_limite_bloqueia if {
	some msg in deny with input as vm(["update"], object.union(vm_ok, {"memory": 8192}))
	contains(msg, "4096")
}

test_imagem_latest_bloqueia if {
	some msg in deny with input as vm(["create"], object.union(vm_ok, {"image": "ubuntu:latest"}))
	contains(msg, "latest")
}

test_imagem_sem_tag_bloqueia if {
	some msg in deny with input as vm(["create"], object.union(vm_ok, {"image": "ubuntu"}))
	contains(msg, "sem versão")
}

test_vm_sem_mudanca_e_ignorada if {
	count(deny) == 0 with input as vm(["no-op"], {"memory": 0, "image": "x", "labels": []})
}

test_outros_recursos_sao_ignorados if {
	entrada := {"resource_changes": [{
		"address": "ansible_host.x",
		"type": "ansible_host",
		"change": {"actions": ["delete", "create"], "after": {}},
	}]}
	count(deny) == 0 with input as entrada
}
