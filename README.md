# MiniShop — AWS Infrastructure as Code

This repository implements the AWS infrastructure for the MiniShop DevOps project using Terraform.

The infrastructure is designed to support a production-style Kubernetes environment on Amazon EKS, integrating private worker nodes, public application access, persistent storage, IAM-based authentication, GitOps continuous delivery and infrastructure lifecycle automation.

## Related Repositories

| Repository | Responsibility |
|---|---|
| [Application](https://github.com/agha177/devops-minishop-app) | Application source code, Docker images and Jenkins CI |
| [GitOps](https://github.com/agha177/devops-minishop-gitops) | Kubernetes manifests, Kustomize and Argo CD |
| [Infrastructure](https://github.com/agha177/devops-minishop-infra) | Terraform modules, AWS infrastructure and operational automation |

## Technology Stack

- Terraform
- Amazon VPC
- Amazon EKS
- Amazon EC2
- AWS IAM
- Amazon ECR
- Amazon EBS
- Amazon S3
- AWS Application Load Balancer
- EKS Pod Identity
- Helm
- Kubernetes
- Argo CD
- Bash

## AWS Infrastructure Architecture

```mermaid
flowchart TD
    USER[External Users]
    ADMIN[Infrastructure Administrator]
    CI[Jenkins CI]
    ECR[Amazon ECR]
    GIT[GitHub GitOps Repository]
    S3[(S3 Terraform Remote State)]
    EKS[EKS Managed Control Plane]

    subgraph AWS[AWS Region - us-east-1]
        subgraph VPC[MiniShop VPC - 10.0.0.0/16]
            IGW[Internet Gateway]

            subgraph PUBLIC[Public Subnets - Two Availability Zones]
                PUBA[Public Subnet A]
                PUBB[Public Subnet B]
                ALB[Application Load Balancer]
                NAT[NAT Gateway and Elastic IP]
            end

            subgraph PRIVATE[Private Subnets - Two Availability Zones]
                subgraph WORKERS[EKS Managed Node Group]
                    NODEA[Worker Node]
                    NODEB[Worker Node]
                    ARGO[Argo CD]
                    FRONT[Frontend Deployment]
                    BACK[Backend Deployment]
                    DB[PostgreSQL StatefulSet]
                    LBC[AWS Load Balancer Controller]
                    CSI[EBS CSI Driver]
                end
            end
        end

        EBS[(Encrypted EBS gp3 Volume)]
        IAM[AWS IAM and EKS Pod Identity]
    end

    USER --> IGW
    IGW --> ALB
    ALB --> FRONT
    FRONT --> BACK
    BACK --> DB
    DB --- EBS

    ADMIN --> EKS
    ADMIN --> S3
    EKS --- WORKERS

    CI --> ECR
    CI --> GIT
    GIT -.-> ARGO
    ARGO -.-> FRONT
    ARGO -.-> BACK
    ARGO -.-> DB

    WORKERS --> NAT
    NAT --> IGW
    WORKERS -.-> ECR

    IAM -.-> EKS
    IAM -.-> WORKERS
    IAM -.-> CSI
    IAM -.-> LBC
    LBC -.-> ALB
    CSI -.-> EBS
```

The architecture separates internet-facing infrastructure from private application workloads.

The diagram represents the intended production-style architecture. Actual Kubernetes pod placement is determined by scheduling and is not fixed to individual worker nodes.

## Repository Structure

```text
devops-minishop-infra/
├── bootstrap/
│   ├── main.tf
│   ├── variables.tf
│   └── terraform.tfvars.example
├── modules/
│   ├── vpc/
│   ├── iam/
│   ├── eks/
│   ├── ebs-csi/
│   └── alb-controller/
│       └── policies/
│           └── alb-iam-policy.json
├── environments/
│   └── prod/
│       ├── backend.tf
│       ├── backend.hcl.example
│       ├── main.tf
│       ├── provider.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── versions.tf
│       └── terraform.tfvars.example
├── scripts/
│   ├── validate.sh
│   ├── deploy.sh
│   ├── verify.sh
│   └── destroy.sh
├── .gitignore
└── README.md
```

## Infrastructure Design

### VPC and Networking

The networking module provisions an isolated Virtual Private Cloud across two Availability Zones.

| Resource | Configuration |
|---|---|
| AWS Region | us-east-1 |
| VPC CIDR | 10.0.0.0/16 |
| Availability Zone A | us-east-1a |
| Availability Zone B | us-east-1b |
| Public Subnet A | 10.0.1.0/24 |
| Public Subnet B | 10.0.2.0/24 |
| Private Subnet A | 10.0.11.0/24 |
| Private Subnet B | 10.0.12.0/24 |
| Internet Gateway | Public subnet internet connectivity |
| NAT Gateway | Private subnet outbound internet connectivity |
| Elastic IP | NAT Gateway public address |

Public subnets are intended for internet-facing load balancers and the NAT Gateway.

Private subnets host EKS managed worker nodes without requiring direct public internet exposure.

Subnet tags support AWS Load Balancer Controller subnet discovery.

### Network Traffic Flow

```mermaid
flowchart LR
    INTERNET[Internet] --> IGW[Internet Gateway]
    IGW --> ALB[Public Application Load Balancer]
    ALB --> APP[Private Kubernetes Workloads]
    APP --> NAT[Public NAT Gateway]
    NAT --> IGW
```

Inbound application traffic is routed through the Application Load Balancer.

Outbound internet traffic from private workloads is routed through the NAT Gateway.

A single NAT Gateway is used to reduce infrastructure cost and complexity. This introduces a single point of failure for private subnet internet connectivity.

## Terraform Module Design

Infrastructure is organized into reusable modules with separate responsibilities.

| Module | Responsibility |
|---|---|
| vpc | VPC, subnets, route tables, Internet Gateway, NAT Gateway and Elastic IP |
| iam | EKS cluster and managed node group IAM roles |
| eks | EKS control plane, managed node group, access configuration and Pod Identity Agent |
| ebs-csi | EBS CSI IAM role, Pod Identity association and managed add-on |
| alb-controller | AWS Load Balancer Controller IAM policy, role and Pod Identity association |

```mermaid
flowchart TD
    ROOT[Production Root Module]
    ROOT --> VPC[VPC Module]
    ROOT --> IAM[IAM Module]
    VPC --> EKS[EKS Module]
    IAM --> EKS
    EKS --> EBS[EBS CSI Module]
    EKS --> ALB[ALB Controller Module]
```

Module inputs and outputs connect infrastructure components without hardcoding generated resource identifiers.

The production root module defines environment-specific configuration and orchestrates infrastructure dependencies.

## Amazon EKS Configuration

| Property | Configuration |
|---|---|
| Kubernetes version | 1.35 |
| Node group | EKS managed node group |
| Instance type | t3.medium |
| Capacity type | On-Demand |
| Operating system | Amazon Linux 2023 |
| Architecture | x86-64 |
| Desired node count | 2 |
| Minimum node count | 1 |
| Maximum node count | 3 |
| Node disk size | 20 GiB |
| Worker node placement | Private subnets |
| API endpoint | Public and private access |
| Public API access | Restricted administrator CIDR |
| Authentication mode | EKS API access entries |
| Support policy | Standard |

Administrative access is configured using EKS access entries and an explicitly selected IAM principal.

The node group scaling configuration defines minimum, maximum and desired capacity. Automatic workload-driven node scaling is not implemented.

## IAM Architecture

AWS IAM roles separate permissions according to infrastructure responsibilities.

### EKS Cluster Role

Provides the permissions required by the EKS managed control plane.

### EKS Worker Node Role

Provides permissions for:

- EKS worker node operations.
- Amazon ECR image retrieval.
- Amazon VPC CNI networking.

### EBS CSI Role

Provides permissions for managing Amazon EBS volumes through the Kubernetes EBS CSI driver.

### AWS Load Balancer Controller Role

Provides permissions for managing AWS load balancers, target groups and associated networking resources.

The controller IAM policy is stored in the repository and pinned to AWS Load Balancer Controller version v2.14.1.

## EKS Pod Identity

EKS Pod Identity provides AWS credentials to supported Kubernetes workloads without embedding long-lived AWS access keys in application manifests.

```mermaid
flowchart TD
    POD[Controller Pod] --> SA[Kubernetes ServiceAccount]
    SA --> ASSOC[EKS Pod Identity Association]
    ASSOC --> ROLE[AWS IAM Role]
    ROLE --> API[AWS Service APIs]
    AGENT[EKS Pod Identity Agent] -.-> POD
```

| Component | Namespace | ServiceAccount |
|---|---|---|
| EBS CSI Controller | kube-system | ebs-csi-controller-sa |
| AWS Load Balancer Controller | kube-system | aws-load-balancer-controller |

The EKS Pod Identity Agent is configured as an EKS managed add-on.

Separate IAM roles and associations provide controller-specific AWS permissions.

## Persistent Storage

The EBS CSI driver is configured as an EKS managed add-on.

The production GitOps configuration defines an EBS-backed StorageClass for PostgreSQL.

| Property | Configuration |
|---|---|
| Provisioner | ebs.csi.aws.com |
| Volume type | gp3 |
| Encryption | Enabled |
| Reclaim policy | Retain |
| Volume binding | WaitForFirstConsumer |
| Volume expansion | Enabled |
| PostgreSQL requested storage | 5 GiB |

```mermaid
flowchart LR
    DB[PostgreSQL StatefulSet] --> PVC[PersistentVolumeClaim]
    PVC --> PV[PersistentVolume]
    SC[gp3 StorageClass] -.-> PVC
    CSI[EBS CSI Driver] --> EBS[(Amazon EBS Volume)]
    PV --- EBS
```

The Retain reclaim policy protects persistent data from automatic volume deletion when its claim is removed.

Retained volumes must be explicitly reviewed during infrastructure cleanup.

## Application Load Balancer

The AWS Load Balancer Controller integrates Kubernetes Ingress resources with AWS Elastic Load Balancing.

The Terraform module configures IAM permissions and Pod Identity. The controller itself is installed using Helm during the deployment workflow.

| Property | Configuration |
|---|---|
| Helm chart version | 1.14.1 |
| Controller version | v2.14.1 |
| Ingress class | alb |
| Scheme | Internet-facing |
| Target type | IP |
| Listener | HTTP port 80 |

The controller dynamically provisions the Application Load Balancer based on the production Kubernetes Ingress configuration.

The current implementation uses HTTP and does not configure a custom domain or TLS certificate.

## Terraform Remote State

Terraform state is stored remotely using Amazon S3.

The bootstrap configuration creates the state bucket separately from the production infrastructure.

```mermaid
flowchart TD
    BOOT[Bootstrap Terraform Configuration] --> BUCKET[(S3 State Bucket)]
    PROD[Production Terraform Configuration] --> BUCKET
    BUCKET --> STATE[prod/terraform.tfstate]
    BUCKET --> LOCK[Native S3 State Lock]
    BUCKET --> VERSION[Object Versioning]
```

Remote state configuration includes:

- S3 bucket versioning.
- Server-side encryption.
- Public access blocking.
- Native S3 state locking using `use_lockfile`.
- Bucket lifecycle protection using `prevent_destroy`.

The backend configuration is portable through environment-specific configuration files.

Actual Terraform state, backend configuration and sensitive variable files must not be committed to Git.

The state bucket is preserved when production infrastructure is destroyed.

## Infrastructure Automation

The repository includes four Bash scripts covering infrastructure validation, deployment, verification and cleanup.

| Script | Responsibility |
|---|---|
| validate.sh | Terraform formatting and configuration validation |
| deploy.sh | Infrastructure provisioning and Kubernetes integration |
| verify.sh | Infrastructure and application acceptance checks |
| destroy.sh | Ordered infrastructure cleanup and AWS resource auditing |

### Configuration Validation

```bash
./scripts/validate.sh
```

The validation script:

1. Checks Terraform formatting.
2. Creates a temporary validation environment.
3. Initializes Terraform without connecting to the remote backend.
4. Validates the bootstrap configuration.
5. Validates the production configuration.
6. Removes temporary validation files.

A Terraform provider plugin cache reduces repeated provider downloads and disk usage.

### Deployment Workflow

```mermaid
flowchart TD
    A[Verify Prerequisites] --> B[Bootstrap S3 Remote State]
    B --> C[Initialize Terraform Backend]
    C --> D[Review Terraform Plan]
    D --> E[Provision AWS Infrastructure]
    E --> F[Configure EKS Access]
    F --> G[Install AWS Load Balancer Controller]
    G --> H[Configure gp3 StorageClass]
    H --> I[Install Argo CD]
    I --> J[Create Namespace and Database Secret]
    J --> K[Register Production Application]
    K --> L[Manual Argo CD Synchronization]
    L --> M[Application Verification]
```

The deployment script defaults to simulation mode:

```bash
./scripts/deploy.sh
```

Explicit simulation:

```bash
./scripts/deploy.sh --dry-run
```

Simulation mode displays the deployment sequence without creating AWS resources. It does not execute a Terraform plan or validate live infrastructure.

The actual deployment workflow is available through:

```bash
./scripts/deploy.sh --apply
```

The script provisions infrastructure and registers the production Argo CD Application. Manual synchronization and application verification remain separate operational steps.

### Application Verification

```bash
./scripts/verify.sh
```

The verification script checks:

- EKS cluster and managed node group status.
- Kubernetes node readiness.
- EKS managed add-on status.
- AWS Load Balancer Controller rollout.
- Argo CD synchronization and application health.
- Frontend, backend and PostgreSQL workloads.
- PersistentVolumeClaim binding.
- Application Load Balancer hostname.
- Frontend HTTP response.
- Backend products API response.

The script performs real infrastructure and application checks and requires a running production environment.

### Infrastructure Cleanup

```bash
./scripts/destroy.sh --dry-run
```

The cleanup script defaults to simulation mode.

Actual cleanup requires explicit execution:

```bash
./scripts/destroy.sh --destroy
```

The destruction workflow follows an ordered sequence:

1. Verify the target AWS account and Kubernetes cluster.
2. Remove the Argo CD Application.
3. Delete the Kubernetes Ingress.
4. Confirm load balancer and target group cleanup.
5. Remove application workloads.
6. Review and explicitly handle retained EBS storage.
7. Review the Terraform destruction plan.
8. Destroy Terraform-managed infrastructure.
9. Audit remaining AWS resources.

The S3 remote state bucket is preserved.

Dynamically provisioned AWS resources must be cleaned up before destroying the Kubernetes controllers responsible for managing them.

The cleanup script assumes a reachable EKS cluster and dedicated MiniShop infrastructure. Partial deployment failures may require manual recovery.

## Deployment Prerequisites

The following tools are required:

| Tool | Purpose |
|---|---|
| Terraform | Infrastructure provisioning |
| AWS CLI | AWS authentication and resource inspection |
| kubectl | Kubernetes management |
| Helm | Controller installation |
| Kustomize | Kubernetes configuration rendering |
| Git | Repository management |
| curl | HTTP endpoint verification |

Terraform requires version 1.10 or later, below version 2.0, with the AWS provider version constrained to the 6.x series.

An active AWS account, appropriate IAM permissions and accessible Amazon ECR images are also required.

## Environment Configuration

Clone the infrastructure and GitOps repositories into the same parent directory.

```bash
git clone https://github.com/agha177/devops-minishop-infra.git
git clone https://github.com/agha177/devops-minishop-gitops.git

cd devops-minishop-infra
```

Prepare the bootstrap configuration:

```bash
cp bootstrap/terraform.tfvars.example \
   bootstrap/terraform.tfvars
```

Prepare the production configuration:

```bash
cp environments/prod/terraform.tfvars.example \
   environments/prod/terraform.tfvars
```

Prepare the backend configuration:

```bash
cp environments/prod/backend.hcl.example \
   environments/prod/backend.hcl
```

Configure the following values for the target AWS account:

- Globally unique S3 state bucket name.
- AWS administrator IAM principal ARN.
- Administrator public IP CIDR.
- AWS region and corresponding Availability Zones.
- Amazon ECR repository references in the GitOps configuration.
- AWS CLI credentials and permissions.

The current implementation targets us-east-1. Changing regions requires reviewing both Terraform configuration and script settings.

Use a fresh working directory and separate state configuration when deploying to a different AWS account. Never reuse or migrate unrelated Terraform state without verifying its ownership.

Review the deployment scripts, controller compatibility, registry access and target account before performing live provisioning.

## Development and Production Separation

| Component | Development | Production-style |
|---|---|---|
| Kubernetes | Minikube | Amazon EKS |
| Infrastructure | Local Ubuntu VM | Terraform-managed AWS resources |
| Container registry | Amazon ECR | Amazon ECR |
| Ingress | NGINX | AWS ALB |
| Storage | Minikube hostPath | Amazon EBS gp3 |
| Argo CD | Automatic synchronization | Manual synchronization |
| Application replicas | 1 per deployment | 2 per deployment |

The same application images and shared Kubernetes base manifests support both environments.

Kustomize overlays provide environment-specific deployment configuration.

## Validation and Implementation Status

| Component | Status |
|---|---|
| S3 remote state bootstrap | Previously provisioned and verified |
| VPC and subnet provisioning | Previously provisioned and verified |
| Route tables and Internet Gateway | Previously provisioned and verified |
| EKS IAM roles | Previously provisioned and verified |
| NAT Gateway configuration | Implemented and plan verified |
| EKS managed node group | Implemented and plan verified |
| EKS access configuration | Implemented and plan verified |
| EKS Pod Identity | Implemented and configuration validated |
| EBS CSI module | Implemented and configuration validated |
| ALB controller module | Implemented and configuration validated |
| Portable backend configuration | Validated |
| Terraform validation script | Successfully executed |
| Deployment script | Syntax and simulation tested |
| Verification script | Syntax tested |
| Destruction script | Simulation tested |
| Live EKS deployment | Not verified |
| Live production acceptance tests | Not verified |

The development CI/CD and GitOps workflow was successfully tested using Jenkins, Amazon ECR, Argo CD and Minikube.

The production-style AWS infrastructure and deployment automation are implemented, with live EKS provisioning and integration testing remaining unverified.

## Cost and Operational Considerations

AWS resources such as EKS, EC2 instances, NAT Gateways, Application Load Balancers, public IPv4 addresses and EBS volumes can incur charges.

Infrastructure should be deployed only when required and cleaned up after use.

Additional considerations:

- Retained EBS volumes may continue generating storage charges.
- S3 state storage remains after production infrastructure destruction.
- A regional resource audit does not replace an account-wide billing review.
- The single NAT Gateway and single PostgreSQL instance are deliberate architectural simplifications.
- TLS, database high availability, automated node scaling and disaster recovery are outside the current project scope.
- Live deployment requires reviewing account-specific configuration, state ownership and component compatibility.

## Project Objectives

This infrastructure implementation demonstrates practical experience in:

- Modular Infrastructure as Code.
- AWS network architecture.
- Public and private subnet design.
- IAM roles and service-specific permissions.
- Amazon EKS infrastructure configuration.
- EKS Pod Identity integration.
- Kubernetes persistent storage.
- AWS load balancer integration.
- Remote Terraform state and state locking.
- Infrastructure deployment and lifecycle automation.
- Infrastructure cost awareness and resource cleanup.

## Author

**Abdelrahman Agha**

DevOps & Cloud Engineering Project

[GitHub Profile](https://github.com/agha177)
