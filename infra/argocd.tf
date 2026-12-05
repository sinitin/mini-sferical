# Terraform installs only Argo CD. Everything after that comes from Git (GitOps).
resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true

  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  # Pin a version once it works for you, e.g. version = "x.y.z" (see: helm search repo argo/argo-cd)

  depends_on = [module.eks]
}
