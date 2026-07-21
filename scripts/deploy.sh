#!/usr/bin/env bash
# OpenShell deployment using Helm (based on OpenShift quick reference guide)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VALUES_DIR="${PROJECT_DIR}/values"

# Source configuration if it exists
if [[ -f "${VALUES_DIR}/deployment-config.env" ]]; then
    # shellcheck source=/dev/null
    source "${VALUES_DIR}/deployment-config.env"
fi

# Configuration with defaults
NAMESPACE="${OPENSHELL_NAMESPACE:-openshell}"
GATEWAY_NAME="${OPENSHELL_GATEWAY_NAME:-k8s}"
HELM_VERSION="${OPENSHELL_HELM_VERSION:-0.0.73}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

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

    # Check oc/kubectl
    if command -v oc &> /dev/null; then
        KUBECTL_CMD="oc"
        log_info "Using OpenShift CLI (oc)"
    elif command -v kubectl &> /dev/null; then
        KUBECTL_CMD="kubectl"
        log_info "Using kubectl"
    else
        log_error "Neither oc nor kubectl is installed. Please install one and try again."
        exit 1
    fi

    # Check helm
    if ! command -v helm &> /dev/null; then
        log_error "Helm is not installed. Please install it and try again."
        exit 1
    fi

    # Check cluster connectivity
    if ! ${KUBECTL_CMD} cluster-info &> /dev/null; then
        log_error "Cannot connect to cluster. Please check your kubeconfig."
        exit 1
    fi

    log_info "Cluster: $(${KUBECTL_CMD} cluster-info | head -1)"
}

# Create namespace and setup permissions
setup_namespace() {
    log_step "Setting up namespace..."

    # Create namespace
    ${KUBECTL_CMD} create namespace "${NAMESPACE}" --dry-run=client -o yaml | ${KUBECTL_CMD} apply -f -
    log_info "Namespace ${NAMESPACE} created/verified"

    # Add SCC permissions for OpenShift
    if [[ "${KUBECTL_CMD}" == "oc" ]]; then
        log_info "Adding SCC permissions for OpenShift..."
        oc adm policy add-scc-to-user privileged -z openshell-sandbox -n "${NAMESPACE}" 2>/dev/null || true
    fi
}

# Install OpenShell via Helm
install_helm() {
    log_step "Installing OpenShell via Helm..."

    # Detect route hostname for certificate SANs (OpenShift)
    HELM_EXTRA_ARGS=""
    if [[ "${KUBECTL_CMD}" == "oc" ]]; then
        # Get the ingress domain
        INGRESS_DOMAIN=$(oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}' 2>/dev/null || true)
        if [[ -n "${INGRESS_DOMAIN}" ]]; then
            ROUTE_HOSTNAME="openshell-${NAMESPACE}.${INGRESS_DOMAIN}"
            log_info "Adding route hostname to certificate SANs: ${ROUTE_HOSTNAME}"
            HELM_EXTRA_ARGS="--set pkiInitJob.serverDnsNames[0]=${ROUTE_HOSTNAME}"
        fi
    fi

    # Add custom image overrides if specified
    if [[ -n "${OPENSHELL_GATEWAY_IMAGE:-}" ]]; then
        log_info "Using custom gateway image: ${OPENSHELL_GATEWAY_IMAGE}"
        HELM_EXTRA_ARGS="${HELM_EXTRA_ARGS} --set image.repository=$(echo ${OPENSHELL_GATEWAY_IMAGE} | cut -d: -f1) --set image.tag=$(echo ${OPENSHELL_GATEWAY_IMAGE} | cut -d: -f2)"
    fi

    if [[ -n "${OPENSHELL_SUPERVISOR_IMAGE:-}" ]]; then
        log_info "Using custom supervisor image: ${OPENSHELL_SUPERVISOR_IMAGE}"
        HELM_EXTRA_ARGS="${HELM_EXTRA_ARGS} --set supervisor.image.repository=$(echo ${OPENSHELL_SUPERVISOR_IMAGE} | cut -d: -f1) --set supervisor.image.tag=$(echo ${OPENSHELL_SUPERVISOR_IMAGE} | cut -d: -f2)"
    fi

    if [[ -n "${OPENSHELL_SANDBOX_IMAGE:-}" ]]; then
        log_info "Using custom sandbox image: ${OPENSHELL_SANDBOX_IMAGE}"
        HELM_EXTRA_ARGS="${HELM_EXTRA_ARGS} --set sandboxImage=${OPENSHELL_SANDBOX_IMAGE}"
    fi

    # Check if already installed
    if helm list -n "${NAMESPACE}" | grep -q "^openshell"; then
        log_info "OpenShell already installed, upgrading..."
        helm upgrade openshell oci://ghcr.io/nvidia/openshell/helm-chart \
            --version "${HELM_VERSION}" \
            --namespace "${NAMESPACE}" \
            --set podSecurityContext.fsGroup=null \
            --set securityContext.runAsUser=null \
            --set server.auth.allowUnauthenticatedUsers=true \
            ${HELM_EXTRA_ARGS}
    else
        log_info "Installing OpenShell..."
        helm install openshell oci://ghcr.io/nvidia/openshell/helm-chart \
            --version "${HELM_VERSION}" \
            --namespace "${NAMESPACE}" \
            --set podSecurityContext.fsGroup=null \
            --set securityContext.runAsUser=null \
            --set server.auth.allowUnauthenticatedUsers=true \
            ${HELM_EXTRA_ARGS}
    fi

    log_info "OpenShell installed successfully"
}

