# Runbook: sample-app availability error budget burn

Alerts: `SampleAppErrorBudgetBurnFast` (page) and `SampleAppErrorBudgetBurnSlow` (ticket).

**What it means:** the blackbox probe of `/healthz` through the sample-app Service is failing often enough to use up the 30-day error budget (0.5%) early. Fast burn means the budget would be gone in about 2 days or less. Slow burn means it would run out before the 30 days end.

## First 5 minutes
1. Are there ready endpoints?
   `kubectl -n sample-app get pods,endpoints sample-app`
2. Why aren't pods ready? Look for readiness failures, image pull errors, OOMKilled, or a Kyverno admission denial.
   `kubectl -n sample-app describe pods`
   `kubectl get events -n sample-app --sort-by=.lastTimestamp | tail -20`
3. Was there a change? Check Argo CD for a sync in the last 30 minutes:
   `kubectl -n argocd get applications`
4. Is the probe itself healthy? If the blackbox exporter is down, `probe_success` disappears instead of going to 0:
   `kubectl -n monitoring get pods -l app.kubernetes.io/name=prometheus-blackbox-exporter`

## Mitigate
- **Bad deploy:** `git revert <commit>` and push. Argo CD rolls back. Don't fix it with `kubectl edit`: self-heal reverts manual changes.
- **Image rejected by Kyverno:** the new image isn't signed by CI on `main`. Check the latest CI run's "Sign image" step.
- **Node problem:** `kubectl cordon <node>` and check the pods reschedule.

## After
Write a postmortem from `docs/postmortems/TEMPLATE.md` if the page fired or more than 10% of the monthly budget was used.
