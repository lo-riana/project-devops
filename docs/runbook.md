# Runbook

Operational procedures for `myapp` (Node.js service + PostgreSQL). Each scenario follows the same structure: symptom, impact, detection, diagnosis, mitigation, verification.

Conventions used below: namespace `dev`, Deployment/Service `myapp`, database `postgres`. Adapt the namespace for other environments.

Quick access to the app from a workstation:

```bash
kubectl port-forward svc/myapp 8080:80 -n dev
curl -s http://localhost:8080/health
curl -s http://localhost:8080/ready
```

## Where to look first

| What | Where |
|---|---|
| Firing alerts | Prometheus `http://localhost:9090/alerts` (or Alertmanager), see `monitoring/README.md` for the port-forwards |
| Golden signals and SLO | Grafana, dashboard **myapp - golden signals and SLO**, namespace `dev` |
| Application logs | Grafana, Explore, data source **Loki** (queries below) |
| What is deployed | `kubectl rollout history deploy/myapp -n dev` (each revision names its commit) |

Useful Loki queries (LogQL), more in `monitoring/README.md`:

```logql
# Errors only
{namespace="dev", app="myapp", level="error"}

# Server errors, parsed from the JSON log line
{namespace="dev", app="myapp"} | json | status >= 500

# The real cause of a failing /items call
{namespace="dev", app="myapp"} |= "listing items failed"

# Number of 5xx per minute, by path
sum by (path) (count_over_time({namespace="dev", app="myapp"} | json | status >= 500 [1m]))
```

---

## 1. Database unavailable

**Symptom**: `GET /ready` returns `503`; `GET /items` and `POST /items` return `503 {"error":"database unavailable"}`. `/health` still returns `200`.

**Impact**: pods are removed from the Service endpoints (readiness fails) so users get errors on data endpoints; pods are NOT restarted (liveness is independent of the database).

**Detection**
- Alert: error rate alert (`HighErrorRate`) and, if all pods become unready, `TrafficDropped` and `MyappUnavailable`.
- Logs: lines with `"level":"error"`.

**Tell it apart from a bad query**: the API answers `database unavailable` for any database error, including a plain bad SQL query (see scenario 2 and 4). Read the `error` field of the log line:
- a connection problem (`connect ECONNREFUSED`, `timeout`, `DATABASE_URL is not set`) is a database outage: continue here;
- a SQL problem (`column ... does not exist`, `relation ... does not exist`) is a faulty release: go to scenario 2.

```logql
{namespace="dev", app="myapp", level="error"} | json | error != ""
```

**Diagnosis**
```bash
kubectl get pods -n dev                       # is the postgres pod Running / Ready?
kubectl describe pod -l app=postgres -n dev   # events: OOMKilled, CrashLoopBackOff, volume errors
kubectl logs statefulset/postgres -n dev --tail=50 # database errors
kubectl get secret myapp-secret -n dev        # does the secret exist? (never print its content in tickets)
```
Common causes: the database pod crashed or was evicted, a wrong `DATABASE_URL` after a configuration change, a missing or broken volume.

**Mitigation**
1. If the pod is crashed or stuck: `kubectl rollout restart statefulset/postgres -n dev` (the database is a StatefulSet; its data volume is kept).
2. If the configuration is wrong: restore the previous Secret/ConfigMap value, then `kubectl rollout restart deploy/myapp -n dev`.
3. Do not restart the application pods first: they recover on their own once the database answers.

**Verification**: `/ready` returns `READY`, `POST /items` returns `201`, the error rate returns to baseline in Grafana, and the alert resolves.

---

## 2. High error rate after a release

**Symptom**: share of `5xx` responses above 10% for several minutes, usually right after a deployment. One endpoint may fail completely while the others look normal (for example `/items` at 503 and `/version` at 200).

**Impact**: part of the requests fail. Rolling updates limit the blast radius, but a broken image still reaches users if its pods report Ready.

**Detection**
- Alert: `HighErrorRate` (5xx above 10% for 5 minutes). It needs about 5 minutes of errors to fire, so look at the dashboard as soon as a deployment finishes instead of waiting for the alert.
- Grafana golden-signals dashboard: error ratio panel and the status code panel (503 climbing).
- Logs: `"level":"error"` with `"status":500` or `503`.

**Diagnosis**
```bash
kubectl rollout history deploy/myapp -n dev
kubectl get deploy myapp -n dev -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl logs deploy/myapp -n dev --tail=100
```
The image tag is the commit SHA: compare it with `git log` to find the change that introduced the problem. The `error` field of the `listing items failed` log line gives the root cause (for example `column "created_on" does not exist`).

