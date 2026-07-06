#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VALUES_DIR="${PROJECT_DIR}/values"

# Source configuration if it exists
if [[ -f "${VALUES_DIR}/deployment-config.env" ]]; then
    # shellcheck source=/dev/null
    source "${VALUES_DIR}/deployment-config.env"
fi

NAMESPACE="${OPENSHELL_NAMESPACE:-openshell}"
GATEWAY_NAME="${OPENSHELL_GATEWAY_NAME:-k8s}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*"
}

log_step() {
    echo -e "${BLUE}==>${NC} $*"
}

echo "=========================================="
echo "  OpenShell Cleanup"
echo "=========================================="
echo ""

log_warn "This will delete the OpenShell deployment from the ${NAMESPACE} namespace"
read -p "Are you sure you want to continue? (y/N) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    log_info "Cleanup cancelled"
    exit 0
fi

# Remove gateway from CLI
if command -v openshell &> /dev/null; then
    log_step "Removing gateway '${GATEWAY_NAME}' from openshell CLI..."
    openshell gateway remove "${GATEWAY_NAME}" 2>/dev/null || log_warn "Gateway '${GATEWAY_NAME}' not found in CLI"
fi

# Delete namespace (this cascades to all resources)
log_step "Deleting namespace ${NAMESPACE}..."
kubectl delete namespace "${NAMESPACE}" --ignore-not-found=true

# Delete ClusterRole and ClusterRoleBinding
log_step "Deleting cluster-scoped RBAC resources..."
kubectl delete clusterrole openshell-gateway --ignore-not-found=true
kubectl delete clusterrolebinding openshell-gateway --ignore-not-found=true

log_info "OpenShell deployment cleaned up!"
echo ""

# Optionally remove Agent Sandbox controller
read -p "Do you want to remove the Agent Sandbox controller as well? (y/N) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    log_step "Removing Agent Sandbox controller..."
    kubectl delete -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml --ignore-not-found=true
    log_info "Agent Sandbox controller removed"
fi

# Optionally remove generated certificates
read -p "Do you want to remove generated certificates from ${PROJECT_DIR}/certs? (y/N) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    log_step "Removing certificates..."
    rm -rf "${PROJECT_DIR}/certs"
    log_info "Certificates removed"
fi

log_info "Cleanup complete!"