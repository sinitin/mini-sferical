# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this project is

Mini Sferical is a **multi-tenant EKS platform demo** (phase 1) built for interview prep around a Sferical-style shared AI platform. It provisions:
- An EKS cluster + VPC via Terraform (`infra/`)
- Two fictional tenants (`pharma`, `bank`) managed entirely through GitOps (`gitops/`)
- Layered tenant isolation: RBAC, default-deny NetworkPolicy, Kyverno admission policies, and ResourceQuota
- An automated isolation test that proves all four layers work

Phase 2 (not yet built) will add GPU nodes, GPU Operator, KAI Scheduler, vLLM, LiteLLM, and monitoring.

## Key commands

### Infra (Terraform)
```bash
cd infra
terraform init
terraform plan
terraform apply

# Get kubectl configured as admin after apply:
$(terraform output -raw configure_kubectl)

# Get tenant kubectl contexts (pharma + bank):
terraform output tenant_kubeconfig_commands
# Run the printed commands
```

### GitOps bootstrap (once after apply)
```bash
# From repo root – this is the only manual kubectl apply:
kubectl apply -f gitops/root-app.yaml
kubectl -n argocd get applications -w   # wait for all to be Synced + Healthy
```

### Argo CD UI
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8080:443
# Browse https://localhost:8080  user: admin
```

### Isolation test
```bash
# Requires kubectl contexts named "pharma" and "bank" (see terraform output above)
./scripts/isolation-test.sh   # all 7 checks should PASS
```

### Point GitOps at a new repo URL
```bash
./scripts/set-repo-url.sh https://github.com/<your-username>/mini-sferical.git
```

## Architecture

### Infra layer (`infra/`)
Terraform modules: VPC (private subnets + NAT gateway), EKS with VPC CNI network policy enforcement enabled, two node groups (`system` on `t3.large`; `gpu` on `g6.xlarge` spot, tainted, kept at size 0), one IAM role per tenant mapped to a Kubernetes group (`tenant:<name>:developers`) via EKS access entries, and Argo CD installed via Helm. Terraform manages only infrastructure; everything inside the cluster is managed by Argo CD.

### GitOps layer (`gitops/`)
Single entry point: `root-app.yaml` is an Argo CD *app of apps* applied once by hand. It creates three child apps:
- **`kyverno`** – installs the Kyverno admission controller
- **`policies`** – applies `ClusterPolicy` manifests from `gitops/policies/`
- **`tenants`** – an `ApplicationSet` that generates one Argo CD app per file in `gitops/tenants/`, each rendering the `gitops/charts/tenant/` Helm chart

### Tenant Helm chart (`gitops/charts/tenant/`)
One chart, parameterised per tenant via a values file in `gitops/tenants/<name>.yaml`. Renders:
- `namespace.yaml` – namespace with pod-security baseline label and `sferical.io/` labels
- `quota.yaml` – `ResourceQuota` + `LimitRange`
- `networkpolicy.yaml` – default-deny ingress/egress with allow-same-namespace exception
- `rbac.yaml` – `RoleBinding` granting `edit` to the tenant's IAM-mapped Kubernetes group
- `demo-app.yaml` – small `hello` web server used by the isolation test

### Admission policies (`gitops/policies/`)
Two `ClusterPolicy` resources enforced by Kyverno:
- `disallow-privileged.yaml` – blocks `securityContext.privileged: true`
- `restrict-registries.yaml` – allow-list for container image registries (only `public.ecr.aws` permitted by default)

## Adding a tenant

1. Copy `gitops/tenants/bank.yaml` → `gitops/tenants/<name>.yaml`, update `name`, `displayName`, and quotas.
2. Add `"<name>"` to the `tenants` list in `infra/variables.tf`.
3. Commit, push, open PR, merge.
4. Run `terraform apply` in `infra/` for the IAM role + access entry. Argo CD picks up the namespace/quota/RBAC/policies automatically within ~3 minutes.

## Teardown

```bash
kubectl delete -f gitops/root-app.yaml   # let Argo CD clean up first
cd infra && terraform destroy
# If destroy stalls on VPC, wait a few minutes and re-run
```

## Cost

~USD 7–10/day while running (EKS control plane + 1 NAT gateway + 2 × t3.large). Run `terraform destroy` when done.
