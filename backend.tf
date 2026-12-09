# Backend S3 parcial: el bucket se entrega en `terraform init -backend-config=...`
# porque su nombre incluye el ID de la cuenta y no debe quedar escrito en Git.
terraform {
  backend "s3" {
    key          = "lab-autoheal/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
