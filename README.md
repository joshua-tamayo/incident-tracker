# Incident Tracker

A NOC-style incident tracking service, deployed and operated on AWS with Terraform and CI/CD, with cost guardrails and a measured recovery baseline.

**Status:** complete. The full environment was built, deployed through the pipeline, failure-tested and torn down on AWS (region ap-southeast-1).

## Highlights

- **Reproducible environment.** A 16-resource AWS stack is created and destroyed with one script each. The destroy script ends with a direct audit and prints `Clean: no billable prod resources remain.`
- **No SSH and no inbound ports.** The security group has zero inbound rules. Every server action goes through AWS Systems Manager, including the tunnel used to reach the app.
- **Keyless CI/CD.** GitHub Actions authenticates to AWS with OIDC and stores no credentials. The role trusts only the main branch of this repository, matched by GitHub's immutable owner and repository IDs.
- **Tested before it ships.** The pipeline runs the test suite inside a Docker test stage, builds and pushes the image tagged with the commit SHA, and deploys over SSM. The deploy fails unless the health endpoint returns 200.
- **Failure-tested and timed.** I stopped the app container on a live instance, detected it, diagnosed it and restored it through SSM. The numbers are below, and the commands are in the runbook.
- **Cheap to verify.** The instance costs about 0.02 dollars per hour, it self-terminates after 5 hours, and budget alerts are set.

## Architecture

![Incident Tracker AWS architecture](docs/diagrams/architecture.svg)

The stack is two Terraform configurations:

- `terraform/bootstrap` is persistent: the remote state bucket, the ECR repository, the GitHub OIDC provider and the CI role.
- `terraform/prod` is ephemeral: the network, one EC2 instance, its role and the Parameter Store entries. It is created and destroyed per session.

More detail, including the CI/CD diagram, is in [docs/architecture.md](docs/architecture.md).

## The application

A small Flask API with Postgres 16, packaged as a multi-stage Docker image.

| Route | Purpose |
|---|---|
| `GET /health` | Liveness check, used by the Docker health check and the deploy gate |
| `POST /incidents` | Create an incident (`title`, `severity` P1, P2 or P3) |
| `GET /incidents` | List incidents |
| `POST /incidents/<id>/acknowledge` | Record the acknowledge time |
| `POST /incidents/<id>/resolve` | Record the resolve time |
| `GET /stats` | Counts by severity and status, plus MTTA and MTTR in seconds |

## Quick start: run it locally

You need Docker with Compose.

```bash
cp .env.example .env
docker compose up --build
```

In another terminal:

```bash
curl http://localhost:5000/health
curl -X POST -H "Content-Type: application/json" -d '{"title":"Database latency spike","severity":"P2"}' http://localhost:5000/incidents
curl -X POST http://localhost:5000/incidents/1/acknowledge
curl -X POST http://localhost:5000/incidents/1/resolve
curl http://localhost:5000/stats
```

Run the tests the same way the pipeline does:

```bash
docker build --target test ./app
```

## Quick start: deploy it on AWS

You need an AWS account with the AWS CLI configured, Terraform, the Session Manager plugin for the AWS CLI, and a bash shell. The prod stack costs about 0.02 dollars per hour while it runs.

**1. Bootstrap (once).** This creates the state bucket, the ECR repository, the OIDC provider and the CI role. Before applying, set `github_sub` in `terraform/bootstrap/oidc.tf` to your own repository and GitHub IDs.

```bash
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap apply
```

**2. Point the prod stack at the state bucket.** The file is git-ignored.

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
cat > terraform/prod/backend.hcl <<EOF
bucket       = "incident-tracker-tfstate-${ACCOUNT_ID}"
key          = "prod/terraform.tfstate"
region       = "ap-southeast-1"
encrypt      = true
use_lockfile = true
EOF
```

**3. Publish the image.** In your GitHub repository, add a repository variable named `AWS_ROLE_ARN` with the value from `terraform -chdir=terraform/bootstrap output -raw github_actions_role_arn`. Then push to `main` or run the `ci-cd` workflow. It tests, builds and pushes the image to ECR.

**4. Spin up.**

```bash
bash scripts/spin_up.sh
```

The first boot takes about 5 to 8 minutes (Docker install and image pulls).

**5. Reach the app.** The tunnel maps local port 5050 to port 5000 on the instance:

```bash
INSTANCE=$(terraform -chdir=terraform/prod output -raw instance_id)
aws ssm start-session --target "$INSTANCE" --region ap-southeast-1 --document-name AWS-StartPortForwardingSession --parameters file://scripts/portforward.json
```

In a second terminal: `curl http://localhost:5050/health`.

**6. Tear down.**

