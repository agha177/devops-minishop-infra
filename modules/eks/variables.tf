variable "name_prefix" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "cluster_role_arn" {
  type = string
}

variable "node_role_arn" {
  type = string
}

variable "cluster_version" {
  type = string
}

variable "admin_principal_arn" {
  type = string
}

variable "admin_cidr" {
  type = string
}
