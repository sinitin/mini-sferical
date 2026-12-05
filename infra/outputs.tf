output "cluster_name" {
  value = module.eks.cluster_name
}

output "region" {
  value = var.region
}

output "configure_kubectl" {
  description = "Run this to point kubectl at the cluster as admin."
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region} --alias admin"
}

output "tenant_kubeconfig_commands" {
  description = "Run these to get a kubectl context for each tenant developer."
  value = {
    for t in var.tenants :
    t => "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region} --role-arn ${aws_iam_role.tenant_developer[t].arn} --alias ${t}"
  }
}
