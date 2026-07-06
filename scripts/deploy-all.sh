#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="${OPENSHELL_NAMESPACE:-openshell}"
GATEWAY_NAME="${OPENSHELL_GATEWAY_NAME:-k8s}"

GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_step() {
    echo -e "${BLUE}==>${NC} $*"
}

main() {
    echo "=========================================="
    echo "  OpenShell Full Deployment"
    echo "=========================================="
    echo ""

    # Deploy to cluster
    log_step "Deploying to Kubernetes..."
    bash "${SCRIPT_DIR}/deploy.sh"

    # Get route hostname
    ROUTE_HOST=""
    if command -v oc &> /dev/null; then
        ROUTE_HOST=$(oc get route openshell -n "${NAMESPACE}" -o jsonpath='{.spec.host}' 2>/dev/null || true)
    fi

    # Add gateway
    if [ -n "${ROUTE_HOST}" ]; then
        # Wait for route to propagate
        log_step "Waiting for route to propagate..."
        sleep 5

        log_step "Adding gateway to CLI..."
        openshell gateway remove "${GATEWAY_NAME}" 2>/dev/null || true
        openshell gateway add "https://${ROUTE_HOST}" --name "${GATEWAY_NAME}" --local

        # Setup local CLI certificates after gateway is added
        log_step "Setting up local CLI certificates..."
        bash "${SCRIPT_DIR}/setup-local-cli.sh" "${GATEWAY_NAME}"

        echo ""
        log_info "✓ Deployment complete!"
        echo ""
        log_info "Gateway added: ${ROUTE_HOST}"
        echo ""
        log_info "Try it:"
        echo "  openshell sandbox create test"
        echo "  openshell sandbox list"
    else
        echo ""
        log_info "✓ Cluster deployment complete!"
        echo ""
        log_info "Manual step - add gateway:"
        echo "  openshell gateway add https://<route-hostname> --name ${GATEWAY_NAME} --local"
    fi
}

main "$@"