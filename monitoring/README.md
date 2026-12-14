# Observability (R6)

```
 myapp pods ──/metrics──► Prometheus ──► alert rules ──► Alertmanager
     │                        │
     │ JSON logs (stdout)     └──────────► Grafana ◄── Loki ◄── Alloy ◄── pod logs
```

| File | Content |
|---|---|
| `install.sh` | installs the stack with Helm, then applies the files below |
| `values/kube-prometheus-stack.yaml` | Prometheus, Alertmanager, Grafana (+ Loki data source), kube-state-metrics |
| `values/loki.yaml` | Loki, single instance, filesystem storage |
| `values/alloy.yaml` | Alloy: reads the logs of every pod and sends them to Loki |
| `servicemonitor.yaml` | Prometheus scrapes `/metrics` of the Service `myapp`, in every namespace |
| `alerts-slo.yaml` | recording rules, SLO and alerts `HighErrorRate`, `HighLatency`, `MyappUnavailable`, `ErrorBudgetBurnFast`, `ErrorBudgetBurnSlow` |
| `alerts-traffic.yaml` | alert `TrafficDropped` |
| `dashboards/myapp-golden-signals.json` | Grafana dashboard (loaded automatically) |
| `kustomization.yaml` | puts the objects above in the `monitoring` namespace |

## Install

Prerequisites: the kind cluster from `infra/cluster`, the app deployed (see
`k8s/README.md`), `helm` 3 and `kubectl`.

```bash
./monitoring/install.sh            # about 5 minutes the first time
./monitoring/install.sh --uninstall
```

Open the tools:

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3001:80                       # Grafana   http://localhost:3001
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d   # password of "admin"
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090        # Prometheus http://localhost:9090
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093      # Alertmanager http://localhost:9093
```

Check that the app is scraped: Prometheus > Status > Targets, line
`serviceMonitor/monitoring/myapp/0`, both pods `UP`.

## Metrics exposed by the app

| Metric | Type | Labels |
|---|---|---|
| `http_requests_total` | counter | `method`, `route`, `status` |
| `http_request_duration_seconds` | histogram (0.05 to 2 s) | `method`, `route` |
| `process_*`, `nodejs_*` | default prom-client metrics | |

`route` is the Express route pattern (`/items`, not `/items?x=1`) and
`unmatched` for unknown URLs, so the number of series stays small.

## SLO

"User-facing requests" are all requests except `/metrics` (scrapes), `/health`
and `/ready` (probes), which would hide what users see.

| Indicator (SLI) | Objective (SLO) | Window |
|---|---|---|
| **Availability**: share of user-facing requests that do not return a 5xx | **99%** | 30 days, rolling |
| Latency: 95th percentile of user-facing requests | under 500 ms | measured over 5 minutes |

The availability SLO gives an **error budget of 1%** of requests: about 7 hours
of total outage in 30 days, or 1 failed request out of 100. The dashboard shows
the availability and the budget left over the selected time range.

## Alerts

All alerts are symptom-based: they fire on what a user sees, not on a cause
such as CPU. Every alert has a `runbook_url` to `docs/runbook.md`.

| Alert | Condition | For | Severity | Signal |
|---|---|---|---|---|
| `HighErrorRate` | more than 10% of requests return a 5xx (and at least 0.05 req/s) | 5m | critical | errors |
| `HighLatency` | p95 latency above 500 ms | 5m | warning | latency |
| `MyappUnavailable` | 0 available pod in the Deployment `myapp` | 2m | critical | availability |
| `TrafficDropped` | traffic close to 0 while it was flowing 15 minutes ago | 5m | critical | traffic |
| `ErrorBudgetBurnFast` | error ratio above 14.4% over 1h **and** over 5m | 2m | critical | SLO |
| `ErrorBudgetBurnSlow` | error ratio above 6% over 6h **and** over 30m | 15m | warning | SLO |

The two burn-rate alerts come from the Google SRE workbook (multi-window,
multi-burn-rate). At 14.4 times the allowed error rate, 2% of the monthly
budget is spent in one hour; the short 5m window makes the alert stop quickly
once the problem is fixed.

Firing alerts are visible in Prometheus (Alerts tab), in Alertmanager, and in
Grafana (Alerting > Alert rules, data source Prometheus).

## Dashboard

Grafana > Dashboards > **myapp - golden signals and SLO**. Choose the namespace
at the top (`dev`, `pr-<n>`...).

- Overview: request rate, error ratio, p95 latency, availability (SLO 99%), error budget left, ready pods
- Golden signals: traffic by route, 5xx ratio and status codes, p50/p95/p99 latency, CPU and memory compared with the limits
- Kubernetes: available vs desired pods, postgres, restarts
- Logs: error lines of myapp from Loki

## Logs (Loki)

Alloy reads the logs of every pod through the Kubernetes API and adds the
labels `namespace`, `pod`, `container`, `app`, and `level` for the JSON lines
of myapp. In Grafana: Explore > data source **Loki**.

Example queries (LogQL):

```logql
# All logs of the app in dev
{namespace="dev", app="myapp"}

# Errors only (level is a label, so this query is cheap)
{namespace="dev", app="myapp", level="error"}

# Server errors: parse the JSON and filter on the status field
{namespace="dev", app="myapp"} | json | status >= 500

# Requests slower than 1 second, shown as "method path status duration"
{namespace="dev", app="myapp"} | json | duration_ms > 1000
  | line_format "{{.method}} {{.path}} {{.status}} {{.duration_ms}}ms"

# Database problems seen by the app
{namespace="dev", app="myapp"} |= "database"

# Number of 5xx per minute, by path (metric query)
sum by (path) (count_over_time({namespace="dev", app="myapp"} | json | status >= 500 [1m]))

# PostgreSQL logs
{namespace="dev", app="postgres"}
```

## Trigger the alerts (demo)

```bash
kubectl -n dev port-forward svc/myapp 8080:80 &

# Normal traffic, keep it running in a terminal
while true; do curl -s localhost:8080/items >/dev/null; sleep 0.2; done

# HighErrorRate / ErrorBudgetBurnFast: /error answers 500 about 30% of the time
while true; do curl -s localhost:8080/error >/dev/null; sleep 0.1; done

# HighLatency: /slow takes up to 2 seconds
while true; do curl -s localhost:8080/slow >/dev/null & sleep 0.1; done

# MyappUnavailable: stop the database -> /ready fails -> no ready pod
kubectl -n dev scale statefulset/postgres --replicas=0
# ... wait for the alert, then recover:
kubectl -n dev scale statefulset/postgres --replicas=1
```

Alerts go to `pending` first, then `firing` after the `for` delay (2 to 5
minutes). The alert resolves a few minutes after the traffic is back to normal.
