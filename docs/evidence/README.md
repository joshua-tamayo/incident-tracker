# Evidence

Read-only snapshots of the persistent AWS resources, captured with the AWS CLI on 2026-12-13. Account and GitHub IDs are masked.

- ecr.txt: images pushed by CI (tags are commit SHAs), scan on push, lifecycle policy
- ci-oidc-role.txt: GitHub OIDC provider, CI role trust policy and permissions
- state-bucket.txt: Terraform state bucket versioning, encryption and public access block

Run, drill and teardown evidence for the ephemeral prod stack is recorded in docs/runbook.md.
