# Infrastructure (Terraform)

Terraform builds everything the application runs on: a local Kubernetes cluster
(kind), one namespace per environment, and the supporting resources in each
namespace. The application itself is deployed by the CI/CD pipeline with kustomize.

## Layout

```
infra/
  cluster/            kind cluster (tehcyx/kind provider)
  modules/k8s-env/    namespace + ResourceQuota + LimitRange + app Secret
  envs/dev/           dev namespace
  envs/staging/       staging namespace
  envs/prod/          prod namespace
  preview/            ephemeral pr-<number> namespace for pull requests
```

Each folder under `envs/` and `preview/` is a separate root module with its own
state, so destroying one environment cannot touch another.

The `k8s-env` module creates, for one environment:

- the namespace, labelled with `env`, `owner` and `app.kubernetes.io/managed-by=terraform`
- a ResourceQuota that caps pods, CPU and memory
- a LimitRange that gives default requests and limits to containers that declare none
- the `myapp-secret` Secret with a random `API_KEY`, a random `POSTGRES_PASSWORD` and the
  matching `DATABASE_URL` (`postgres://myapp:<password>@postgres:5432/myapp`)

Terraform generates the API key, so it is never written in the repository. It is
stored in the Terraform state and in the cluster, and nowhere else.

## Prerequisites

- Docker
- Terraform 1.6 or later
- kind and kubectl

## Variables and outputs

| Stack | Main variables | Outputs |
|---|---|---|
| `cluster` | `cluster_name` (default `project-devops`), `node_image`, `worker_count`, `kubeconfig_path` | `kube_context`, `endpoint`, `kubeconfig_path` |
| `envs/*` | `kube_context` (default `kind-project-devops`), `kubeconfig_path`, `owner` | `namespace`, `secret_name` |
| `preview` | `pr_number` (required), `expires`, `owner`, `kube_context` | `namespace` |

Every variable has a default except `pr_number`, so no `.tfvars` file is needed.
Files named `*.secret.tfvars` or `secrets.auto.tfvars` are git-ignored if you ever
need to pass a secret value.

## State

The state is local, on purpose. The cluster is a kind cluster that lives on one
machine (a laptop or a CI runner), so a shared remote state would point at a
cluster that nobody else can reach.

- Each root module uses `backend "local"`, so the state is `terraform.tfstate` in
  that folder.
- Preview environments use one state file per pull request:
  `infra/preview/state/pr-<number>.tfstate`.
- All state files are git-ignored, because they contain the generated API keys.
- In CI the state lives on the runner and disappears with it, after `terraform destroy`.

With a cloud cluster (EKS, GKE, AKS) we would switch to a remote backend with
locking, for example an S3 bucket with a DynamoDB table, or a GCS bucket. Only the
`backend` block changes; the modules stay the same.

## Run it locally

Create the cluster:

```bash
terraform -chdir=infra/cluster init
terraform -chdir=infra/cluster apply
```

Create the dev namespace (same commands for `staging` and `prod`):

```bash
terraform -chdir=infra/envs/dev init
terraform -chdir=infra/envs/dev apply
```

Check the result:

```bash
kubectl get ns -l app.kubernetes.io/managed-by=terraform
kubectl -n dev get resourcequota,limitrange,secret
```

## Ephemeral environment

A preview environment is a `pr-<number>` namespace with a small quota and an
`expires` label. The `Preview environment` workflow runs on every pull request. It
creates a kind cluster, creates the namespace with Terraform, deploys the image
built from the pull request, runs a smoke test on `/health` and `/metrics`, and
then destroys the namespace and the cluster. The destroy step runs even when an
earlier step fails.

To do the same by hand for pull request 42:

```bash
terraform -chdir=infra/preview init -backend-config="path=state/pr-42.tfstate"
terraform -chdir=infra/preview apply -var="pr_number=42" -var="expires=2026-12-31"
terraform -chdir=infra/preview destroy -var="pr_number=42"
```

Running `init -reconfigure` with another `path` switches to another pull request.

## Destroy everything

Destroy the environments first, then the cluster:

```bash
terraform -chdir=infra/envs/prod destroy
terraform -chdir=infra/envs/staging destroy
terraform -chdir=infra/envs/dev destroy
terraform -chdir=infra/cluster destroy
```

`terraform -chdir=infra/cluster destroy` alone also works: deleting the kind
cluster deletes every namespace in it. The environment state files are then out of
date, so delete them before the next `apply`.

## Checks in the pipeline

The `Terraform` workflow runs on pull requests and on `main` when `infra/` changes:

1. `terraform fmt -check` and `terraform validate` on every root module
2. `terraform plan` on the cluster, then on dev, staging and prod (the plans are
   uploaded as a build artifact)
3. a Trivy scan of the Terraform code that fails on HIGH or CRITICAL findings
