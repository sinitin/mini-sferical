# One IAM role per tenant, standing in for "a developer at Pharma" or "a developer at Bank".
# Anyone in your AWS account with sts:AssumeRole can use them, which is fine for a lab.

resource "aws_iam_role" "tenant_developer" {
  for_each = toset(var.tenants)

  name = "${var.cluster_name}-${each.key}-developer"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Just enough AWS permission to fetch a kubeconfig. Everything inside the
# cluster is decided by Kubernetes RBAC.
resource "aws_iam_role_policy" "tenant_describe_cluster" {
  for_each = toset(var.tenants)

  name = "describe-cluster"
  role = aws_iam_role.tenant_developer[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster"]
      Resource = module.eks.cluster_arn
    }]
  })
}
