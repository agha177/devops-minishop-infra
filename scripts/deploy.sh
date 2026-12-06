#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

BOOTSTRAP_DIR="$ROOT_DIR/bootstrap"
PROD_DIR="$ROOT_DIR/environments/prod"

GITOPS_DIR="${GITOPS_DIR:-$ROOT_DIR/../devops-minishop-gitops}"

REGION="us-east-1"
NAMESPACE="minishop-prod"

KUBECONFIG_PATH="$HOME/.kube/minishop-prod-config"

MODE="${1:---dry-run}"

case "$MODE" in
    --dry-run|--apply)
        ;;
    *)
        echo "Usage: $0 [--dry-run|--apply]"
        exit 1
        ;;
esac

step() {
    echo
    echo "========================================"
    echo "$1"
    echo "========================================"
}

if [[ "$MODE" == "--dry-run" ]]; then

    echo "MiniShop production deployment simulation"
    echo "No AWS resources will be created."

    step "1. Verify AWS credentials and prerequisites"
    step "2. Bootstrap S3 remote state"
    step "3. Initialize production Terraform backend"
    step "4. Plan and apply AWS infrastructure"
    step "5. Configure dedicated EKS kubeconfig"
    step "6. Install AWS Load Balancer Controller"
    step "7. Configure gp3 StorageClass"
    step "8. Install Argo CD"
    step "9. Create application namespace and database secret"
    step "10. Register MiniShop production Application"
    step "11. Manually approve and synchronize deployment"
    step "12. Verify application health"

    echo
    echo "Simulation completed."
    echo "No infrastructure changes were made."

    exit 0
fi

step "1. Verify prerequisites"

for cmd in terraform aws kubectl helm git kustomize; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required command: $cmd"
        exit 1
    fi
done

for file in \
    "$BOOTSTRAP_DIR/terraform.tfvars" \
    "$PROD_DIR/terraform.tfvars" \
    "$PROD_DIR/backend.hcl" \
    "$GITOPS_DIR/k8s/overlays/prod/storageclass.yaml" \
    "$GITOPS_DIR/argocd/project.yaml" \
    "$GITOPS_DIR/argocd/prod-application.yaml"
do
    if [[ ! -f "$file" ]]; then
        echo "Missing required file: $file"
        exit 1
    fi
done

ALB_CHART_VERSION="${ALB_CHART_VERSION:-1.14.1}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.1}"


aws sts get-caller-identity

ACCOUNT_ID=$(aws sts get-caller-identity \
    --query Account \
    --output text)

echo "Target AWS account: $ACCOUNT_ID"
echo "Target region: $REGION"

echo "Production images:"
kustomize build "$GITOPS_DIR/k8s/overlays/prod" |
    grep 'image:'

echo
echo "Confirm that the production images are accessible."
echo "Confirm that Terraform variables belong to this AWS account."
echo "Confirm that the GitOps repository changes are pushed."
echo
echo "WARNING: EKS, EC2, NAT Gateway, ALB and EBS incur charges."

read -r -p "Type DEPLOY to continue: " CONFIRM

if [[ "$CONFIRM" != "DEPLOY" ]]; then
    echo "Deployment cancelled."
    exit 0
fi

step "2. Bootstrap S3 remote state"

terraform -chdir="$BOOTSTRAP_DIR" init

terraform -chdir="$BOOTSTRAP_DIR" apply

STATE_BUCKET=$(terraform -chdir="$BOOTSTRAP_DIR" \
    output -raw bucket_name)

echo "Remote state bucket: $STATE_BUCKET"

step "3. Initialize production backend"

terraform -chdir="$PROD_DIR" init \
    -backend-config=backend.hcl \
    -backend-config="bucket=$STATE_BUCKET" \
    -backend-config="region=$REGION"

step "4. Provision AWS infrastructure"

terraform -chdir="$PROD_DIR" plan -out=tfplan

terraform -chdir="$PROD_DIR" show tfplan

read -r -p "Type APPLY to approve the Terraform plan: " CONFIRM

