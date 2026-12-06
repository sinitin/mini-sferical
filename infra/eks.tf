data "aws_caller_identity" "current" {}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = var.cluster_name
  cluster_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Public API endpoint so you can reach it from your laptop. Fine for a lab.
  cluster_endpoint_public_access = true

  # The IAM identity that runs Terraform becomes cluster admin.
  enable_cluster_creator_admin_permissions = true

  cluster_addons = {
    coredns    = { most_recent = true }
    kube-proxy = { most_recent = true }
    vpc-cni = {
      most_recent    = true
      before_compute = true
      # Turns on enforcement of Kubernetes NetworkPolicies, which tenant isolation relies on.
      configuration_values = jsonencode({
        enableNetworkPolicy = "true"
      })
    }
  }

  # Allow all pod-to-pod traffic between nodes. The default rule only opens
  # ports 1025-65535, which blocks port 80 (the tenant demo app).
  node_security_group_additional_rules = {
    ingress_self_all = {
      description = "Allow all inter-node pod traffic"
      protocol    = "-1"
      from_port   = 0
      to_port     = 0
      type        = "ingress"
      self        = true
    }
  }

  eks_managed_node_groups = {
    system = {
      instance_types = [var.system_instance_type]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
    }

    # Phase 2: GPU nodes. Stays at 0 until you set gpu_desired_size = 1.
    gpu = {
      ami_type       = "AL2023_x86_64_NVIDIA"
      instance_types = [var.gpu_instance_type]
      capacity_type  = "SPOT"
      min_size       = 0
      max_size       = 2
      desired_size   = var.gpu_desired_size

      labels = {
        "sferical.io/pool" = "gpu"
      }
      taints = {
        gpu = {
          key    = "nvidia.com/gpu"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      }
    }
  }

  # Each tenant's IAM role maps to a Kubernetes group. The tenant Helm chart
  # binds that group to edit rights in the tenant's own namespace only.
  access_entries = {
    for t in var.tenants : "tenant-${t}" => {
      principal_arn     = aws_iam_role.tenant_developer[t].arn
      kubernetes_groups = ["tenant:${t}:developers"]
    }
  }
}
