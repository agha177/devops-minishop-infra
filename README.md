# MiniShop Infrastructure

Infrastructure as Code for the MiniShop DevOps project.

## Technologies

- Terraform
- Amazon VPC
- Amazon EKS
- AWS IAM
- Amazon EBS
- Amazon S3
- AWS Application Load Balancer

## Repository Structure

- bootstrap: Terraform remote state infrastructure
- modules: Reusable infrastructure modules
- environments/prod: Production infrastructure configuration

## Architecture

Development workloads run on local Minikube.
Production-style workloads will run on Amazon EKS.

Application delivery is managed through Jenkins,
Amazon ECR, Kustomize and Argo CD.
