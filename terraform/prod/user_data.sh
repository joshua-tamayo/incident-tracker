#!/bin/bash
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

# 1) Self-destruct timer: the instance terminates itself after 5 hours
shutdown -h +300

# 2) 1 GB swap so a 1 GB instance does not run out of memory
dd if=/dev/zero of=/swapfile bs=1M count=1024
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# 3) Docker
dnf install -y docker
systemctl enable --now docker
usermod -aG docker ec2-user
