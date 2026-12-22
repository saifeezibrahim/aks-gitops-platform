# aks-gitops-platform

![Terraform](https://img.shields.io/badge/Terraform-844FBA?logo=terraform&logoColor=white)
![AKS](https://img.shields.io/badge/Azure_AKS-0078D4?logo=microsoftazure&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo_CD-EF7B4D?logo=argo&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-0F1689?logo=helm&logoColor=white)
![Trivy](https://img.shields.io/badge/Trivy-1904DA?logo=aquasecurity&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?logo=prometheus&logoColor=white)

A small, complete platform on Azure Kubernetes Service: **Terraform** builds the cluster, **Argo CD** deploys everything from Git, the app reads its secret from **Azure Key Vault** with **Workload Identity** (no stored credentials), **GitHub Actions** scans every change with **Trivy** and **SonarQube**, and **Prometheus/Grafana** watch it.

> This is a personal portfolio and reference project. It is not code from an employer. It uses the same patterns I work with day to day, at a size one person can run for a few hours and then delete.

## Architecture

```mermaid
flowchart LR
    dev([git push]) --> gh[GitHub repo]
    gh --> ci[GitHub Actions<br/>fmt · validate · helm lint<br/>Trivy config + image scan<br/>SonarQube]
    ci -- image --> ghcr[(GHCR)]
    ci -- "commit new image tag" --> gh
    subgraph Azure
      subgraph AKS["AKS (Azure CNI overlay, Calico)"]
        argo[Argo CD] --> mon[kube-prometheus-stack<br/>Prometheus · Grafana · Alertmanager]
        argo --> app[sample-app<br/>non-root · read-only FS<br/>NetworkPolicy]
        app -- "CSI driver + Workload Identity" --> kv
      end
      kv[(Key Vault<br/>network: deny by default)]
    end
    gh -- "pull (GitOps)" --> argo
    ghcr -- pull --> app
```

**The flow:** a push builds and scans the image. If it passes, CI pushes it and writes the new tag into `charts/sample-app/values.yaml`. Argo CD sees the change in Git and rolls it out. CI never holds cluster credentials.

## What's in the repo

| Path | What it does |
|---|---|
| `terraform/network.tf` | Resource group, VNet, AKS subnet with a Key Vault service endpoint |
| `terraform/aks.tf` | AKS: Free tier, OIDC issuer + Workload Identity, Azure CNI overlay with Calico network policy, Key Vault CSI driver, API server limited to your IP |
| `terraform/keyvault.tf` | Key Vault with RBAC and a deny-by-default firewall, plus one demo secret |
| `terraform/identity.tf` | Managed identity for the app, federated with the app's Kubernetes service account, with read-only "Key Vault Secrets User" |
| `gitops/root-app.yaml` | Argo CD "app of apps" root |
| `gitops/apps/` | Argo CD Applications: kube-prometheus-stack (wave 0) and sample-app (wave 1) |
| `charts/sample-app/` | Helm chart: hardened Deployment, Service, NetworkPolicy, SecretProviderClass, PrometheusRule alerts |
| `app/` | Static page on unprivileged nginx (port 8080, UID 101) |
| `.github/workflows/ci.yml` | The pipeline described above |
| `scripts/` | Argo CD bootstrap and Terraform-output-to-Helm-values helper |

## Run it

**You need:** an Azure subscription, Azure CLI (`az login`), Terraform >= 1.6, kubectl, Helm.

```bash
# 0. Fork this repo, then change repoURL in gitops/*.yaml to your fork
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # put your IP in admin_ip_cidrs

# 1. Infrastructure (about 10 minutes)
make init plan apply
make kubeconfig

# 2. Point the chart at the new identity and vault, and commit
make values
git add charts/sample-app/values-azure.yaml && git commit -m "Set Azure IDs" && git push

# 3. Hand over to GitOps
make bootstrap
make status
```

The first CI run on `main` publishes the image to GHCR. Set that package to **public** (GitHub → Packages → Package settings) so AKS can pull it without a pull secret.

## Check that it works

```bash
# Argo CD shows both apps Synced and Healthy
kubectl -n argocd get applications

# The secret arrived from Key Vault as a file, without any credential in the cluster
kubectl -n sample-app exec deploy/sample-app -- cat /mnt/secrets/app-message

# The app
kubectl -n sample-app port-forward svc/sample-app 8080:80      # http://localhost:8080

# Grafana (user admin; password in the secret)
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80   # http://localhost:3000
```

Try the GitOps loop: change `replicaCount` in `charts/sample-app/values.yaml`, push, and watch Argo CD apply it. Then `kubectl scale` the deployment by hand and watch self-heal put it back.

## Supply chain security

Every image built on `main` is signed with **cosign keyless signing** (GitHub OIDC to Sigstore, so there is no private key to store or rotate), and an **SPDX SBOM** is attached to the image as a signed attestation. **Kyverno** only admits `sample-app` pods whose image was signed by this repo's `ci.yml` on `main`, and pins each pod to the verified digest.

| Piece | Where |
|---|---|
| Sign + SBOM attestation | `.github/workflows/ci.yml`, job `image` |
| Kyverno install and policy sync | `gitops/apps/kyverno.yaml` (wave 0 and 1, before the app in wave 2) |
| Policy | `policies/verify-sample-app-signature.yaml` |
| Checks | `scripts/test-supply-chain.sh <tag>` |

Verify an image by hand:

```bash
cosign verify \
  --certificate-identity "https://github.com/saifeezibrahim/aks-gitops-platform/.github/workflows/ci.yml@refs/heads/main" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  ghcr.io/saifeezibrahim/aks-gitops-sample-app:<tag>
```

### Results

| Test | Result |
|---|---|
| Signed image from `main` | <!-- fill in after running the test script --> |
| Unsigned image | |
| Image outside the policy pattern | |
| Argo CD stays Synced with the policy on | |

### Trade-offs

- Keyless signing depends on the public Sigstore services (Fulcio, Rekor) and writes a public log entry. An air-gapped or regulated environment would run its own Sigstore or sign with a KMS key.
- The policy covers one image pattern. Production would apply to all namespaces with an allow-list of trusted registries.
- The policy matches Pods only (`autogen-controllers: none`), so Kyverno does not rewrite Deployments and fight Argo CD self-heal.
- If Kyverno is down, its webhook fails closed for matched pods: new sample-app pods can't start until it recovers.

## SLOs and alerting

| SLO | Objective | Window | SLI |
|---|---|---|---|
| Availability | 99.5% | 30 days | Blackbox probe of `/healthz` through the Service, every 15s |

The error budget is 0.5%, about 216 minutes of full outage per 30 days. Alerts are **multi-window, multi-burn-rate** (Google SRE Workbook, "Alerting on SLOs"), not fixed thresholds:

| Alert | Fires when | Severity | Route |
|---|---|---|---|
| `SampleAppErrorBudgetBurnFast` | 1h and 5m error ratio above 14.4× budget, or 6h and 30m above 6× | critical | page |
| `SampleAppErrorBudgetBurnSlow` | 1d and 2h above 3×, or 3d and 6h above 1× | warning | ticket |

Each alert links to the [runbook](docs/runbooks/sample-app-availability.md). The short window in each pair makes the alert stop soon after the service recovers.

| Piece | Where |
|---|---|
| Probe (SLI source) | `charts/sample-app/templates/probe.yaml`, blackbox exporter in `gitops/apps/blackbox.yaml` |
| Recording and alert rules | `charts/sample-app/files/slo-rules.yaml` |
| Rule unit tests (promtool, run in CI) | `tests/slo-rules.test.yaml` |
| Alertmanager routing | `gitops/apps/monitoring.yaml` |

Run it locally on kind:

```bash
scripts/kind-up.sh
```

### Staged outage

<!-- Fill in after running it: kubectl -n sample-app scale deploy sample-app --replicas=0, wait ~10 min, scale back to 2. -->
| | Result |
|---|---|
| Page fired after | |
| Ticket fired after | |
| Budget used | |
| Postmortem | |

### Trade-offs

- A synthetic probe is cheap and needs no ingress, but one probe isn't real user traffic. A request-based SLI (success ratio and p95 latency from an ingress or gateway) is the next step.
- 99.5% is a lab number. In production the objective comes from what users need and from the SLOs of the dependencies.
- Rules are written by hand rather than generated (for example with Sloth) so each one is easy to read. promtool unit tests in CI prove the alerts fire when they should.
- On AKS, Argo CD self-heal undoes a manual `kubectl scale`, so stage outages through Git instead.

## Terraform tests and guardrails

The Terraform is tested on every pull request **without an Azure account**: `terraform test` runs plan-only tests against a mocked `azurerm` provider, so it costs nothing and needs no credentials in CI.

| Check | What it proves |
|---|---|
| `terraform/tests/plan.tftest.hcl` → `security_baseline` | API server limited to `admin_ip_cidrs`, Workload Identity and RBAC on, Calico network policy, Key Vault deny-by-default with RBAC, app identity read-only and trusted only for the sample-app service account |
| `rejects_*` runs | Bad input fails at plan time: invalid prefix, IP without a mask, `0.0.0.0/0`, empty admin list, too many nodes |
| `tflint` with the azurerm ruleset | Provider-specific mistakes (invalid SKUs, deprecated arguments) and Terraform style rules |

Run locally:

```bash
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform test
cd terraform && tflint --init && tflint
```

**Why mock the provider:** a plan against real Azure needs credentials in CI and still doesn't prove much more for these checks, which are about what the configuration asks for. What mocks can't catch, such as quota limits, region availability or Azure Policy denials, only shows up in a real `apply`.

## Clean up

```bash
make destroy
```

Two small VMs, a load balancer and Key Vault cost money while they exist. Destroy the lab when you're done.

## Design decisions

| Decision | Why |
|---|---|
| Workload Identity instead of a client secret | Nothing to leak or rotate. The pod's service account token is exchanged for an Entra ID token. |
| Key Vault CSI driver mounting a file | The secret never lands in Git or in a Kubernetes Secret object. |
| Key Vault firewall: deny + AKS subnet service endpoint | Only the cluster and the admin's IP can reach the vault. |
| API server authorized IP ranges | Cheaper than a private cluster for a lab, still not open to the internet. |
| GitOps with Argo CD; CI only commits a tag | Git is the single record of what runs. CI has no cluster access. |
| Trivy gates on HIGH/CRITICAL | Blocks fixable vulnerabilities and misconfigurations before they ship. |
| Hardened pod spec + NetworkPolicy | Non-root, read-only root filesystem, all capabilities dropped, seccomp RuntimeDefault, ingress only on 8080. |

## Production gaps (deliberate, to keep the lab small)

- Local Terraform state. Production would use the `azurerm` backend with state locking.
- Single node pool. Production would split system and user pools across availability zones.
- No ingress controller or TLS. Access is by `port-forward`.
- Argo CD uses the default project and admin login. Production would use SSO and scoped AppProjects.
- Key Vault purge protection is off so `destroy` cleans up fully.
