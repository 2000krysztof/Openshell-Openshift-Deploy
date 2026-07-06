#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
MANIFESTS_DIR="${PROJECT_DIR}/manifests"
CERTS_DIR="${PROJECT_DIR}/certs"
VALUES_DIR="${PROJECT_DIR}/values"

# Source configuration if it exists
if [[ -f "${VALUES_DIR}/deployment-config.env" ]]; then
    # shellcheck source=/dev/null
    source "${VALUES_DIR}/deployment-config.env"
fi

# Configuration with defaults
NAMESPACE="${OPENSHELL_NAMESPACE:-openshell}"
GATEWAY_IMAGE="${OPENSHELL_GATEWAY_IMAGE:-ghcr.io/nvidia/openshell/gateway:latest}"
SANDBOX_IMAGE="${OPENSHELL_SANDBOX_IMAGE:-ghcr.io/nvidia/openshell/sandbox:latest}"
SUPERVISOR_IMAGE="${OPENSHELL_SUPERVISOR_IMAGE:-ghcr.io/nvidia/openshell/supervisor:latest}"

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

# Check prerequisites
check_prerequisites() {
    log_step "Checking prerequisites..."

    # Check kubectl
    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed. Please install it and try again."
        exit 1
    fi

    # Check cluster connectivity
    if ! kubectl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster. Please check your kubeconfig."
        exit 1
    fi

    log_info "kubectl: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
    log_info "Cluster: $(kubectl cluster-info | head -1)"
}

# Install or verify agent-sandbox controller
install_agent_sandbox() {
    log_step "Checking Agent Sandbox controller..."

    # Check if CRD exists
    if ! kubectl get crd sandboxes.agents.x-k8s.io &> /dev/null; then
        log_info "Agent Sandbox CRD not found. Installing..."

        # Check if we have permissions to install CRDs
        if ! kubectl auth can-i create customresourcedefinitions &> /dev/null; then
            log_error "Insufficient permissions to install Agent Sandbox CRD"
            log_error "You need cluster-admin permissions or ask your administrator to run:"
            log_error "  kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml"
            exit 1
        fi

        # Install the Agent Sandbox controller
        log_info "Installing Agent Sandbox controller from upstream..."
        if ! kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml; then
            log_error "Failed to install Agent Sandbox controller"
            exit 1
        fi

        log_info "Agent Sandbox controller installed successfully"

        # Wait for controller to be ready
        log_info "Waiting for Agent Sandbox controller to be ready..."
        kubectl -n agent-sandbox-system wait --for=condition=available deployment -l app=agent-sandbox-controller --timeout=120s || {
            log_warn "Controller may still be starting. Checking pod status..."
            kubectl -n agent-sandbox-system get pods -l app=agent-sandbox-controller
        }
    else
        log_info "Agent Sandbox CRD already installed"
    fi

    # Check if controller is running
    if ! kubectl -n agent-sandbox-system get pods -l app=agent-sandbox-controller &> /dev/null; then
        log_warn "Agent Sandbox controller pods not found in agent-sandbox-system namespace"
        log_warn "The controller may still be starting up"
    else
        local controller_status
        controller_status=$(kubectl -n agent-sandbox-system get pods -l app=agent-sandbox-controller -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "Unknown")
        log_info "Agent Sandbox controller status: ${controller_status}"
    fi
}

# Generate certificates if they don't exist
generate_certificates() {
    log_step "Checking certificates..."

    if [[ -f "${CERTS_DIR}/server.crt" ]] && [[ -f "${CERTS_DIR}/server.key" ]]; then
        log_info "Certificates already exist in ${CERTS_DIR}"
        read -p "Regenerate certificates? (y/N) " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            log_info "Using existing certificates"
            return
        fi
    fi

    log_info "Generating certificates..."
    bash "${SCRIPT_DIR}/generate-certs.sh"
}

# Create namespace
create_namespace() {
    log_step "Creating namespace..."

    if kubectl get namespace "${NAMESPACE}" &> /dev/null; then
        log_info "Namespace ${NAMESPACE} already exists"
    else
        kubectl apply -f "${MANIFESTS_DIR}/00-namespace.yaml"
        log_info "Namespace ${NAMESPACE} created"
    fi
}

