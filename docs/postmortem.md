# Postmortem: `/items` returns 503 after release `da1b37a`

**Date:** 2026-12-15 | **Status:** Resolved (mitigated by rollback; permanent fixes tracked below) | **Severity:** SEV-2 | **Incident lead:** Jemima

This postmortem is blameless. It looks at how the system, the tests and the process let the problem through, not at who wrote the change. The incident was injected on purpose for the ST2DCE exercise, in the `dev` environment with synthetic traffic, and was handled as if it were real. See the [timeline](incident-timeline.md) for the minute-by-minute record and the screenshots.

## Summary

At 06:47 (CET) a release containing a broken SQL query was deployed. The query selected a column that does not exist (`created_on` instead of `created_at`). For about 10 minutes every `GET /items` call failed with `503 database unavailable`, while Kubernetes considered both pods healthy. The `HighErrorRate` alert fired at about 06:54. The release was rolled back at 06:56:41 and service was restored at 06:57:44. No data was lost.

## Impact

- `GET /items`: 100 % of requests failed for about 10 minutes (06:47 to 06:57).
- All traffic combined: about 50 % of requests failed (the synthetic traffic mixes `/items` and `/version`), peak 5-minute error ratio 0.4999.
- `/health`, `/ready`, `/version` and `/metrics` kept answering normally.
- The 99 % availability SLO was breached. On the dashboard the error budget shows as fully consumed (about -2981 %), but that figure is exaggerated: the SLO window is 30 days and the platform only had about 35 minutes of history.
- No users were affected (dev environment). No data was lost or corrupted.

## Detection

- Metrics: the dashboard showed the 5xx ratio climbing from about 06:48.
- Alert: `HighErrorRate` (5xx ratio above 10 % for 5 minutes, critical) was Pending at about 06:49 and Firing at about 06:54. It carries a link to the right runbook section.
- Logs: Loki showed the exact error (`column "created_on" does not exist`) within seconds of the first failures.
- No probe detected the problem. Liveness and readiness stayed green during the whole incident.

## Root cause

The release changed the `GET /items` query to select a column that does not exist. Three safety nets that should have stopped it each had a gap:

1. The unit tests mock the database module, so no test ever runs the SQL against a real PostgreSQL.
2. The readiness probe (`/ready`) only ran `SELECT 1`. It proved the database was reachable, not that the application could serve its main feature, so the new pods became Ready and replaced the healthy ones.
3. Nothing checks the application after a deployment (no smoke test on `/items`, no automatic rollback).

## 5 Whys

1. **Why did users get 503 on `/items`?** The SQL query referenced a column that does not exist, PostgreSQL returned an error and the API answered 503.
2. **Why did the broken query reach the cluster?** The tests mock the database layer, so they pass whatever the SQL says. The CI pipeline has no integration test against a real database, so it would not have caught it either. (In this exercise the image was deployed by hand to the local cluster, but the same gap exists in the pipeline.)
3. **Why did Kubernetes replace healthy pods with broken ones?** The readiness probe only ran `SELECT 1`. The new pods reported Ready, so the rolling update (`maxUnavailable: 0`) considered the release healthy and removed the old pods.
4. **Why was nothing checking the feature after the rollout?** The pipeline deploys and stops at "rollout finished". There is no post-deploy smoke test and no automatic rollback when a check fails.
5. **Why did we design health checks and tests this way?** We designed them to verify connectivity and mocked behaviour, and we never asked "what would a broken release look like, and which check would see it?". The test and probe strategy covers the happy path of each component in isolation, not the real query path end to end.

**Contributing factor:** the API returns "database unavailable" for any database error, including a plain bad query. The message points investigators at the database when the database is fine. The application logs did contain the real cause, which kept diagnosis short.

## What went well

- The alert fired on user-facing symptoms, and its runbook link pointed to the right section.
- Structured JSON logs and Loki made the root cause visible within minutes.
- `kubectl rollout history` and `rollout undo` made the rollback a single, safe command (about one minute), with no data impact since the release changed no schema.
- Change-cause annotations on the Deployment showed immediately which commit was running.

## What went wrong

- Liveness and readiness probes gave a false sense of safety during a total failure of the main feature.
- The alert needed about 5 minutes of errors to fire, so the first 5 minutes relied on someone looking at the dashboard.
- The error message hid the real nature of the failure.
- The rollback was delayed by about 2 minutes to collect evidence. This was deliberate for the exercise and should not happen in a real incident.

## Where we got lucky

- The release did not change the database schema, so the rollback was clean. A breaking migration would have made rollback much harder.
- The failure was confined to one endpoint and one environment.

## Action items

Owners are proposed and need to be confirmed by each person.

| # | Action | Type | Owner | Deadline | Status |
|---|---|---|---|---|---|
| 1 | Make `/ready` run the same query and columns as `/items` (deep readiness), with a unit test. With `maxUnavailable: 0`, a release like this one would no longer be marked Ready and the rollout would stall with the old pods still serving. | Prevent | Jemima | 2026-12-15 | PR #8 in review |
| 2 | Add an integration test job in CI that runs the database tests against a real PostgreSQL service container. | Prevent | Loriana | 2026-12-22 | To do |
| 3 | Add a post-deploy smoke test (`GET /items` must return 200) to the deploy job, and run `kubectl rollout undo` if it fails. | Detect and mitigate | Loriana | 2026-12-22 | To do |
| 4 | Return 500 for query errors and keep 503 only for connection errors, with a distinct log message for each. | Detect | Jemima | 2026-12-18 | To do |
| 5 | Set `progressDeadlineSeconds` on the Deployment and add a per-route error-ratio alert for `/items`, with a shorter `for` duration for the critical alert. | Detect | Nail | 2026-12-22 | To do |
| 6 | Update the runbook (scenario 2) with the lessons from this incident and the Loki queries used. | Document | Jemima | 2026-12-15 | Done in the documentation PR |

## Lessons learned

- A health check should prove that the application can do its job, not only that its dependencies answer.
- Mocking the database makes tests fast but blind to the most common database failures (wrong column, missing table, bad migration). At least one test path must hit a real database.
- Alerts on user-facing symptoms (error ratio) are what caught this incident, as intended in the monitoring design. Probe-based signals alone would have missed it.
- Good structured logs turn diagnosis into a matter of minutes.
