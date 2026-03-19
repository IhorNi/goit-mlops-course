terraform {
  backend "s3" {
    bucket  = "mlops-tfstate-iniko"
    key     = "ecr/terraform.tfstate"
    region  = "us-east-1"
    profile = "default"
  }
}