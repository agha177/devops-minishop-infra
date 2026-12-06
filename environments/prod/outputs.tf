output "project_name" {
  description = "MiniShop project name"
  value       = var.project_name
}

output "environment" {
  description = "Infrastructure environment"
  value       = var.environment
}

output "name_prefix" {
  description = "Resource naming prefix"
  value       = local.name_prefix
}

output "aws_region" {
  description = "AWS deployment region"
  value       = var.aws_region
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "public_subnet_ids" {
  value = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "cluster_role_arn" {
  value = module.iam.cluster_role_arn
}

output "node_role_arn" {
  value = module.iam.node_role_arn
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_arn" {
  value = module.eks.cluster_arn
}

output "node_group_name" {
  value = module.eks.node_group_name
}

output "ebs_csi_role_arn" {
  value = module.ebs_csi.ebs_csi_role_arn
}

output "alb_controller_role_arn" {
  value = module.alb_controller.alb_controller_role_arn
}
