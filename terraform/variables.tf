variable "aws_region" {
  description = "AWS region"
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile"
  default     = "default"
}

variable "project_name" {
  description = "Project name used for resource naming"
  default     = "mlops-train-automation"
}