#!/usr/bin/env bash
set -euo pipefail

REGION="ap-southeast-1"
TAG_P="Name=tag:Project,Values=incident-tracker"
cd "$(dirname "$0")/../terraform/prod"

echo ">> Destroying the prod stack..."
terraform init -input=false -backend-config=backend.hcl
terraform destroy -auto-approve -input=false

echo ">> Auditing resources directly (the tag index can lag after deletes)..."
FAIL=0

check() {
  local label="$1" out="$2"
  if [ -n "$out" ] && [ "$out" != "None" ]; then
    echo "!! $label still present: $out"
    FAIL=1
  else
    echo "   ok: no $label"
  fi
}

check "Terraform-managed resources" "$(terraform state list)"

check "EC2 instances" "$(aws ec2 describe-instances --region "$REGION" \
  --filters "$TAG_P" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)"

check "EBS volumes" "$(aws ec2 describe-volumes --region "$REGION" \
  --filters "$TAG_P" --query 'Volumes[].VolumeId' --output text)"

check "Elastic IPs" "$(aws ec2 describe-addresses --region "$REGION" \
  --filters "$TAG_P" --query 'Addresses[].AllocationId' --output text)"

check "NAT gateways" "$(aws ec2 describe-nat-gateways --region "$REGION" \
  --filter "$TAG_P" "Name=state,Values=pending,available,deleting" \
  --query 'NatGateways[].NatGatewayId' --output text)"

check "VPCs" "$(aws ec2 describe-vpcs --region "$REGION" \
  --filters "$TAG_P" --query 'Vpcs[].VpcId' --output text)"

echo ">> Tag-index report (informational only, may include deleted items):"
aws resourcegroupstaggingapi get-resources --region "$REGION" \
  --tag-filters Key=Project,Values=incident-tracker Key=Stack,Values=prod \
  --query 'ResourceTagMappingList[].ResourceARN' --output text || true

if [ "$FAIL" -ne 0 ]; then
  echo "!! Audit FAILED: resources above are still present."
  exit 1
fi

echo ">> Clean: no billable prod resources remain."

