#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PROD_DIR="$ROOT_DIR/environments/prod"

REGION="us-east-1"
NAMESPACE="minishop-prod"

export KUBECONFIG="$HOME/.kube/minishop-prod-config"

step() {
    echo
    echo "========================================"
    echo "$1"
    echo "========================================"
}

step "1. Verify prerequisites"

for cmd in terraform aws kubectl curl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required command: $cmd"
        exit 1
    fi
done

if [[ ! -f "$KUBECONFIG" ]]; then
    echo "Production kubeconfig not found."
    exit 1
fi

aws sts get-caller-identity

CLUSTER_NAME=$(terraform -chdir="$PROD_DIR" \
    output -raw cluster_name)

NODE_GROUP=$(terraform -chdir="$PROD_DIR" \
    output -raw node_group_name)

step "2. Verify EKS cluster"

CLUSTER_STATUS=$(aws eks describe-cluster \
    --name "$CLUSTER_NAME" \
    --region "$REGION" \
    --query 'cluster.status' \
    --output text)

echo "Cluster status: $CLUSTER_STATUS"

[[ "$CLUSTER_STATUS" == "ACTIVE" ]]

step "3. Verify managed node group"

NODE_STATUS=$(aws eks describe-nodegroup \
    --cluster-name "$CLUSTER_NAME" \
    --nodegroup-name "$NODE_GROUP" \
    --region "$REGION" \
    --query 'nodegroup.status' \
    --output text)

echo "Node group status: $NODE_STATUS"

[[ "$NODE_STATUS" == "ACTIVE" ]]

step "4. Verify Kubernetes nodes"

kubectl get nodes -o wide

kubectl wait \
    --for=condition=Ready \
    nodes --all \
    --timeout=300s

step "5. Verify EKS add-ons"

for ADDON in eks-pod-identity-agent aws-ebs-csi-driver; do

    STATUS=$(aws eks describe-addon \
        --cluster-name "$CLUSTER_NAME" \
        --addon-name "$ADDON" \
        --region "$REGION" \
        --query 'addon.status' \
        --output text)

    echo "$ADDON: $STATUS"

    [[ "$STATUS" == "ACTIVE" ]]

done

step "6. Verify AWS Load Balancer Controller"

kubectl rollout status \
    deployment/aws-load-balancer-controller \
    -n kube-system \
    --timeout=300s

step "7. Verify Argo CD application"

kubectl get application minishop-prod -n argocd

SYNC_STATUS=$(kubectl get application minishop-prod \
    -n argocd \
    -o jsonpath='{.status.sync.status}')

HEALTH_STATUS=$(kubectl get application minishop-prod \
    -n argocd \
    -o jsonpath='{.status.health.status}')

echo "Sync status: $SYNC_STATUS"
echo "Health status: $HEALTH_STATUS"

[[ "$SYNC_STATUS" == "Synced" ]]
[[ "$HEALTH_STATUS" == "Healthy" ]]

step "8. Verify application workloads"

kubectl get pods -n "$NAMESPACE" -o wide

kubectl rollout status deployment/frontend \
    -n "$NAMESPACE" \
    --timeout=300s

kubectl rollout status deployment/backend \
    -n "$NAMESPACE" \
    --timeout=300s

kubectl rollout status statefulset/postgres \
    -n "$NAMESPACE" \
    --timeout=300s

step "9. Verify persistent storage"

kubectl get storageclass gp3

kubectl get pvc -n "$NAMESPACE"

PVC_STATUS=$(kubectl get pvc postgres-data-postgres-0 \
    -n "$NAMESPACE" \
    -o jsonpath='{.status.phase}')

echo "PostgreSQL PVC status: $PVC_STATUS"

[[ "$PVC_STATUS" == "Bound" ]]

step "10. Verify services and ingress"

kubectl get services -n "$NAMESPACE"

kubectl get ingress -n "$NAMESPACE"

ALB_HOSTNAME=$(kubectl get ingress minishop-ingress \
    -n "$NAMESPACE" \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

if [[ -z "$ALB_HOSTNAME" ]]; then
    echo "ALB hostname is not available yet."
    exit 1
fi

echo "ALB hostname: $ALB_HOSTNAME"

step "11. Verify HTTP endpoints"

curl --fail --silent --show-error \
    --retry 10 \
    --retry-delay 10 \
    --retry-connrefused \
    --max-time 15 \
    "http://$ALB_HOSTNAME/" \
    -o /dev/null

echo "Frontend HTTP check passed."

curl --fail --silent --show-error \
    --retry 10 \
    --retry-delay 10 \
    --retry-connrefused \
    --max-time 15 \
    "http://$ALB_HOSTNAME/api/products"

echo
echo "Backend API check passed."

step "12. Verification summary"

echo "EKS cluster: $CLUSTER_NAME"
echo "Argo CD: Synced and Healthy"
echo "PostgreSQL storage: Bound"
echo "Application URL: http://$ALB_HOSTNAME"
echo "All configured verification checks passed."
