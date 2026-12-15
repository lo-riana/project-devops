# Runbook

Operational procedures for `myapp` (Node.js service + PostgreSQL). Each scenario follows the same structure: symptom, impact, detection, diagnosis, mitigation, verification.

Conventions used below: namespace `dev`, Deployment/Service `myapp`, database `postgres`. Adapt the namespace for other environments.

Quick access to the app from a workstation:

```bash
kubectl port-forward svc/myapp 8080:80 -n dev
curl -s http://localhost:8080/health
curl -s http://localhost:8080/ready
```

---

## 1. Database unavailable

**Symptom**: `GET /ready` returns `503` (`database unavailable`); `GET /items` and `POST /items` return `503`. `/health` still returns `200`.

**Impact**: pods are removed from the Service endpoints (readiness fails) so users get errors on data endpoints; pods are NOT restarted (liveness is independent of the database).

**Detection**
- Alert: error rate alert (`HighErrorRate`) and, if all pods become unready, `TrafficDropped`.
- Logs: lines with `"level":"error"` and `"msg":"readiness check failed"`.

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

**Symptom**: share of `5xx` responses above 10% for several minutes, usually right after a deployment.

**Impact**: part of the requests fail. Rolling updates limit the blast radius, but a broken image still reaches users.

**Detection**
- Alert: `HighErrorRate`.
- Grafana golden-signals dashboard: error ratio panel.
- Logs: `"level":"error"` with `"status":500`.

**Diagnosis**
```bash
kubectl rollout history deploy/myapp -n dev
kubectl get deploy myapp -n dev -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl logs deploy/myapp -n dev --tail=100
```
The image tag is the commit SHA: compare it with `git log` to find the change that introduced the problem.

**Mitigation (fastest first)**
1. Roll back to the previous revision:
   ```bash
   kubectl rollout undo deploy/myapp -n dev
   kubectl rollout status deploy/myapp -n dev
   ```
2. Then fix forward with a normal pull request (tests + review) and let the pipeline redeploy.

**Verification**: error ratio back under the threshold, `kubectl rollout history` shows the rollback revision, the alert resolves.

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

## Escalation

If a scenario is not resolved within 30 minutes, notify the whole team and open a postmortem (`docs/postmortem.md`).
