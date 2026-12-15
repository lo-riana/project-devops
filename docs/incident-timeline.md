# Incident timeline: `/items` returns 503 after release `da1b37a`

| | |
|---|---|
| **Date** | 2026-12-15 |
| **Environment** | Local kind cluster `project-devops`, namespace `dev` (Deployment `myapp` x2, StatefulSet `postgres`) |
| **Nature** | Fault injected deliberately for the ST2DCE incident exercise: a release containing a broken SQL query. Detection, diagnosis, mitigation and verification were done with the real monitoring stack and the runbook. |
| **Severity** | SEV-2 (core feature `GET /items` fully unavailable; dev environment, synthetic traffic only) |
| **Incident lead** | Jemima |
| **Times** | Local time (CET, UTC+1) first, UTC in brackets |
| **Related** | [Postmortem](postmortem.md), [Runbook, scenario 2](runbook.md#2-high-error-rate-after-a-release) |

A traffic generator (`loadgen` pod) calls `GET /items` and `GET /version` continuously (about 9 requests per second in total), so the error ratio during the fault is about 50 % of all requests: 100 % of `/items` calls fail, `/version` stays healthy.

## Timeline

| Local (UTC) | Phase | Event |
|---|---|---|
| 06:47:27 (05:47:27) | **Injection** | Image `ghcr.io/lo-riana/project-devops:da1b37a` deployed with `kubectl set image` (Deployment revision 2). The release renames the selected column `created_at` to `created_on` in the `GET /items` query. Unit tests pass because they mock the database module. |
| about 06:48 (05:48) | | Rolling update finishes (about 1 minute; both new pods pass `/health` and `/ready`, so Kubernetes sees nothing wrong). The 5xx ratio starts to climb on the dashboard. |
| about 06:49 (05:49) | **Detection** | The 5-minute error ratio exceeds 10 %: alert `HighErrorRate` goes **Pending**. |
| 06:50:27 (05:50:27) | | Manual check: `GET /items` returns `503 {"error":"database unavailable"}` while `GET /ready` returns `200 READY`. |
| 06:51 (05:51) | **Diagnosis** | `kubectl logs deploy/myapp` shows `listing items failed` with `column "created_on" does not exist`. Root cause identified: the query, not the database. |
| 06:53:00 (05:53:00) | | The same error is visible in Grafana through Loki (panel "Error logs of myapp"). |
| about 06:54 (05:54) | **Detection (alert)** | `HighErrorRate` is **Firing** (critical, value 0.4999). Seen in Prometheus at 06:55 as "active since 5m 54s". The alert carries the runbook link. |
| 06:55 (05:55) | | Decision to roll back (runbook, scenario 2). The rollback was held back for about 2 minutes to capture evidence of the alert firing; in a real incident it would start immediately. |
| 06:56:41 (05:56:41) | **Mitigation** | `kubectl rollout undo deploy/myapp -n dev` (back to revision 1, image `c4fe611`). |
| 06:57:44 (05:57:44) | | Rollout complete. Last 503 in the logs at 06:57:44 (05:57:44). |
| 06:59:25 (05:59:25) | **Verification** | `GET /items` returns `200` with the stored data. Both pods `1/1 Running`, image `c4fe611`. No data was lost. |
| about 07:01 (06:01) | | Alert still firing at 15 % because the 5-minute window still contains errors. |
| 07:02 (06:02) | | 5-minute error ratio at 3.3 %, below the 10 % threshold. |
| about 07:02-07:03 (06:02-06:03) | **All clear** | `HighErrorRate` is **Inactive** (observed inactive at 07:03). |
| about 07:07 (06:07) | **Follow-up** | Fix-forward PR #8 opened: `/ready` now runs the same query as `/items` (see postmortem, action 1). |

## Key durations

| Measure | Value |
|---|---|
| Fault active (first to last 503) | about 10 minutes (06:47-06:57) |
| Time to detect by alert (injection to Firing) | about 6.5 minutes |
| Time to first manual detection | about 3 minutes (06:50:27) |
| Time to diagnose (injection to root cause) | about 4 minutes |
| Time to mitigate (injection to rollout complete) | 10 min 17 s |
| Time to all clear (injection to alert inactive) | about 15 minutes |
| Data loss | None |

## Evidence

Commands and outputs captured during the incident.

Before the incident (state at 06:42, healthy baseline):

![Baseline dashboard](images/01-baseline-dashboard.png)

Deployment history after the bad release:

```
$ kubectl -n dev rollout history deploy/myapp
REVISION  CHANGE-CAUSE
1         commit c4fe611 manual deploy (incident exercise)
2         commit da1b37a rename created_at to created_on
```

Application logs at 06:51 (root cause visible, health checks still green):

```
{"timestamp":"2026-12-15T05:51:24.219Z","level":"error","msg":"listing items failed","error":"column \"created_on\" does not exist"}
{"timestamp":"2026-12-15T05:51:24.220Z","level":"error","method":"GET","path":"/items","status":503,"duration_ms":14}
{"timestamp":"2026-12-15T05:51:25.749Z","level":"info","method":"GET","path":"/health","status":200,"duration_ms":1}
{"timestamp":"2026-12-15T05:51:25.759Z","level":"info","method":"GET","path":"/ready","status":200,"duration_ms":10}
```

Dashboard during the fault: 5-minute error ratio at 45.7 %, availability dropping, pods still "Ready":

![Dashboard during the incident](images/02-error-ratio-dashboard.png)

Root cause in Loki:

![Loki error logs](images/03-loki-root-cause.png)

Alert `HighErrorRate` firing:

![HighErrorRate firing](images/04-alert-firing.png)

Rollback and recovery:

```
$ kubectl -n dev rollout undo deploy/myapp
deployment.apps/myapp rolled back
$ kubectl -n dev rollout status deploy/myapp
deployment "myapp" successfully rolled out
$ kubectl -n dev get deploy myapp -o jsonpath="{.spec.template.spec.containers[0].image}"
ghcr.io/lo-riana/project-devops:c4fe611
```

Dashboard after the rollback (error ratio back to 3.3 %, falling; p99 latency back to normal):

![Dashboard after recovery](images/05-recovery-dashboard.png)

Alert back to inactive (all clear):

![HighErrorRate inactive](images/06-alert-inactive.png)

## Other observation

A single `/ready` 503 (2.7 s) was logged at 06:42:23, before the exercise, while the first pods were warming up. It did not repeat and was not investigated further.

## How to reproduce the incident

This lets anyone replay the exercise on their own machine. Prerequisites: Docker, kind, kubectl, Helm and Terraform, a running cluster with the application and the monitoring stack installed as described in [infra/README.md](../infra/README.md), [k8s/README.md](../k8s/README.md) and [monitoring/README.md](../monitoring/README.md).

Important: the readiness fix (PR #8) makes this exact failure impossible, because the broken release is never marked Ready. To reproduce the **original** incident, build the images from the commit just before that fix (`892bcde`, the state of `main` when the exercise ran). Section "Verify the fix" below uses current `main`.

All commands are PowerShell, from the repository root.

1. Check out the pre-fix code and build the healthy image:

   ```powershell
   git switch -c repro-incident 892bcde
   docker build -t ghcr.io/lo-riana/project-devops:good .
   kind load docker-image ghcr.io/lo-riana/project-devops:good --name project-devops
   ```

   Deploy it with the steps of `k8s/README.md` using the tag `good`.

2. Build the faulty release. It renames the selected column, so the unit tests still pass (the database is mocked) and `/ready` still answers 200:

   ```powershell
   $p = (Resolve-Path app\src\db.js).Path
   $t = [IO.File]::ReadAllText($p)
   $t = $t -replace 'SELECT id, name, created_at', 'SELECT id, name, created_on'
   [IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding $false))
   docker build -t ghcr.io/lo-riana/project-devops:bad .
   kind load docker-image ghcr.io/lo-riana/project-devops:bad --name project-devops
   ```

3. Start synthetic traffic (about 9 requests per second on `/items` and `/version`):

   ```powershell
   kubectl --context kind-project-devops run loadgen -n default --image=curlimages/curl --restart=Never --command -- sh -c "while true; do curl -s -o /dev/null http://myapp.dev.svc.cluster.local/items; curl -s -o /dev/null http://myapp.dev.svc.cluster.local/version; sleep 0.2; done"
   ```

4. Deploy the faulty release and watch the dashboard and the `HighErrorRate` alert (it fires after about 5 minutes of errors above 10 %):

   ```powershell
   kubectl --context kind-project-devops -n dev set image deploy/myapp "*=ghcr.io/lo-riana/project-devops:bad"
   kubectl --context kind-project-devops -n dev logs deploy/myapp --tail=20
   ```

5. Mitigate and verify:

   ```powershell
   kubectl --context kind-project-devops -n dev rollout undo deploy/myapp
   kubectl --context kind-project-devops -n dev rollout status deploy/myapp
   ```

6. Clean up: `kubectl --context kind-project-devops delete pod loadgen -n default`, then `git switch main` and `git branch -D repro-incident`.

### Verify the fix (current `main`)

Repeat steps 2 to 4 from current `main` (which includes the deep readiness check). Expected result: the new pods never become Ready because `/ready` now runs the failing query, the rollout stalls (`kubectl rollout status deploy/myapp --timeout=60s` times out), the old pods keep serving and the error ratio stays at 0 %. Roll back with `kubectl rollout undo deploy/myapp`.
