variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "goit"
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.34"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}