```bash
bash scripts/teardown.sh
```

The script destroys the stack and audits for leftover instances, volumes, Elastic IPs, NAT gateways and VPCs. Confirm that it ends with `Clean: no billable prod resources remain.`

## CI/CD

![Incident Tracker CI/CD flow](docs/diagrams/ci-cd.svg)

On every push to `main`, the pipeline runs three jobs: `test` (the Docker test stage), `build-push` (OIDC login, build, push with the commit SHA and `latest` tags) and `deploy` (find a running instance tagged for this project, replace the app container over SSM Run Command, and fail unless `/health` returns 200). With no instance running, the deploy job skips cleanly. The workflow is in [.github/workflows/ci-cd.yml](.github/workflows/ci-cd.yml).

## Measured recovery

I ran one failure drill on a live instance: the app container was stopped while the database stayed up. All times are UTC on the same day.

| Phase | Result |
|---|---|
| Detection (health check fails) | about 52 seconds after the stop |
| Time to start the fix | 8 min 13 s |
| Restore to a confirmed healthy app | about 2 min (an upper bound, measured through SSM) |
| **Total outage** | **about 10 min 12 s** |

Diagnosis: the container had exited with code 0 and its log showed a SIGTERM, so it was a clean stop, not a crash, and the database was untouched. Most of the outage was the manual loop before the fix started, which is the case for automating detection and restart (see the roadmap). This is one run, not an average. The commands and the full reading of the numbers are in [docs/runbook.md](docs/runbook.md).

## Security notes

- No SSH, zero inbound security group rules, IMDSv2 required, encrypted root volume.
- The database password is generated by Terraform, stored as a SecureString in Parameter Store, and read at boot by an instance role limited to this ECR repository and the project's parameter path.
- The CI role can push to one ECR repository and send Run Command to instances tagged for this project. Some read-only lookups use wildcard resources because those AWS actions do not support narrower scoping.
- The app runs as a non-root user (uid 10001). ECR scans images on push. The state bucket is encrypted, versioned and blocks public access.
- Known boundaries: the app and database share one host's private Docker network without TLS, and the database password reaches the containers as an environment variable. The pillar-by-pillar assessment is in [docs/well-architected.md](docs/well-architected.md).

## Design trade-offs

- **One disposable instance instead of RDS, ECS and a load balancer.** It keeps the cost to cents per session and makes the whole environment rebuildable in minutes. The trade is no failover and no durable data, and that path is on the roadmap.
- **Multi-stage Dockerfile.** The `builder` stage installs dependencies, the `test` stage runs pytest during the image build, and the final stage copies in only the installed packages and the application files. The runtime image carries no test tooling, and it runs as an unprivileged user (uid 10001) so a compromised process has no root access in the container.
- **SSM instead of SSH.** There is no key to manage and no port to open. Access is authenticated by IAM and logged by AWS.
- **Public subnet with no inbound rules instead of a private subnet with a NAT gateway.** The instance can reach AWS over HTTPS only, and the always-on NAT gateway charge is avoided.
- **Parameter Store instead of Secrets Manager.** Standard parameters have no per-secret charge, which suits a project built to be torn down.
- **Postgres in a container.** It keeps the stack to one instance, and the data lives on a local volume, so it does not survive teardown by design.

## Cost

About 0.02 dollars per hour while the instance runs, so a 25 minute verification session costs about a cent. The instance terminates itself after 5 hours, the teardown script audits for leftovers, budget alerts are set at 1 and 5 dollars, and ECR keeps only the last 5 images. There is no NAT gateway, load balancer or managed database.

## Roadmap (designed, not built)

- RDS Multi-AZ with automated backups for the database.
- ECS tasks behind an Application Load Balancer across availability zones.
- CloudWatch alarms with automatic restart of a stopped app, aimed at the manual phase measured in the drill.
- One-command rollback to the previous image, since every image already carries a commit SHA tag.
- CloudTrail, GuardDuty and VPC endpoints for AWS API traffic.

## Repository layout

| Path | Contents |
|---|---|
| `app/` | Flask application, Dockerfile and tests |
| `db/schema.sql` | Database schema |
| `docker-compose.yml`, `.env.example` | Local run |
| `terraform/bootstrap/` | Persistent stack: state bucket, ECR, GitHub OIDC provider and CI role |
| `terraform/prod/` | Ephemeral stack: network, instance, instance role, parameters |
| `scripts/` | `spin_up.sh`, `teardown.sh`, `portforward.json` |
| `.github/workflows/ci-cd.yml` | Test, build and push, deploy |
| `docs/` | Architecture, runbook, Well-Architected assessment, diagrams and evidence |
