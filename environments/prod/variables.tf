variable "aws_region" {
  description = "AWS region for MiniShop infrastructure"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
  default     = "minishop"
}

variable "environment" {
  description = "Infrastructure environment"
  type        = string
  default     = "prod"
}
