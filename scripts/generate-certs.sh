#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Generate TLS certificates for OpenShell gateway
# This script creates:
# 1. CA certificate and key
# 2. Server certificate for the gateway (with mTLS)
# 3. Client CA certificate
# 4. JWT signing key for sandbox authentication

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="${SCRIPT_DIR}/../certs"
NAMESPACE="${OPENSHELL_NAMESPACE:-openshell}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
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

# Auto-detect OpenShift route hostname if oc is available
ROUTE_HOSTNAME=""
if command -v oc &> /dev/null; then
    INGRESS_DOMAIN=$(oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}' 2>/dev/null || true)
    if [ -n "$INGRESS_DOMAIN" ]; then
        ROUTE_HOSTNAME="openshell-${NAMESPACE}.${INGRESS_DOMAIN}"
        log_info "Detected OpenShift route hostname: ${ROUTE_HOSTNAME}"
    fi
fi


# Check if openssl is available
if ! command -v openssl &> /dev/null; then
    log_error "openssl is not installed. Please install it and try again."
    exit 1
fi

# Create certs directory
mkdir -p "${CERTS_DIR}"

log_info "Generating PKI certificates in ${CERTS_DIR}"

# 1. Generate CA certificate and key
log_info "Generating CA certificate..."
openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
    -keyout "${CERTS_DIR}/ca.key" \
    -out "${CERTS_DIR}/ca.crt" \
    -subj "/CN=OpenShell CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign"

# 2. Generate server private key
log_info "Generating server private key..."
openssl genrsa -out "${CERTS_DIR}/server.key" 4096

# 3. Create server certificate signing request
log_info "Creating server CSR..."
cat > "${CERTS_DIR}/server-san.cnf" <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = openshell.${NAMESPACE}.svc.cluster.local

[v3_req]
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth, clientAuth
subjectAltName = @alt_names

[alt_names]
DNS.1 = openshell
DNS.2 = openshell.${NAMESPACE}
DNS.3 = openshell.${NAMESPACE}.svc
DNS.4 = openshell.${NAMESPACE}.svc.cluster.local
DNS.5 = localhost
IP.1 = 127.0.0.1
EOF

# Add route hostname if detected
if [ -n "${ROUTE_HOSTNAME}" ]; then
    cat >> "${CERTS_DIR}/server-san.cnf" <<EOF
DNS.6 = ${ROUTE_HOSTNAME}
EOF
fi

cat >> "${CERTS_DIR}/server-san.cnf" <<'EOF'
EOF

openssl req -new -key "${CERTS_DIR}/server.key" \
    -out "${CERTS_DIR}/server.csr" \
    -config "${CERTS_DIR}/server-san.cnf"

# 4. Sign server certificate with CA
log_info "Signing server certificate..."
openssl x509 -req -in "${CERTS_DIR}/server.csr" \
    -CA "${CERTS_DIR}/ca.crt" \
    -CAkey "${CERTS_DIR}/ca.key" \
    -CAcreateserial \
    -out "${CERTS_DIR}/server.crt" \
    -days 825 \
    -sha256 \
    -extensions v3_req \
    -extfile "${CERTS_DIR}/server-san.cnf"

# 5. Generate client CA certificate and key (for mTLS from sandboxes)
log_info "Generating client CA certificate..."
openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
    -keyout "${CERTS_DIR}/client-ca.key" \
    -out "${CERTS_DIR}/client-ca.crt" \
    -subj "/CN=OpenShell Client CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign"

# 6. Generate JWT signing key for sandbox authentication
log_info "Generating JWT signing key..."
openssl rand -base64 64 > "${CERTS_DIR}/jwt-signing-key"

# Clean up intermediate files
rm -f "${CERTS_DIR}/server.csr" "${CERTS_DIR}/server-san.cnf" "${CERTS_DIR}/ca.srl"

log_info "Certificate generation complete!"
log_info ""
log_info "Generated files:"
log_info "  - ${CERTS_DIR}/ca.crt (CA certificate)"
log_info "  - ${CERTS_DIR}/ca.key (CA private key)"
log_info "  - ${CERTS_DIR}/server.crt (Server certificate)"
log_info "  - ${CERTS_DIR}/server.key (Server private key)"
log_info "  - ${CERTS_DIR}/client-ca.crt (Client CA certificate)"
log_info "  - ${CERTS_DIR}/client-ca.key (Client CA private key)"
log_info "  - ${CERTS_DIR}/jwt-signing-key (JWT signing key)"
log_info ""
log_info "Verify server certificate:"
log_info "  openssl x509 -in ${CERTS_DIR}/server.crt -text -noout | grep -A1 'Subject Alternative Name'"
