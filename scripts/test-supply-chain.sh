#!/usr/bin/env bash
# Checks that signing and the Kyverno policy behave as expected.
# Usage: scripts/test-supply-chain.sh <signed-tag>
# Needs: cosign, kubectl pointed at a cluster with Kyverno and policies/ applied.
set -euo pipefail
TAG="${1:?usage: $0 <signed-tag>}"
OWNER=saifeezibrahim
IMG="ghcr.io/$OWNER/aks-gitops-sample-app:$TAG"
ID="https://github.com/$OWNER/aks-gitops-platform/.github/workflows/ci.yml@refs/heads/main"
ISS="https://token.actions.githubusercontent.com"
NS=sample-app

echo "1. Signature verifies"
cosign verify --certificate-identity "$ID" --certificate-oidc-issuer "$ISS" "$IMG" >/dev/null && echo "   PASS"

echo "2. SBOM attestation verifies"
cosign verify-attestation --type spdxjson --certificate-identity "$ID" --certificate-oidc-issuer "$ISS" "$IMG" >/dev/null && echo "   PASS"

echo "3. Signed image is admitted and pinned to a digest"
kubectl -n "$NS" delete pod sc-signed --ignore-not-found >/dev/null
kubectl -n "$NS" run sc-signed --image="$IMG" --restart=Never >/dev/null
kubectl -n "$NS" get pod sc-signed -o jsonpath='{.spec.containers[0].image}' | grep -q '@sha256:' && echo "   PASS"
kubectl -n "$NS" delete pod sc-signed >/dev/null

echo "4. Unsigned image is denied"
if kubectl -n "$NS" run sc-unsigned --image="ghcr.io/$OWNER/aks-gitops-sample-app:unsigned" --restart=Never 2>/tmp/sc-deny.txt; then
  echo "   FAIL: unsigned image was admitted"; kubectl -n "$NS" delete pod sc-unsigned >/dev/null; exit 1
else
  grep -q verify-sample-app-signature /tmp/sc-deny.txt && echo "   PASS (denied by policy)"
fi

echo "5. Images outside the pattern are not affected"
kubectl -n "$NS" run sc-other --image=nginx --restart=Never >/dev/null && echo "   PASS (allowed, see README trade-offs)"
kubectl -n "$NS" delete pod sc-other >/dev/null
