terraform {
 backend "s3" {
  bucket = "mlops-tfstate-iniko"
  key   = "argocd/terraform.tfstate"
  region = "us-east-1"
  profile = "default"
 }
}
