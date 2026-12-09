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

## Workflow

`main` is protected. Every change goes through a `feature/<topic>` branch and a pull
request that another member reviews before it is merged.

The full README (architecture diagram, prerequisites, how to run, deploy and destroy)
will be written as the project is built.
