#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PROD_DIR="$ROOT_DIR/environments/prod"

REGION="us-east-1"
NAMESPACE="minishop-prod"

export KUBECONFIG="$HOME/.kube/minishop-prod-config"

MODE="${1:---dry-run}"

step() {
    echo
    echo "========================================"
    echo "$1"
    echo "========================================"
}

case "$MODE" in
    --dry-run|--destroy)
        ;;
    *)
        echo "Usage: $0 [--dry-run|--destroy]"
        exit 1
        ;;
esac

if [[ "$MODE" == "--dry-run" ]]; then

    echo "MiniShop infrastructure cleanup simulation"
    echo "No resources will be deleted."

    step "1. Verify AWS account and production cluster"
    step "2. Remove Argo CD Application"
    step "3. Delete Ingress and verify ALB cleanup"
    step "4. Delete application workloads"
    step "5. Handle retained EBS storage"
    step "6. Review Terraform destruction plan"
    step "7. Destroy production infrastructure"
    step "8. Audit remaining AWS resources"

    echo
    echo "S3 remote state bucket will be preserved."
    echo "Simulation completed."

    exit 0
fi

step "1. Verify prerequisites and target environment"

for cmd in terraform aws kubectl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required command: $cmd"
        exit 1
    fi
done

if [[ ! -f "$KUBECONFIG" ]]; then
    echo "Production kubeconfig not found."
    exit 1
fi

ACCOUNT_ID=$(aws sts get-caller-identity \
    --query Account \
    --output text)

CLUSTER_NAME=$(terraform -chdir="$PROD_DIR" \
    output -raw cluster_name)

CLUSTER_ARN=$(terraform -chdir="$PROD_DIR" \
    output -raw cluster_arn)

VPC_ID=$(terraform -chdir="$PROD_DIR" \
    output -raw vpc_id)

EXPECTED_ACCOUNT=$(echo "$CLUSTER_ARN" | cut -d: -f5)

if [[ "$ACCOUNT_ID" != "$EXPECTED_ACCOUNT" ]]; then
    echo "AWS account does not match Terraform state."
    exit 1
fi

AWS_ENDPOINT=$(aws eks describe-cluster \
    --name "$CLUSTER_NAME" \
    --region "$REGION" \
    --query 'cluster.endpoint' \
    --output text)

KUBE_ENDPOINT=$(kubectl config view \
    --minify \
    -o jsonpath='{.clusters[0].cluster.server}')

if [[ "$AWS_ENDPOINT" != "$KUBE_ENDPOINT" ]]; then
    echo "Kubeconfig does not match the target EKS cluster."
    exit 1
fi

kubectl get nodes

echo "AWS account: $ACCOUNT_ID"
echo "Cluster: $CLUSTER_NAME"
echo "VPC: $VPC_ID"
echo "Namespace: $NAMESPACE"

echo
echo "WARNING: This operation removes production workloads"
echo "and AWS infrastructure."

read -r -p "Type DESTROY-$ACCOUNT_ID to continue: " CONFIRM

if [[ "$CONFIRM" != "DESTROY-$ACCOUNT_ID" ]]; then
    echo "Cleanup cancelled."
    exit 0
fi

step "2. Remove Argo CD Application"

if kubectl get application minishop-prod \
    -n argocd >/dev/null 2>&1; then

    kubectl patch application minishop-prod \
        -n argocd \
        --type merge \
        -p '{"metadata":{"finalizers":null}}'

    kubectl delete application minishop-prod \
        -n argocd \
        --wait=true \
        --timeout=300s

fi

step "3. Delete Ingress"

kubectl delete ingress minishop-ingress \
    -n "$NAMESPACE" \
    --ignore-not-found \
    --wait=true \
    --timeout=600s

echo "Checking for load balancers in the MiniShop VPC..."

for ((i=1; i<=60; i++)); do

    ALB_COUNT=$(aws elbv2 describe-load-balancers \
        --region "$REGION" \
        --query "length(LoadBalancers[?VpcId=='$VPC_ID'])" \
        --output text)

    if [[ "$ALB_COUNT" == "0" ]]; then
        echo "No ELBv2 load balancers remain in the VPC."
        break
    fi

    echo "Waiting for load balancer cleanup..."
    sleep 10

