# project-devops

ST2DCE DevOps project: a small application taken from source code to a monitored,
reproducible deployment on Kubernetes, including a documented incident.

## Team

| Member | Requirements |
|---|---|
| Blaina | R3 Docker, R7 Incident, R8 Documentation |
| Nail | R4 Kubernetes, R6 Observability |
| Loriana | R2 CI/CD, R5 Terraform |
| All three | R1 Git and collaboration |

## Repository layout

```
app/            application source code
Dockerfile
.github/workflows/  CI/CD, Terraform and preview pipelines
k8s/            Kubernetes manifests (kustomize)
infra/          Terraform (see infra/README.md)
monitoring/     dashboards, alert rules, Prometheus and Loki config
docs/           architecture, runbook, incident timeline, postmortem
```

## Kubernetes and observability

- Kubernetes manifests: [k8s/README.md](k8s/README.md). kustomize base (Deployment and
  Service `myapp`, StatefulSet `postgres`, ConfigMaps, NetworkPolicy) and one overlay per
  environment. 2 replicas, rolling update with no downtime, liveness `/health`, readiness
  `/ready`, requests and limits, image tag = commit SHA.
- Monitoring: [monitoring/README.md](monitoring/README.md). Prometheus, Grafana dashboard,
  symptom-based alerts, 99% availability SLO, logs in Loki with example queries.
  Install with `./monitoring/install.sh`.

### Hybrid or multi-cloud setup

The manifests contain nothing specific to kind, so the same `k8s/base` runs on any
Kubernetes cluster (EKS, GKE, AKS or on premises). Each cluster gets its own overlay
(namespace, replicas, storage class, ingress) and the Terraform `k8s-env` module is
reused on each cluster. The same image, tagged with the commit SHA, is pulled
everywhere. A managed database can replace the postgres StatefulSet by changing only
`DATABASE_URL`. With several clusters, Argo CD or Flux would apply each overlay from Git,
one secret store (Vault or External Secrets) would feed every cluster, and metrics
and logs would be gathered in one place with a `cluster` label. Details in
[k8s/README.md](k8s/README.md#extending-to-a-hybrid-or-multi-cloud-setup).

## Workflow

`main` is protected. Every change goes through a `feature/<topic>` branch and a pull
request that another member reviews before it is merged.

The full README (architecture diagram, prerequisites, how to run, deploy and destroy)
will be written as the project is built.
