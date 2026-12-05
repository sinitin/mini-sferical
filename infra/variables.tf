variable "region" {
  description = "AWS region. Stockholm by default."
  type        = string
  default     = "eu-north-1"
}

variable "cluster_name" {
  type    = string
  default = "mini-sferical"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Pick one in standard support: aws eks describe-cluster-versions --region eu-north-1"
  type        = string
  default     = "1.35"
}

variable "system_instance_type" {
  description = "Instance type for the system node group (Argo CD, Kyverno, tenant workloads)."
  type        = string
  default     = "t3.large"
}

variable "gpu_instance_type" {
  description = "GPU instance type, used from phase 2. Check what your region offers before scaling up."
  type        = string
  default     = "g6.xlarge"
}

variable "gpu_desired_size" {
  description = "Number of GPU nodes. Keep at 0 until phase 2 (GPU scheduling and vLLM)."
  type        = number
  default     = 0
}

variable "tenants" {
  description = "Tenants that get an IAM role mapped to a Kubernetes group. Must match the files in gitops/tenants/."
  type        = list(string)
  default     = ["pharma", "bank"]
}