**Mitigation (fastest first)**
1. Roll back to the previous revision. Do not wait for the alert or for more evidence in a real incident:
   ```bash
   kubectl rollout undo deploy/myapp -n dev
   kubectl rollout status deploy/myapp -n dev
   ```
2. Then fix forward with a normal pull request (tests + review) and let the pipeline redeploy.

**Verification**: `curl -i localhost:8080/items` returns `200` (restart the port-forward after a rollout, the old one points to a deleted pod), error ratio back under the threshold, `kubectl rollout history` shows the rollback revision, the alert resolves a few minutes later (its 5-minute window must clear).

**Lessons from the incident of 2026-12-15** ([timeline](incident-timeline.md), [postmortem](postmortem.md))
- A readiness probe that only runs `SELECT 1` stays green while the main feature is broken. The probe now runs the same query as `/items`, so this fault should stop the rollout (scenario 4) instead of reaching users.
- Unit tests that mock the database do not see SQL errors. After any change to a query, run it against a real PostgreSQL before merging.
- The error message `database unavailable` can hide a bad query: always read the logs before touching the database.

---

## 3. Traffic drop

(Anchor used by the `TrafficDropped` alert.)

**Symptom**: user-facing request rate falls to almost zero while it was flowing shortly before. Pods may look healthy.

**Impact**: users cannot reach the service, but no 5xx is produced, so the error-rate alert stays silent. This is why a dedicated alert exists.

**Detection**
- Alert: `TrafficDropped` (rate below 0.05 req/s for 5 minutes, after more than 0.2 req/s fifteen minutes earlier). Scrapes and probes (`/metrics`, `/health`, `/ready`) are excluded.
- Grafana: request rate panel flat at zero.

**Diagnosis**
```bash
kubectl get endpoints myapp -n dev    # empty = no ready pod behind the Service
kubectl get pods -n dev               # pods Ready? restarts?
kubectl describe svc myapp -n dev     # selector and ports correct?
curl -s http://localhost:8080/ready   # via port-forward
```
Common causes: all pods unready (database down, see scenario 1), a Service selector or port changed by a release, the ingress or entry point broken, or (in a demo) the load generator stopped.

**Mitigation**
1. Pods unready: follow scenario 1.
2. Service or selector broken: `kubectl rollout undo deploy/myapp -n dev`, or restore the previous Service manifest.
3. Nothing wrong on the cluster side: check upstream (clients, load generator, network path).

**Verification**: the request rate recovers in Grafana, `kubectl get endpoints myapp -n dev` lists the pod IPs, the alert resolves.

---

## 4. Rollout stalls (new pods never become Ready)

**Symptom**: after a deployment, `kubectl rollout status deploy/myapp -n dev` does not finish and the new pod stays `0/1 Running`. In the pipeline, the `Deploy to dev` job fails at the rollout status step.

**Impact**: none for users in the normal case. The Deployment uses `maxUnavailable: 0`, so the old pods keep serving until a new pod is Ready. This is the behaviour we want from the readiness probe, which runs the same query as `/items` (added after the incident of 2026-12-15).

**Detection**
- `kubectl rollout status` times out; the pipeline job fails.
- `kubectl get pods -n dev` shows a new pod that is Running but not Ready, next to the two old ones.
- No error alert is expected, because the failing pod receives no traffic.

**Diagnosis**
```bash
kubectl get pods -n dev
kubectl describe pod <new-pod> -n dev     # events: "Readiness probe failed ... 503"
kubectl logs <new-pod> -n dev --tail=50   # the error of the failing query or connection
kubectl rollout history deploy/myapp -n dev
```
Typical causes: a faulty query or schema change in the new release, a wrong `DATABASE_URL` or a missing Secret key in the new revision, a too small memory or CPU limit.

**Mitigation**
1. Abort the rollout and go back to the revision that works:
   ```bash
   kubectl rollout undo deploy/myapp -n dev
   kubectl rollout status deploy/myapp -n dev
   ```
2. Fix the cause with a pull request, and redeploy through the pipeline.

**Verification**: all pods `1/1 Running`, `kubectl get deploy myapp -n dev` shows `2/2` ready, `kubectl get deploy myapp -n dev -o jsonpath='{.spec.template.spec.containers[0].image}'` shows the expected image, `curl -i localhost:8080/items` returns `200`.

---

## Escalation

If a scenario is not resolved within 30 minutes, notify the whole team and open a postmortem (`docs/postmortem.md`).
