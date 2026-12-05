# Mini Sferical: a multi-tenant Kubernetes platform (phase 1)

A small version of a shared AI platform: an EKS cluster built with Terraform, managed through GitOps with Argo CD, and two isolated tenants ("pharma" and "bank") defined as code.

**Phase 1 (this repo):** infrastructure as code, GitOps, tenants as code, and an automated isolation test.
**Phase 2 (later):** GPU nodes, GPU Operator, KAI Scheduler, vLLM, LiteLLM gateway, OpenCode and monitoring.

```
mini-sferical/
├── infra/                    Terraform: VPC, EKS, GPU node pool (size 0), tenant IAM roles, Argo CD
├── gitops/
│   ├── root-app.yaml         The one manifest you apply by hand (app of apps)
│   ├── apps/                 Argo CD apps: Kyverno, policies, tenants (ApplicationSet)
│   ├── policies/             Kyverno guardrails: no privileged pods, approved registries only
│   ├── charts/tenant/        Helm chart: namespace, quota, network isolation, RBAC, demo app
│   └── tenants/              One file per tenant. New tenant = new file in a pull request
└── scripts/
    ├── set-repo-url.sh       Points the GitOps files at your GitHub repo
    └── isolation-test.sh     Proves tenants can't see or reach each other
```

---

## Before you start (about 15 minutes)

1. **Tools on your laptop:** AWS CLI v2, Terraform 1.6 or later, kubectl, git.
2. **AWS access:** `aws sts get-caller-identity` should show your account. Use an IAM user or SSO role with admin rights in a sandbox account. Don't use the root user.
3. **Set a budget alert** in AWS Billing (for example USD 50 per month), so a forgotten cluster doesn't surprise you.
4. **Pick a Kubernetes version** in standard support. Extended support costs much more:
   ```bash
   aws eks describe-cluster-versions --region eu-north-1 \
     --query 'clusterVersions[?status==`STANDARD_SUPPORT`].clusterVersion'
   ```
   If `1.35` isn't in the list, set `kubernetes_version` to one that is (step 2).
5. **For phase 2 only, request GPU quota now**, because approval can take a day or more. In Service Quotas → Amazon EC2, request vCPUs for *All G and VT Spot Instance Requests* in eu-north-1. Four vCPUs is enough for one `g6.xlarge`. Check that the instance type exists in Stockholm:
   ```bash
   aws ec2 describe-instance-type-offerings --region eu-north-1 \
     --filters Name=instance-type,Values=g6.xlarge,g5.xlarge --query 'InstanceTypeOfferings[].InstanceType'
   ```

**Cost while running:** roughly USD 7–10 per day for the EKS control plane, one NAT gateway and two `t3.large` nodes. Run `terraform destroy` when you're done for the day (step 9). Rebuilding takes about 20 minutes.

---

## Step 1: Put the code in your own GitHub repo

Argo CD pulls from Git, so the repo has to live on GitHub (or another Git host).

```bash
# Create an empty repo called mini-sferical on GitHub first, then:
cd mini-sferical
./scripts/set-repo-url.sh https://github.com/<your-username>/mini-sferical.git
git init -b main
git add .
git commit -m "Mini Sferical phase 1"
git remote add origin https://github.com/<your-username>/mini-sferical.git
git push -u origin main
```

A **public** repo is simplest, since it contains no secrets. For a **private** repo, give Argo CD a read-only GitHub token after step 4:
```bash
kubectl -n argocd create secret generic repo-mini-sferical \
  --from-literal=type=git \
  --from-literal=url=https://github.com/<your-username>/mini-sferical.git \
  --from-literal=username=<your-username> \
  --from-literal=password=<fine-grained-token-with-read-access>
kubectl -n argocd label secret repo-mini-sferical argocd.argoproj.io/secret-type=repository
```

## Step 2: Create the cluster with Terraform (about 20 minutes)

```bash
cd infra
# Optional: override defaults
cat > terraform.tfvars <<EOF
kubernetes_version = "1.35"
EOF

terraform init
terraform plan      # read it: VPC, EKS, 2 node groups (GPU at size 0), 2 IAM roles, Argo CD
terraform apply
```

**What you're building, and why:**
- **VPC** with private subnets for nodes and one NAT gateway (cheap for a lab; production would use one per availability zone).
- **EKS** with the VPC CNI's **network policy enforcement turned on**. Without it, NetworkPolicies are silently ignored.
- **Two node groups:** `system` for everything in phase 1, and `gpu` (spot, NVIDIA AMI, tainted) kept at size 0 until phase 2.
- **One IAM role per tenant,** mapped through an EKS *access entry* to a Kubernetes group such as `tenant:pharma:developers`. This is how a partner's identity reaches the cluster.
- **Argo CD** installed with Helm. From here on, Git is in charge.

## Step 3: Connect kubectl as admin

```bash
$(terraform output -raw configure_kubectl)
kubectl get nodes            # two Ready nodes
kubectl -n argocd get pods   # Argo CD running
```

## Step 4: Hand control to GitOps

