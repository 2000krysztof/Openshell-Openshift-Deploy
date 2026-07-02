#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="${SCRIPT_DIR}/../certs"
GATEWAY_NAME="${1:-k8s}"
CLI_CONFIG_DIR="${HOME}/.config/openshell/gateways/${GATEWAY_NAME}"
MTLS_DIR="${CLI_CONFIG_DIR}/mtls"

# Colors
GREEN='\033[0;32m'
NC='\033[0m'

echo -e "${GREEN}[INFO]${NC} Setting up CLI config for gateway: ${GATEWAY_NAME}"

# Create directories
mkdir -p "${CLI_CONFIG_DIR}"
mkdir -p "${MTLS_DIR}"

# Copy server CA certificate (for TLS verification)
cp "${CERTS_DIR}/ca.crt" "${CLI_CONFIG_DIR}/ca.crt"
cp "${CERTS_DIR}/ca.crt" "${MTLS_DIR}/ca.crt"
echo -e "${GREEN}[INFO]${NC} Copied server CA certificate"

# Generate client certificate signed by client-ca
echo -e "${GREEN}[INFO]${NC} Generating client mTLS certificate..."

# Generate client private key
openssl genrsa -out "${MTLS_DIR}/tls.key" 2048

# Create client cert config
cat > "${MTLS_DIR}/client.cnf" <<EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no

[req_distinguished_name]
CN = openshell-cli

[v3_req]
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = clientAuth
EOF

# Generate client CSR
openssl req -new -key "${MTLS_DIR}/tls.key" \
    -out "${MTLS_DIR}/tls.csr" \
    -config "${MTLS_DIR}/client.cnf"

# Sign client cert with client CA
openssl x509 -req -in "${MTLS_DIR}/tls.csr" \
    -CA "${CERTS_DIR}/client-ca.crt" \
    -CAkey "${CERTS_DIR}/client-ca.key" \
    -CAcreateserial \
    -out "${MTLS_DIR}/tls.crt" \
    -days 825 \
    -sha256 \
    -extensions v3_req \
    -extfile "${MTLS_DIR}/client.cnf"

# Clean up
rm -f "${MTLS_DIR}/client.cnf"

# Clean up CSR
rm -f "${MTLS_DIR}/tls.csr"

# Set proper permissions
chmod 600 "${MTLS_DIR}/tls.key"

echo -e "${GREEN}[INFO]${NC} Setup complete!"
echo -e "${GREEN}[INFO]${NC} Add gateway with:"
echo "  openshell gateway add https://<hostname> --name ${GATEWAY_NAME} --local"