# Incident Tracker

A NOC-style incident tracking service, deployed and operated on AWS with Terraform and CI/CD, with cost guardrails and a measured recovery baseline.

**Status:** work in progress (started November 2026).

## Planned architecture

- Flask API and PostgreSQL in Docker on a single EC2 instance
- Infrastructure as code with Terraform (remote state in S3)
- CI/CD with GitHub Actions and AWS OIDC (no stored keys)
- Access through AWS Systems Manager (no SSH, no inbound ports)
- Self-terminating instance and a teardown script for cost control

Details, diagrams and evidence are added as each part is built.
