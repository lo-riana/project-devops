# CI/CD pipeline

Three GitHub Actions workflows live in `.github/workflows/`.

## CI/CD (`ci.yml`)

Runs on every pull request and on every push to `main`.

| Stage | Job | Fails the pipeline when |
|---|---|---|
| Build and unit tests | `test` | a test fails |
| Static analysis | `lint` | ESLint reports an error |
| Dependency and secret scan | `dependency-scan` | Trivy finds a CRITICAL vulnerability with a fix available, or a secret |
| Image build and scan | `image` | the build fails or Trivy finds a CRITICAL vulnerability in the image |
| Image push | `image` (on `main` only) | the push to GHCR fails |
| Deploy to dev | `deploy-dev` (on `main` only) | the rollout or the smoke test fails |

`image` waits for `test`, `lint` and `dependency-scan`, and `deploy-dev` waits for
`image`, so nothing is pushed or deployed after a failed check. Both Trivy scans
also print HIGH findings without failing, so they show up in the logs.

Pull requests run every stage up to the image scan. They never push an image and
never deploy.

### Image tag

The image is pushed as `ghcr.io/lo-riana/project-devops:<commit SHA>`. There is no
`latest` tag, so a tag always points to the same image. The image also carries the
`org.opencontainers.image.revision` label with the same SHA.

### Deployment to dev

`deploy-dev` runs on `main` after the image is pushed:

1. Terraform creates the kind cluster (`infra/cluster`) and the dev namespace (`infra/envs/dev`).
2. The image is pulled from GHCR by its SHA and loaded into the cluster.
3. `kustomize edit set image` writes the SHA into `k8s/overlays/dev`, then `kubectl apply -k`.
4. The Deployment gets a `kubernetes.io/change-cause` annotation with the commit and
   the run URL, so `kubectl rollout history` shows which commit each revision came from.
5. The job waits for `kubectl rollout status`, then calls `/health` and `/metrics`.

The job summary lists the pods and the rollout history. GitHub has no way to reach
a cluster on our laptops, so the dev cluster only exists for the length of the job.
The deployment steps are the same ones we would run against a long-lived cluster.

## Terraform (`terraform.yml`)

`fmt`, `validate`, `plan` and a Trivy IaC scan. See [infra/README.md](../infra/README.md).

## Preview environment (`preview.yml`)

Creates a `pr-<number>` environment for each pull request, deploys and tests it,
then destroys it. See [infra/README.md](../infra/README.md#ephemeral-environment).

## What the pipeline expects from the rest of the repository

These names are shared between the workflows, Terraform and the Kubernetes
manifests. Changing one of them means changing it everywhere.

| Item | Expected value |
|---|---|
| Application code | `app/`, with `package.json`, `package-lock.json`, `npm test` and `npm run lint` |
| Dockerfile | at the repository root, build context `.` |
| Image name in `k8s/base` | `ghcr.io/lo-riana/project-devops` |
| Deployment and Service | both named `myapp`, Service on port 80 |
| Endpoints | `/health` returns 200, `/metrics` exposes `http_requests_total` |
| Secret | `myapp-secret` with keys `API_KEY`, `POSTGRES_PASSWORD`, `DATABASE_URL` (created by Terraform, not by kustomize) |
| Dev overlay | `k8s/overlays/dev`, namespace `dev` |
