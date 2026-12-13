# Incident Tracker: architecture assessment (Well-Architected lens)

Incident Tracker is a small incident-management service (Flask and Postgres) running on an ephemeral, fully automated AWS environment. This is my own assessment against the six AWS Well-Architected pillars, not a formal review. "Built" means running and verified in this repository. "Designed, not built" means a documented next step.

## Highlights

- **Reproducible by design.** The whole 16-resource environment is created and destroyed with one script each. The destroy script ends with a direct audit and prints a final confirmation that no billable resource remains.
- **No inbound ports, no SSH.** The security group has zero inbound rules. All server access goes through AWS Systems Manager.
- **Keyless CI/CD.** GitHub Actions authenticates to AWS with OIDC, with no stored credentials. The role trusts only the main branch of this repository, matched by GitHub's immutable owner and repository IDs.
- **Verified end to end.** The pipeline ran the tests, built and pushed the image, and deployed to a live instance over SSM. The deploy fails unless the health endpoint returns 200.
- **Measured recovery.** I injected a real failure and timed the recovery: detection in about 52 seconds and a restore in about 2 minutes (measured through SSM, so an upper bound). The numbers and the commands are in the runbook.
- **Cheap to run and to verify.** The instance costs about 0.02 dollars per hour, so a full verification session costs cents.

## Assessment by pillar

| Pillar | Built | Design boundary | Next step (designed, not built) |
|---|---|---|---|
| Operational excellence | All infrastructure as Terraform, in a persistent bootstrap stack and an ephemeral prod stack. Remote state in a versioned, encrypted S3 bucket with native locking. A pipeline that tests in a Docker test stage, builds and pushes images tagged with the commit SHA, and deploys over SSM. An audited teardown. A runbook with a timed recovery drill. | Recovery is manual at this stage. The drill measured about 10 minutes of total outage, of which about 8 minutes was the human loop before the fix started. That measurement is the case for automating it. It is one run, and there is no monitoring stack yet. | CloudWatch alarms and automatic restart of a stopped app. One-command rollback to the previous image, since every image already carries a commit SHA tag. |
| Security | No SSH and zero inbound rules. IMDSv2 required. Encrypted root volume. A Terraform-generated database password kept as a SecureString in Parameter Store and read at boot by an instance role limited to this one ECR repository and the project's parameter path. Keyless CI with a CI role scoped to one ECR repository, one SSM document and instances tagged for this project. A non-root container (uid 10001). Image scanning on push. A state bucket that is encrypted, versioned and blocks public access. | A temporary admin key was used on the developer laptop during the build and is deleted at project end. Some CI permissions are read-only lookups, because those AWS actions do not support resource-level scoping. The database password reaches the containers as an environment variable, and traffic between app and database stays on one host's private Docker network without TLS. | RDS with managed credentials and rotation. VPC endpoints for AWS API traffic. CloudTrail and GuardDuty. |
| Reliability | A container restart policy, a Dockerfile health check, a deploy gate on the health endpoint, and a recovery that was actually executed and timed. | One instance in one availability zone, with the database on a local volume and no backups. That is deliberate for an environment built to be destroyed and recreated within minutes. The instance also self-terminates after 5 hours as a cost guardrail. | RDS Multi-AZ with automated backups. ECS tasks behind an Application Load Balancer across availability zones. |
| Performance efficiency | A small multi-stage image on python:3.12-slim. Gunicorn with 2 workers. A t3.micro with a verified 1 GB swap file as a memory safety margin. | No load testing yet, so capacity is unmeasured. | A load test of the API, then autoscaling on ECS. |
| Cost optimization | Ephemeral prod, torn down after every session. A 5 hour self-termination timer. No NAT gateway, load balancer or managed database. Budget alerts at 1 and 5 dollars. An ECR lifecycle policy that keeps the last 5 images. About 0.02 dollars per hour while running. | The cost of an always-on version is not modeled. The persistent bootstrap resources have small storage charges. | A cost estimate for the RDS, ECS and ALB version. |
| Sustainability | Compute exists only while it is used, a right-sized instance, and nothing idle between sessions. | No utilization or carbon measurements. | Review measured utilization before sizing any always-on version. |

## Design stance

The environment is optimized for low cost, full reproducibility and a tight security posture, which is why it runs on one disposable instance. The path to high availability and durable data (RDS, ECS and a load balancer) is designed and listed above as the next step.
