#!/usr/bin/env bash
# Local lab on kind: kube-prometheus-stack, blackbox exporter and sample-app, using the same
# chart versions and values as the Argo CD Applications in gitops/apps/.
# Needs: docker, kind, kubectl, helm, yq (mikefarah). Tear down: kind delete cluster --name slo-lab
set -euo pipefail
cd "$(dirname "$0")/.."

app_field() { yq "$2" "gitops/apps/$1.yaml"; }

kind create cluster --name slo-lab
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

values=$(mktemp)
app_field monitoring '.spec.source.helm.valuesObject' > "$values"
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version "$(app_field monitoring '.spec.source.targetRevision')" \
  -n monitoring --create-namespace -f "$values" --wait --timeout 10m

helm upgrade --install blackbox prometheus-community/prometheus-blackbox-exporter \
  --version "$(app_field blackbox '.spec.source.targetRevision')" \
  -n monitoring --wait

helm upgrade --install sample-app charts/sample-app -n sample-app --create-namespace \
  -f charts/sample-app/values-kind.yaml --wait

cat <<'MSG'
Ready. In separate terminals:
  kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090     # Prometheus
  kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093   # Alertmanager
Check the SLI: probe_success{job="sample-app-probe"} should be 1 within a minute.
MSG
