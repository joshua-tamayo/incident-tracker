# Runbook: app container outage on the EC2 host

This runbook covers one failure: the `app` container stops while the `db` container and the instance stay healthy. It was written from a real drill, and the measured numbers are at the bottom.

## Access model

- There is no SSH and no open inbound port. All server work goes through AWS Systems Manager (SSM) Run Command.
- All commands below run in Git Bash from the repository root.
- The instance ID changes on every spin-up, so it is always read from Terraform, never typed by hand.

```bash
cd /c/dev/incident-tracker
INSTANCE=$(terraform -chdir=terraform/prod output -raw instance_id)
```

## 1. Detect

The application answers `/health` on port 5000 on the instance. A healthy app returns HTTP 200. A stopped app returns nothing, and curl reports `000`.

```bash
CMD_ID=$(aws ssm send-command --region ap-southeast-1 --instance-ids "$INSTANCE" --document-name AWS-RunShellScript --parameters '{"commands":["curl -s -o /dev/null -w %{http_code} http://127.0.0.1:5000/health"]}' --query Command.CommandId --output text)
sleep 10
aws ssm get-command-invocation --region ap-southeast-1 --command-id "$CMD_ID" --instance-id "$INSTANCE" --query "[Status,StandardOutputContent]" --output text
```

Failure signal: status `Failed` and output `000`.

## 2. Diagnose

First decide whether the fault is the app or the database, and whether the app crashed or was stopped.

```bash
CMD_ID=$(aws ssm send-command --region ap-southeast-1 --instance-ids "$INSTANCE" --document-name AWS-RunShellScript --parameters '{"commands":["docker ps -a","docker logs --tail 6 app 2>&1"]}' --query Command.CommandId --output text)
sleep 10
aws ssm get-command-invocation --region ap-southeast-1 --command-id "$CMD_ID" --instance-id "$INSTANCE" --query StandardOutputContent --output text
```

How to read it:

- `db` shows `Up` and `app` shows `Exited`: the fault is isolated to the app container.
- `Exited (0)` plus a `Handling signal: term` log line followed by the master shutting down: a clean stop, which means something told the container to stop. A crash would show a non-zero exit code and usually a traceback.
- A manual `docker stop` is not undone by the container's `--restart unless-stopped` policy, so the container stays down until someone starts it.

## 3. Restore

```bash
CMD_ID=$(aws ssm send-command --region ap-southeast-1 --instance-ids "$INSTANCE" --document-name AWS-RunShellScript --parameters '{"commands":["docker start app"]}' --query Command.CommandId --output text)
sleep 10
aws ssm get-command-invocation --region ap-southeast-1 --command-id "$CMD_ID" --instance-id "$INSTANCE" --query "[Status,StandardOutputContent]" --output text
```

Expected: status `Success` and the output `app`.

## 4. Verify

Repeat the health check from step 1 until it returns `200`, then confirm the data path and the container state:

```bash
CMD_ID=$(aws ssm send-command --region ap-southeast-1 --instance-ids "$INSTANCE" --document-name AWS-RunShellScript --parameters '{"commands":["curl -s -w HTTP:%{http_code} http://127.0.0.1:5000/incidents","docker ps --format {{.Names}}:{{.Status}}"]}' --query Command.CommandId --output text)
sleep 10
aws ssm get-command-invocation --region ap-southeast-1 --command-id "$CMD_ID" --instance-id "$INSTANCE" --query StandardOutputContent --output text
```

Expected: the incidents call ends in `HTTP:200` (a fresh database returns an empty list), `app` shows `(healthy)`, and `db` shows `Up`.

## Recorded drill (manual MTTR baseline)

The drill was run once, on a freshly booted instance with the app and database healthy. The failure was injected with `docker stop app`. All times are UTC, on the same day.

| Phase | From | To | Duration |
|---|---|---|---|
| Detection | 13:59:12 (container stopped, instance clock) | 14:00:04 (health check failed, laptop clock) | about 52 s |
| Time to start the fix | 13:59:12 | 14:07:25 (`docker start`, instance clock) | 8 min 13 s |
| Restore to confirmed healthy | 14:07:25 | 14:09:24 (first HTTP 200, laptop clock) | about 2 min (upper bound) |
| **Total outage** | 13:59:12 | 14:09:24 | **about 10 min 12 s** |

Diagnosis from the drill: `app` was `Exited (0)`, `db` stayed `Up`, and the app log showed `Handling signal: term`, both workers exiting and the master shutting down. After the restore, `/health` returned 200, `/incidents` returned an empty list with HTTP 200, and the app was `(healthy)`.

## How to read these numbers

- The stop and restart times come from the container's own timestamps on the instance (`docker inspect`). The detection and recovery check times come from the laptop clock, so allow a few seconds of clock skew.
- Every command goes through SSM, which added roughly 15 seconds of delivery delay per call. The 14:09:24 recovery time is therefore an upper bound. The app was serving somewhat earlier, and this measurement cannot say exactly when.
- This is one run, not an average.

## What the drill shows

Most of the outage was the manual loop of reading output, deciding and issuing the next command: 8 min 13 s passed before the fix started, while the fix itself took about 2 minutes. Automatic detection and restart would attack the largest part of the number. That is documented as designed, not built, in the project roadmap.

## Other notes

- The database data lives in a Docker volume on the instance, so it does not survive teardown or the 5 hour self-termination. This is by design for the demo environment.
- If the instance itself is gone, there is nothing to restore: run `scripts/spin_up.sh`. First boot takes about 5 to 8 minutes before `/health` answers.
- Always finish a session with `scripts/teardown.sh` and confirm it prints `Clean: no billable prod resources remain.`
