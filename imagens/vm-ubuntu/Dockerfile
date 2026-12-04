# =============================================================================
# "VM" do laboratório: Ubuntu 24.04 com systemd e SSH, criada pelo Terraform como
# container. Para o Ansible ela é igual a uma VM: entra por SSH, usa apt e systemctl.
# Por que não uma VM de verdade? Num notebook de 8 GB, 6 "VMs" assim usam ~2 GB;
# 6 VMs do Hyper-V/VirtualBox não caberiam. O código Ansible é o mesmo para os dois.
# =============================================================================
FROM ubuntu:24.04

# Proxy só durante o build (rede da empresa); vazio em casa.
ARG http_proxy
ARG https_proxy

ENV container=docker DEBIAN_FRONTEND=noninteractive

# O mínimo de uma VM recém-criada na nuvem: systemd, SSH, sudo e Python (o Ansible precisa).
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      systemd systemd-sysv dbus openssh-server sudo python3 python3-apt \
      ca-certificates curl gnupg iproute2 iputils-ping less vim-tiny >/dev/null \
 && apt-get clean && rm -rf /var/lib/apt/lists/* \
 && useradd -m -s /bin/bash ansible \
 && echo 'ansible ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/ansible \
 && chmod 440 /etc/sudoers.d/ansible \
 && mkdir -p /home/ansible/.ssh && chmod 700 /home/ansible/.ssh && chown ansible: /home/ansible/.ssh \
 && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config \
 && systemctl enable ssh \
 # serviços que não fazem sentido dentro de container
 && systemctl mask systemd-resolved.service e2scrub_reap.service getty@tty1.service console-getty.service

# A chave pública do Ansible é colocada pelo Terraform em /home/ansible/.ssh/authorized_keys.
EXPOSE 22
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
