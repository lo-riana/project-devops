# Vidéo de démo : qui filme quoi

Durée totale : 7 min 30 (le sujet demande entre 5 et 8 minutes).

Chacun enregistre sa partie de son côté, **sans parler**. On assemble ensuite tout au montage, en ajoutant des sous-titres à l'écran. Les sous-titres sont en anglais, comme le reste du projet. Ils sont donnés plus bas pour chaque plan : copiez-les tels quels au montage.

Le sujet demande que la vidéo montre : un run du pipeline, le déploiement, le dashboard, une alerte qui se déclenche et une requête de logs.

## Règles pour tout le monde

- Enregistrez en 1920x1080 et agrandissez le texte du terminal et du navigateur (Ctrl et + deux ou trois fois). Il doit rester lisible une fois la vidéo réduite.
- Fermez les onglets et notifications inutiles. Rien de personnel ne doit apparaître à l'écran (mails, mots de passe, tokens).
- Filmez un peu plus long que prévu. On coupe au montage, et on peut accélérer les attentes (par exemple un rollout ou une alerte qui met 5 minutes à passer en Firing).
- Laissez chaque résultat important 2 à 3 secondes à l'écran, pour qu'on ait le temps de lire le sous-titre.
- Nommez vos fichiers `01-intro.mp4`, `02-pipeline.mp4`, etc., et envoyez-les à la personne qui fait le montage : **à décider**.

## Répartition

| Plan | Durée | Contenu | Qui |
|---|---|---|---|
| 01 | 0:00 à 0:30 | Présentation du projet et schéma d'architecture | Loriana |
| 02 | 0:30 à 1:45 | Pipeline sur GitHub | Loriana |
| 03 | 1:45 à 2:45 | Déploiement : Terraform et kubectl | Nail |
| 04 | 2:45 à 3:45 | Dashboard Grafana et requête Loki | Nail |
| 05 | 3:45 à 6:45 | Incident : alerte en Firing, logs, rollback | Blaina |
| 06 | 6:45 à 7:30 | Postmortem et runbook | Blaina |

Les plans 03, 04 et 05 demandent un cluster local avec l'app déployée (et le monitoring pour 04 et 05). Les plans 01, 02 et 06 se filment dans le navigateur, sans cluster. Loriana fait donc les plans 01 et 02 à la suite.

---

## 01 · Présentation (0:00 à 0:30) · Loriana

À filmer : le README sur GitHub, en descendant jusqu'au schéma d'architecture.

Sous-titres :
- `ST2DCE DevOps project: a Node.js REST API with PostgreSQL, deployed on Kubernetes`
- `Built, tested, scanned and deployed by GitHub Actions; infrastructure in Terraform`
- `Monitored with Prometheus, Grafana and Loki`

---

## 02 · Pipeline (0:30 à 1:45) · Loriana

Pas besoin de cluster, tout se passe sur GitHub.

Préparation : 10 minutes avant, lancer un run dans Actions, puis « CI/CD », puis « Run workflow » sur `main`.

