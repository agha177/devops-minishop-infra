module "vpc" {
  source = "../../modules/vpc"

  name_prefix = local.name_prefix
  vpc_cidr    = "10.0.0.0/16"
  az_a        = "us-east-1a"
  az_b        = "us-east-1b"
}

module "iam" {
  source = "../../modules/iam"

  name_prefix = local.name_prefix
}