```bash
cd ..
kubectl apply -f gitops/root-app.yaml
kubectl -n argocd get applications -w
```

Within a few minutes you should see `root`, `kyverno`, `policies`, `tenant-pharma` and `tenant-bank`, all **Synced** and **Healthy**. The policies app may retry a couple of times while Kyverno starts. That's expected.

**Open the Argo CD UI** (optional, but good for screenshots and the demo):
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8080:443
# Browse to https://localhost:8080, user: admin
```

## Step 5: Look at what a tenant got

```bash
kubectl get ns -l sferical.io/tenant-managed=true
kubectl -n pharma get resourcequota,limitrange,networkpolicy,rolebinding,pods
kubectl describe resourcequota -n bank
kubectl get clusterpolicies
```

Each tenant has its own namespace, a quota, default-deny networking, edit rights for its own developer group only, and a small `hello` web server used by the isolation test.

## Step 6: Become a tenant developer and run the isolation test

```bash
cd infra
terraform output tenant_kubeconfig_commands
# Run the two commands it prints. They create kubectl contexts called "pharma" and "bank".
cd ..
kubectl config use-context admin

chmod +x scripts/*.sh
./scripts/isolation-test.sh
```

All seven checks should print **PASS**:
1. Pharma can't list pods in Bank's namespace (RBAC).
2. Pharma can work in its own namespace.
3. A Bank pod can't reach Pharma's service (NetworkPolicy).
4. A Bank pod *can* reach Bank's own service. This proves the policy is selective, not just broken networking.
5. A privileged container is rejected (Pod Security and Kyverno).
6. An image from an unapproved registry is rejected (Kyverno).
7. Bank can't exceed its CPU quota (ResourceQuota).

## Step 7: Onboard a third tenant with a pull request

This is the "onboarding is a pull request, not a project" story from your interview prep.

1. Create a branch and add `gitops/tenants/telecom.yaml` (copy `bank.yaml`, change `name` and the quota).
2. Add `"telecom"` to the `tenants` list in `infra/variables.tf` (or `terraform.tfvars`). That gives the tenant an IAM role and access entry.
3. Open a pull request, review it, and merge.
4. `terraform apply` in `infra/` for the IAM part. Argo CD picks up the namespace, quota, policies and RBAC by itself within about three minutes.

*Interview point:* in a real platform you'd fold step 4 into the same pipeline (Terraform in CI, or Crossplane), so one merged PR does everything. Be ready to say that.

## Step 8: Change a quota through Git

Edit `quota.cpu` in `gitops/tenants/bank.yaml`, commit, push, and watch Argo CD apply it:
```bash
kubectl describe resourcequota -n bank
```
Then try a manual change (`kubectl edit resourcequota -n bank tenant-quota`). Argo CD's *self-heal* reverts it. Git is the source of truth.

## Step 9: Tear it down

```bash
kubectl delete -f gitops/root-app.yaml   # let Argo CD remove what it created
cd infra && terraform destroy
```

If `destroy` gets stuck on the VPC, wait a few minutes (load balancer network interfaces take time to disappear) and run it again.

---

## Troubleshooting

| Symptom | What to check |
|---|---|
| `tenant-*` apps never appear | `kubectl -n argocd describe applicationset tenants`. Usually the repo URL is still the placeholder or the repo is private without a secret. |
| Kyverno app fails with "annotation too long" | `ServerSideApply=true` must be in `gitops/apps/kyverno.yaml` (it is by default). |
| Policies app shows "no matches for kind ClusterPolicy" | Kyverno isn't ready yet. It retries automatically for about five minutes. |
| Isolation test check 3 FAILS | Network policy enforcement isn't on. Check that the `vpc-cni` add-on has `enableNetworkPolicy: "true"`, and that `aws-network-policy-agent` containers run in the `aws-node` pods. |
| `error: You must be logged in` with a tenant context | The access entry or IAM role is missing. Re-run `terraform apply` and the kubeconfig command. |
| Terraform: unsupported Kubernetes version | Pick a version from the command in "Before you start". |

## What you can say in the interview

- "I built a multi-tenant EKS platform as code: Terraform for the infrastructure, Argo CD for everything inside the cluster."
- "Tenants are defined as files in Git. Onboarding a partner is a pull request that creates the namespace, quota, network isolation, guardrails and access mapping."
- "Isolation is layered: identity and RBAC, default-deny networking, admission policies, and quotas. I have an automated test that proves it."
- "The same structure maps onto Sferical One: swap EKS for bare-metal Kubernetes, the namespace quota for Run:ai projects, and the allow-list for an internal registry mirror."

## Next: phase 2 (GPU and serving)

1. Set `gpu_desired_size = 1` and `terraform apply`.
2. Add the NVIDIA GPU Operator and the KAI Scheduler as Argo CD apps, and give tenants GPU quotas.
3. Deploy vLLM with a small open model, LiteLLM as the gateway with a key per tenant, and point OpenCode at it.
4. Add Prometheus and Grafana with the DCGM exporter for GPU utilisation per tenant.
