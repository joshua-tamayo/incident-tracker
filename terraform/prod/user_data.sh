#!/bin/bash
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

export AWS_DEFAULT_REGION=ap-southeast-1
REGION=ap-southeast-1
PROJECT=incident-tracker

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

# From here on, never echo commands: they contain the database password
set +x

# 4) Config and secrets from SSM Parameter Store
mkdir -p /opt/incident
aws ssm get-parameter --name "/$PROJECT/schema_sql" \
  --query Parameter.Value --output text > /opt/incident/schema.sql
DB_PASSWORD=$(aws ssm get-parameter --name "/$PROJECT/db_password" \
  --with-decryption --query Parameter.Value --output text)

# 5) Registry login (the instance role can only pull from our ECR repository)
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY"

# 6) Containers on a private Docker network; only localhost:5000 is published
docker network create incident-net
docker run -d --name db --restart unless-stopped --network incident-net \
  -v pgdata:/var/lib/postgresql/data \
  -v /opt/incident/schema.sql:/docker-entrypoint-initdb.d/schema.sql:ro \
  -e POSTGRES_DB=incidents -e POSTGRES_USER=incident_app -e POSTGRES_PASSWORD="$DB_PASSWORD" \
  public.ecr.aws/docker/library/postgres:16-alpine

docker run -d --name app --restart unless-stopped --network incident-net \
  -p 127.0.0.1:5000:5000 \
  -e DB_HOST=db -e DB_NAME=incidents -e DB_USER=incident_app -e DB_PASSWORD="$DB_PASSWORD" \
  "$REGISTRY/$PROJECT:latest" || echo "App image not available yet: push it to ECR and redeploy"

echo "user-data finished"
