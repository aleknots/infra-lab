#!/usr/bin/env python3
"""Inventário dinâmico do Ansible a partir do estado do Terraform.

Cada VM criada pelo módulo terraform/modulos/vm também cria um recurso
`ansible_host` (provider ansible/ansible) com nome, grupos e variáveis.
Este script lê o estado de cada stack (terraform state pull, backend pg)
e devolve esses hosts no formato JSON que o Ansible espera.

Teste:  ansible-inventory --graph
Stack que ainda não foi criada é ignorada (sem erro).

Por que um script e não a collection cloud.terraform? Ela faz a mesma coisa,
mas a versão 4.0.0 ainda não funciona com o ansible-core 2.22. Este arquivo
cabe numa tela e mostra o que um inventário dinâmico realmente é.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
STACKS = sorted((RAIZ / "terraform").glob("[12]0-*"))


def terraform(pasta: Path, *args: str) -> str:
    return subprocess.run(
        ["terraform", f"-chdir={pasta}", *args],
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def estado(pasta: Path) -> dict:
    if not (pasta / ".terraform").is_dir():
        terraform(pasta, "init", "-input=false", "-no-color")
    try:
        texto = terraform(pasta, "state", "pull")
    except subprocess.CalledProcessError as erro:
        # Alguém adicionou um provider (ex.: vault) e o seu .terraform ficou velho: reinicializa.
        if "terraform init" not in erro.stderr:
            raise
        terraform(pasta, "init", "-input=false", "-no-color")
        texto = terraform(pasta, "state", "pull")
    return json.loads(texto) if texto.strip() else {}


def inventario() -> dict:
    inv: dict = {"_meta": {"hostvars": {}}, "all": {"children": []}}
    for pasta in STACKS:
        try:
            st = estado(pasta)
        except subprocess.CalledProcessError as erro:
            print(f"[inventario] {pasta.name}: {erro.stderr.strip()[:200]}", file=sys.stderr)
            continue
        for recurso in st.get("resources", []):
            if recurso.get("type") != "ansible_host":
                continue
            for instancia in recurso.get("instances", []):
                attrs = instancia["attributes"]
                nome = attrs["name"]
                variaveis = attrs.get("variables") or {}
                # O provider guarda como tipo dinâmico: {"value": {...}, "type": [...]}
                if isinstance(variaveis, dict) and "value" in variaveis and "type" in variaveis:
                    variaveis = variaveis["value"]
                inv["_meta"]["hostvars"][nome] = variaveis
                for grupo in attrs.get("groups") or []:
                    inv.setdefault(grupo, {"hosts": []})["hosts"].append(nome)
                    if grupo not in inv["all"]["children"]:
                        inv["all"]["children"].append(grupo)
    return inv


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--host":
        print("{}")
    else:
        print(json.dumps(inventario(), indent=2))
