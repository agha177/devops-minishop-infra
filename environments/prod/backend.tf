terraform {
  backend "s3" {
    bucket       = "minishop-terraform-state-861097501014"
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
