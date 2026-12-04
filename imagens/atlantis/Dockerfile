# Atlantis + Infracost: a cada pull request, o Atlantis roda "terraform plan" e o
# Infracost comenta quanto a mudança custa por mês (projetos em terraform/90-aws-custos).
#
# O binário do Infracost é baixado (versão fixa + SHA-256 conferido) pelo
# scripts/00-pre-requisitos.sh e copiado para esta pasta. Assim o build não acessa
# a internet e funciona igual em casa e atrás do proxy da empresa.
FROM ghcr.io/runatlantis/atlantis:v0.49.0

USER root
COPY infracost /usr/local/bin/infracost
RUN chmod 0755 /usr/local/bin/infracost && infracost --version

# Continua como root: no lab, o Atlantis usa o socket do Docker para criar as "VMs".
# Em produção, o Atlantis roda numa VM/cluster própria e fala com a nuvem por IAM role.
