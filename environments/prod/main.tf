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

module "eks" {
  source = "../../modules/eks"

  name_prefix         = local.name_prefix
  subnet_ids          = module.vpc.private_subnet_ids
  cluster_role_arn    = module.iam.cluster_role_arn
  node_role_arn       = module.iam.node_role_arn
  cluster_version     = "1.35"
  admin_principal_arn = var.admin_principal_arn
  admin_cidr          = var.admin_cidr

  depends_on = [
    module.vpc,
    module.iam
  ]
}

module "ebs_csi" {
  source = "../../modules/ebs-csi"

  name_prefix  = local.name_prefix
  cluster_name = module.eks.cluster_name

  depends_on = [module.eks]
}

module "alb_controller" {
  source = "../../modules/alb-controller"

  name_prefix  = local.name_prefix
  cluster_name = module.eks.cluster_name

  depends_on = [module.eks]
}