if [[ "$CONFIRM" != "APPLY" ]]; then
    echo "Infrastructure apply cancelled."
    exit 0
fi

terraform -chdir="$PROD_DIR" apply tfplan

rm -f "$PROD_DIR/tfplan"

CLUSTER_NAME=$(terraform -chdir="$PROD_DIR" \
    output -raw cluster_name)

VPC_ID=$(terraform -chdir="$PROD_DIR" \
    output -raw vpc_id)

step "5. Configure EKS access"

mkdir -p "$HOME/.kube"

aws eks update-kubeconfig \
    --region "$REGION" \
    --name "$CLUSTER_NAME" \
    --alias minishop-prod \
    --kubeconfig "$KUBECONFIG_PATH"

export KUBECONFIG="$KUBECONFIG_PATH"

kubectl get nodes

kubectl wait \
    --for=condition=Ready \
    nodes --all \
    --timeout=600s

step "6. Install AWS Load Balancer Controller"

helm repo add eks \
    https://aws.github.io/eks-charts \
    --force-update

helm repo update eks

helm upgrade --install aws-load-balancer-controller \
    eks/aws-load-balancer-controller \
    --version "$ALB_CHART_VERSION" \
    --namespace kube-system \
    --set clusterName="$CLUSTER_NAME" \
    --set region="$REGION" \
    --set vpcId="$VPC_ID" \
    --set serviceAccount.create=true \
    --set serviceAccount.name=aws-load-balancer-controller \
    --wait \
    --timeout 10m

kubectl rollout status \
    deployment/aws-load-balancer-controller \
    -n kube-system \
    --timeout=300s

step "7. Configure persistent storage"

kubectl apply \
    -f "$GITOPS_DIR/k8s/overlays/prod/storageclass.yaml"

kubectl get storageclass

step "8. Install Argo CD"

kubectl create namespace argocd \
    --dry-run=client -o yaml |
    kubectl apply -f -

kubectl apply --server-side \
    -n argocd \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

kubectl rollout status \
    deployment/argocd-server \
    -n argocd \
    --timeout=600s

kubectl rollout status \
    deployment/argocd-repo-server \
    -n argocd \
    --timeout=600s

kubectl rollout status \
    statefulset/argocd-application-controller \
    -n argocd \
    --timeout=600s

step "9. Prepare application dependencies"

kubectl create namespace "$NAMESPACE" \
    --dry-run=client -o yaml |
    kubectl apply -f -

if kubectl get secret postgres-secret \
    -n "$NAMESPACE" >/dev/null 2>&1; then

    echo "Existing PostgreSQL secret preserved."

else

    read -r -s -p "Enter PostgreSQL password: " DB_PASSWORD
    echo

    if [[ -z "$DB_PASSWORD" ]]; then
        echo "Database password cannot be empty."
        exit 1
    fi

    printf 'POSTGRES_USER=minishop\nPOSTGRES_PASSWORD=%s\nPOSTGRES_DB=minishop\n' \
        "$DB_PASSWORD" |
        kubectl create secret generic postgres-secret \
            -n "$NAMESPACE" \
            --from-env-file=/dev/stdin

    unset DB_PASSWORD

fi

step "10. Register production GitOps Application"

kubectl apply -f "$GITOPS_DIR/argocd/project.yaml"

kubectl apply -f "$GITOPS_DIR/argocd/prod-application.yaml"

kubectl get applications -n argocd

step "11. Production synchronization"

echo "Production Application registered."
echo "Automatic synchronization is intentionally disabled."
echo "Review the application diff in Argo CD before syncing."

step "12. Deployment summary"

echo "Cluster: $CLUSTER_NAME"
echo "VPC: $VPC_ID"
echo "Region: $REGION"
echo "Kubeconfig: $KUBECONFIG_PATH"

echo
echo "Access Argo CD using:"
echo "kubectl --kubeconfig \"$KUBECONFIG_PATH\" port-forward -n argocd svc/argocd-server 8082:443"

echo
echo "Infrastructure provisioning completed."
echo "Manual application synchronization and verification remain."