# Create PKI secrets
create_pki_secrets() {
    log_step "Creating PKI secrets..."

    # Server TLS secret with CA certificate included for client trust
    kubectl -n "${NAMESPACE}" create secret generic openshell-server-tls \
        --from-file=tls.crt="${CERTS_DIR}/server.crt" \
        --from-file=tls.key="${CERTS_DIR}/server.key" \
        --from-file=ca.crt="${CERTS_DIR}/ca.crt" \
        --dry-run=client -o yaml | kubectl apply -f -

    # Client CA secret for mTLS verification
    kubectl -n "${NAMESPACE}" create secret generic openshell-server-client-ca \
        --from-file=ca.crt="${CERTS_DIR}/client-ca.crt" \
        --dry-run=client -o yaml | kubectl apply -f -

    # JWT signing secret
    kubectl -n "${NAMESPACE}" create secret generic openshell-sandbox-jwt-signing-secret \
        --from-file=key="${CERTS_DIR}/jwt-signing-key" \
        --dry-run=client -o yaml | kubectl apply -f -

    log_info "PKI secrets created"
}

# Apply manifests
apply_manifests() {
    log_step "Applying Kubernetes manifests..."

    # Apply RBAC
    kubectl apply -f "${MANIFESTS_DIR}/02-rbac.yaml"
    log_info "RBAC configured"

    # Apply ConfigMap
    kubectl apply -f "${MANIFESTS_DIR}/04-configmap.yaml"
    log_info "ConfigMap created"

    # Apply StatefulSet
    kubectl apply -f "${MANIFESTS_DIR}/05-gateway-statefulset.yaml"
    log_info "Gateway StatefulSet created"

    # Apply Service
    kubectl apply -f "${MANIFESTS_DIR}/06-service.yaml"
    log_info "Service created"

    # Apply SCC (OpenShift)
    kubectl apply -f "${MANIFESTS_DIR}/08-openshell-scc.yaml"
    log_info "SecurityContextConstraints created"

    # Apply Route (OpenShift)
    kubectl apply -f "${MANIFESTS_DIR}/07-route.yaml"
    log_info "Route created"
}

# Wait for gateway to be ready
wait_for_gateway() {
    log_step "Waiting for gateway to be ready..."

    kubectl -n "${NAMESPACE}" wait --for=condition=ready pod -l app.kubernetes.io/name=openshell --timeout=300s

    log_info "Gateway is ready!"
}

# Display connection info
display_connection_info() {
    log_step "Deployment complete!"
    echo ""
    log_info "Gateway pod:"
    kubectl -n "${NAMESPACE}" get pods -l app.kubernetes.io/name=openshell
    echo ""
    log_info "To connect to the gateway, run:"
    echo ""
    echo "  # Port-forward to the gateway"
    echo "  kubectl -n ${NAMESPACE} port-forward svc/openshell 8443:8443"
    echo ""
    echo "  # In another terminal, extract the CA certificate"
    echo "  kubectl -n ${NAMESPACE} get secret openshell-server-tls -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/openshell-ca.crt"
    echo ""
    echo "  # Configure the CLI with CA certificate"
    echo "  openshell gateway add k8s --url https://localhost:8443 --ca /tmp/openshell-ca.crt"
    echo ""
    echo "  # Create a sandbox"
    echo "  openshell sandbox create test"
    echo ""
    log_warn "Note: Self-signed certificates are used by default."
    log_warn "For production, consider using cert-manager with Let's Encrypt."
    echo ""
    log_info "To view logs:"
    echo "  kubectl -n ${NAMESPACE} logs -f -l app.kubernetes.io/name=openshell"
    echo ""
    log_info "To verify sandbox pods:"
    echo "  kubectl -n ${NAMESPACE} get pods -l openshell.io/sandbox-id"
    echo ""
}

# Main deployment flow
main() {
    echo "=========================================="
    echo "  OpenShell Kubernetes Deployment"
    echo "=========================================="
    echo ""

    check_prerequisites
    install_agent_sandbox
    generate_certificates
    create_namespace
    create_pki_secrets
    apply_manifests
    wait_for_gateway
    display_connection_info
}

main "$@"
