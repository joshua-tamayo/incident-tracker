#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../terraform/prod"

terraform init -input=false -backend-config=backend.hcl
terraform apply -auto-approve -input=false
