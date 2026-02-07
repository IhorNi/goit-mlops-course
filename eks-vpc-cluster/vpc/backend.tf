terraform {
  backend "s3" {
    bucket  = "mlops-tfstate-ihornikolskyi"
    key     = "vpc/terraform.tfstate"
    region  = "us-east-1"
    profile = "default"
  }
}