# Wait for deployment
wait_for_deployment() {
    log_step "Waiting for OpenShell to be ready..."

    ${KUBECTL_CMD} -n "${NAMESPACE}" rollout status statefulset/openshell --timeout=300s

    log_info "OpenShell is ready!"
}

# Create OpenShift route
create_route() {
    log_step "Creating OpenShift route..."

    if [[ "${KUBECTL_CMD}" == "oc" ]]; then
        # Create route pointing to port 8080 (Helm's default)
        cat <<EOF | ${KUBECTL_CMD} apply -f -
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: openshell
  namespace: ${NAMESPACE}
spec:
  to:
    kind: Service
    name: openshell
  port:
    targetPort: grpc
  tls:
    termination: passthrough
EOF
        log_info "Route created"

        # Wait a moment for route to propagate
        sleep 2
    else
        log_info "Not on OpenShift, skipping route creation"
    fi
}

# Install Agent Sandbox CRD
install_agent_sandbox() {
    log_step "Installing Agent Sandbox CRD..."

    if kubectl get crd sandboxes.agents.x-k8s.io &> /dev/null; then
        log_info "Agent Sandbox CRD already installed"
        return
    fi

    log_info "Installing Agent Sandbox controller..."
    kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/sandbox-with-extensions.yaml

    # Wait for controller to be ready
    log_info "Waiting for Agent Sandbox controller..."
    kubectl -n agent-sandbox-system wait --for=condition=available deployment -l app=agent-sandbox-controller --timeout=120s || {
        log_warn "Controller may still be starting. Checking pod status..."
        kubectl -n agent-sandbox-system get pods -l app=agent-sandbox-controller
    }

    log_info "Agent Sandbox CRD installed"
}

# Setup CLI configuration
setup_cli() {
    log_step "Setting up CLI configuration..."

    # Get route hostname (OpenShift) or use port-forward (vanilla K8s)
    GATEWAY_URL=""
    if [[ "${KUBECTL_CMD}" == "oc" ]]; then
        ROUTE_HOST=$(oc get route openshell -n "${NAMESPACE}" -o jsonpath='{.spec.host}' 2>/dev/null || true)
        if [[ -n "${ROUTE_HOST}" ]]; then
            GATEWAY_URL="https://${ROUTE_HOST}"
            log_info "Using OpenShift route: ${ROUTE_HOST}"
        fi
    fi

    # Fallback to localhost (assumes port-forward)
    if [[ -z "${GATEWAY_URL}" ]]; then
        GATEWAY_URL="https://127.0.0.1:8080"
        log_warn "No route found. Use port-forward to access gateway:"
        log_warn "  ${KUBECTL_CMD} -n ${NAMESPACE} port-forward svc/openshell 8080:8080"
    fi

    # Remove existing gateway if present
    openshell gateway remove "${GATEWAY_NAME}" 2>/dev/null || true

    # Add gateway
    log_info "Adding gateway to CLI..."
    openshell gateway add "${GATEWAY_URL}" --local --name "${GATEWAY_NAME}"

    # Extract TLS certificates from Kubernetes secrets
    log_info "Extracting TLS certificates..."
    CLI_CONFIG_DIR="${HOME}/.config/openshell/gateways/${GATEWAY_NAME}"
    MTLS_DIR="${CLI_CONFIG_DIR}/mtls"

    mkdir -p "${MTLS_DIR}"

    ${KUBECTL_CMD} -n "${NAMESPACE}" get secret openshell-client-tls \
        -o jsonpath='{.data.ca\.crt}' | base64 -d > "${MTLS_DIR}/ca.crt"

    ${KUBECTL_CMD} -n "${NAMESPACE}" get secret openshell-client-tls \
        -o jsonpath='{.data.tls\.crt}' | base64 -d > "${MTLS_DIR}/tls.crt"

    ${KUBECTL_CMD} -n "${NAMESPACE}" get secret openshell-client-tls \
        -o jsonpath='{.data.tls\.key}' | base64 -d > "${MTLS_DIR}/tls.key"

    chmod 600 "${MTLS_DIR}/tls.key"

    log_info "CLI configured successfully"
}

# Display usage information
display_info() {
    log_step "Deployment complete!"
    echo ""
    log_info "Gateway: ${GATEWAY_NAME}"
    echo ""
    log_info "Check status:"
    echo "  openshell status"
    echo ""
    log_info "Create a sandbox:"
    echo "  openshell sandbox create --name test"
    echo ""
    log_info "List sandboxes:"
    echo "  openshell sandbox list"
    echo ""
}

# Main deployment flow
main() {
    echo "=========================================="
    echo "  OpenShell Helm Deployment"
    echo "=========================================="
    echo ""

    check_prerequisites
    install_agent_sandbox
    setup_namespace
    install_helm
    wait_for_deployment
    create_route
    setup_cli
    display_info
}

main "$@"