| # | À l'écran | Sous-titre |
|---|---|---|
| 1 | Le graphe du run sur `main` | `Every push to main runs the CI/CD pipeline` |
| 2 | Les jobs `Build and unit tests`, `Lint`, `Dependency and secret scan` | `Unit tests, ESLint and a Trivy scan of the dependencies run in parallel` |
| 3 | L'étape « Image gate » du job image | `The image is scanned with Trivy: any CRITICAL vulnerability fails the pipeline` |
| 4 | Un run rouge dans l'historique (avant de le montrer, vérifier pourquoi il a échoué) | `A failed check stops the pipeline: nothing is pushed or deployed` |
| 5 | Packages, puis `project-devops`, avec le tag | `The image is pushed to GHCR with the commit SHA as its tag` |
| 6 | Le résumé du job `Deploy to dev` | `Automated deployment to dev, followed by a smoke test on /health and /metrics` |
| 7 | Settings, puis Rules, puis « protected main », puis une PR fusionnée avec « Approved » (par exemple la #6) | `main is protected: every change goes through a reviewed pull request` |
| 8 | Une PR avec le check « Preview environment » vert | `Each pull request gets an ephemeral environment, created and destroyed by Terraform` |

---

## 03 · Déploiement (1:45 à 2:45) · Nail

Préparation, avant d'enregistrer, depuis la racine du dépôt :

```bash
terraform -chdir=infra/cluster init && terraform -chdir=infra/cluster apply -auto-approve
terraform -chdir=infra/envs/dev init && terraform -chdir=infra/envs/dev apply -auto-approve
```

Ensuite, déployer l'app comme dans `k8s/README.md` (section « Deploy by hand »), avec l'annotation `change-cause`. Si `k8s/overlays/dev/kustomization.yaml` a été modifié, ne pas le commiter : `git checkout k8s/overlays/dev`.

À taper pendant l'enregistrement :

| # | Commande | Sous-titre |
|---|---|---|
| 1 | `kubectl get nodes` | `A local kind cluster, created by Terraform (infra/cluster)` |
| 2 | `kubectl get ns -l app.kubernetes.io/managed-by=terraform` | `One namespace per environment, created by Terraform (infra/envs)` |
| 3 | `kubectl -n dev get resourcequota,limitrange,secret` | `Terraform also creates the quota, default limits and the app Secret: no password in Git` |
| 4 | `kubectl -n dev get pods -o wide` | `2 replicas of the app and PostgreSQL, with probes and resource limits` |
| 5 | `kubectl -n dev rollout history deployment/myapp` | `Each revision is linked to the commit it was built from` |

---

## 04 · Dashboard et logs (2:45 à 3:45) · Nail

Préparation : `./monitoring/install.sh`, puis générer un peu de trafic (voir la section « Trigger the alerts » de `monitoring/README.md`) pour que les graphiques ne soient pas vides.

| # | À l'écran | Sous-titre |
|---|---|---|
| 1 | Le dashboard des golden signals dans Grafana | `Grafana dashboard: traffic, errors, latency and saturation` |
| 2 | Le panneau SLO | `SLO: 99% of requests succeed` |
| 3 | Explore, avec Loki et la requête `{namespace="dev", app="myapp"} \| json \| status >= 500` | `Centralized logs in Loki: all server errors of the app` |

---

## 05 · Incident (3:45 à 6:45) · Blaina

Suivre la section « How to reproduce the incident » de `docs/incident-timeline.md`. L'alerte met environ 5 minutes à passer en Firing : à accélérer au montage.

| # | À l'écran | Sous-titre |
|---|---|---|
| 1 | Déploiement de la release défectueuse | `A faulty release is deployed: /items starts returning 503` |
| 2 | Le dashboard avec les erreurs qui montent | `The error ratio goes above 10%` |
| 3 | `HighErrorRate` en Pending, puis Firing | `HighErrorRate fires after 5 minutes of errors above 10%` |
| 4 | La requête Loki qui montre la cause | `The logs show the root cause` |
| 5 | `kubectl -n dev rollout undo deployment/myapp` | `Mitigation: roll back to the previous revision` |
| 6 | Le dashboard qui redescend, puis l'alerte inactive | `Errors stop and the alert clears: all clear` |

---

## 06 · Postmortem et runbook (6:45 à 7:30) · Blaina

| # | À l'écran | Sous-titre |
|---|---|---|
| 1 | `docs/postmortem.md` sur GitHub : timeline et 5 Whys | `Blameless postmortem: timeline and root cause (5 Whys)` |
| 2 | Le tableau des actions | `Each action has an owner and a deadline` |
| 3 | `docs/runbook.md` | `Runbook for the likely failure scenarios` |
| 4 | La PR #8 (correctif de readiness) | `Fix: the readiness probe now checks the database query` |

---

## Après la vidéo

Supprimer le cluster local :

```bash
terraform -chdir=infra/cluster destroy -auto-approve
```

Puis effacer les fichiers `terraform.tfstate` qui restent dans `infra/envs/dev` (voir `infra/README.md`).