done

if [[ "$ALB_COUNT" != "0" ]]; then
    echo "Load balancers still exist. Stopping cleanup."
    exit 1
fi

TARGET_GROUP_COUNT=$(aws elbv2 describe-target-groups \
    --region "$REGION" \
    --query "length(TargetGroups[?VpcId=='$VPC_ID'])" \
    --output text)

if [[ "$TARGET_GROUP_COUNT" != "0" ]]; then
    echo "Target groups still exist. Inspect before continuing."
    exit 1
fi

step "4. Remove application workloads"

kubectl delete deployment frontend backend \
    -n "$NAMESPACE" \
    --ignore-not-found \
    --wait=true \
    --timeout=300s

kubectl delete statefulset postgres \
    -n "$NAMESPACE" \
    --ignore-not-found \
    --wait=true \
    --timeout=300s

step "5. Handle persistent storage"

echo "PersistentVolumeClaims:"

kubectl get pvc -n "$NAMESPACE"

echo
echo "PersistentVolumes:"

kubectl get pv \
    -o custom-columns='NAME:.metadata.name,NAMESPACE:.spec.claimRef.namespace,CLAIM:.spec.claimRef.name,RECLAIM:.spec.persistentVolumeReclaimPolicy,VOLUME:.spec.csi.volumeHandle'

echo
echo "Our gp3 StorageClass uses the Retain reclaim policy."
echo "Deleting a PVC does not automatically delete its EBS volume."
echo "Back up any required database data before continuing."

read -r -p "Type STORAGE-REVIEWED after handling MiniShop storage: " CONFIRM

if [[ "$CONFIRM" != "STORAGE-REVIEWED" ]]; then
    echo "Cleanup stopped to protect persistent data."
    exit 0
fi

REMAINING_PVS=$(kubectl get pv \
    -o jsonpath='{range .items[*]}{.spec.claimRef.namespace}{"\n"}{end}' |
    awk '$0 == "minishop-prod" {count++} END {print count+0}')

if [[ "$REMAINING_PVS" != "0" ]]; then
    echo "MiniShop persistent volumes still exist."
    echo "Resolve retained storage before continuing."
    exit 1
fi

kubectl delete namespace "$NAMESPACE" \
    --ignore-not-found \
    --wait=true \
    --timeout=300s

step "6. Review Terraform destruction plan"

terraform -chdir="$PROD_DIR" plan \
    -destroy \
    -out=destroy.tfplan

terraform -chdir="$PROD_DIR" show destroy.tfplan

read -r -p "Type APPLY-DESTROY to approve: " CONFIRM

if [[ "$CONFIRM" != "APPLY-DESTROY" ]]; then
    echo "Terraform destruction cancelled."
    exit 0
fi

step "7. Destroy production infrastructure"

terraform -chdir="$PROD_DIR" apply destroy.tfplan

rm -f "$PROD_DIR/destroy.tfplan"

echo "Remaining Terraform-managed resources:"

terraform -chdir="$PROD_DIR" state list

step "8. Audit remaining AWS resources"

echo "NAT Gateways:"

aws ec2 describe-nat-gateways \
    --region "$REGION" \
    --filter "Name=vpc-id,Values=$VPC_ID" \
    --query 'NatGateways[].{ID:NatGatewayId,State:State}' \
    --output table

echo "Elastic IP addresses in the account:"

aws ec2 describe-addresses \
    --region "$REGION" \
    --query 'Addresses[].{IP:PublicIp,Allocation:AllocationId,Association:AssociationId}' \
    --output table

echo "EBS volumes in the account:"

aws ec2 describe-volumes \
    --region "$REGION" \
    --query 'Volumes[].{ID:VolumeId,State:State,Size:Size}' \
    --output table

echo "EKS clusters in the region:"

aws eks list-clusters \
    --region "$REGION"

echo "Load balancers in the region:"

aws elbv2 describe-load-balancers \
    --region "$REGION" \
    --query 'LoadBalancers[].{Name:LoadBalancerName,VPC:VpcId}' \
    --output table

echo
echo "Terraform destruction completed."
echo "Review the resource audit for unexpected remaining resources."
echo "The S3 remote state bucket has been preserved."
