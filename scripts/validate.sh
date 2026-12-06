#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export TF_PLUGIN_CACHE_DIR="${TF_PLUGIN_CACHE_DIR:-$HOME/.terraform.d/plugin-cache}"

mkdir -p "$TF_PLUGIN_CACHE_DIR"

VALIDATION_DIR=$(mktemp -d "$HOME/minishop-validation.XXXXXX")

trap 'rm -rf -- "$VALIDATION_DIR"' EXIT

echo "Checking Terraform formatting..."

terraform -chdir="$ROOT_DIR" fmt -check -recursive

echo "Preparing temporary validation environment..."

cp -r "$ROOT_DIR/modules" "$VALIDATION_DIR/"

mkdir -p "$VALIDATION_DIR/environments/prod"
mkdir -p "$VALIDATION_DIR/bootstrap"

cp "$ROOT_DIR"/environments/prod/*.tf \
   "$VALIDATION_DIR/environments/prod/"

cp "$ROOT_DIR/environments/prod/.terraform.lock.hcl" \
   "$VALIDATION_DIR/environments/prod/"

cp "$ROOT_DIR"/bootstrap/*.tf \
   "$VALIDATION_DIR/bootstrap/"

cp "$ROOT_DIR/bootstrap/.terraform.lock.hcl" \
   "$VALIDATION_DIR/bootstrap/"

echo "Validating bootstrap configuration..."

terraform -chdir="$VALIDATION_DIR/bootstrap" init -backend=false
terraform -chdir="$VALIDATION_DIR/bootstrap" validate

echo "Validating production configuration..."

terraform -chdir="$VALIDATION_DIR/environments/prod" init -backend=false
terraform -chdir="$VALIDATION_DIR/environments/prod" validate

echo "All Terraform configurations validated successfully."
