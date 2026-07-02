# TLS Configuration for OpenShell Kubernetes Deployment

## Overview

This deployment uses **TLS with self-signed certificates** by default. The configuration has been set up to enable secure communication between:
- CLI clients and the gateway
- Sandboxes and the gateway (mTLS)
- Internal Kubernetes service communication

## Architecture

### Certificate Structure

The deployment generates the following certificates:

1. **CA Certificate** (`ca.crt`, `ca.key`)
   - Root certificate authority for signing server certificates
   - Used by clients to trust the gateway's certificate

2. **Server Certificate** (`server.crt`, `server.key`)
   - Gateway's TLS certificate
   - Signed by the CA certificate
   - Includes Subject Alternative Names (SANs):
     - `openshell`
     - `openshell.openshell`
     - `openshell.openshell.svc`
     - `openshell.openshell.svc.cluster.local`
     - `localhost`
     - `127.0.0.1`

3. **Client CA Certificate** (`client-ca.crt`, `client-ca.key`)
   - Separate CA for mTLS from sandbox pods
   - Used by the gateway to verify sandbox connections

4. **JWT Signing Key** (`jwt-signing-key`)
   - Used for signing sandbox authentication tokens

### TLS Configuration

#### Gateway Configuration (`gateway.toml`)

```toml
[openshell.gateway]
bind_address = "0.0.0.0:8443"
client_tls_secret_name = "openshell-server-client-ca"

[openshell.gateway.tls]
cert_path = "/etc/openshell/tls/tls.crt"
key_path = "/etc/openshell/tls/tls.key"
client_ca_path = "/etc/openshell/client-ca/ca.crt"

[openshell.drivers.kubernetes]
grpc_endpoint = "https://openshell.openshell.svc.cluster.local:8443"
```

#### Kubernetes Secrets

Three secrets are created in the `openshell` namespace:

1. **openshell-server-tls** (type: generic)
   - `tls.crt`: Server certificate
   - `tls.key`: Server private key
   - `ca.crt`: CA certificate (for client trust)

2. **openshell-server-client-ca** (type: generic)
   - `ca.crt`: Client CA certificate for mTLS

3. **openshell-sandbox-jwt-signing-secret** (type: generic)
   - `key`: JWT signing key

## Client Connection with Self-Signed Certificates

### Problem

Self-signed certificates are not trusted by default. When connecting to the gateway, clients will encounter certificate verification errors unless they explicitly trust the CA certificate.

### Solution

Extract the CA certificate from the Kubernetes secret and provide it to the OpenShell CLI:

```bash
# 1. Port-forward to the gateway
kubectl -n openshell port-forward svc/openshell 8443:8443

# 2. Extract the CA certificate
kubectl -n openshell get secret openshell-server-tls \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/openshell-ca.crt

# 3. Add gateway with CA certificate
openshell gateway add k8s --url https://localhost:8443 --ca /tmp/openshell-ca.crt

# 4. Create and connect to a sandbox
openshell sandbox create test
openshell sandbox connect test
```

### Why This Works

1. The `--ca` flag tells the OpenShell CLI to trust certificates signed by the specified CA
2. The gateway's server certificate is signed by this CA
3. The CLI can verify the certificate chain and establish a trusted TLS connection

## Production Recommendations

Self-signed certificates are suitable for:
- Development environments
- Testing
- Internal clusters without external access

For production deployments, consider:

### 1. cert-manager with Let's Encrypt

```bash
# Install cert-manager
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml

# Create a ClusterIssuer for Let's Encrypt
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: your-email@example.com
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
    - http01:
        ingress:
          class: nginx
EOF

# Create a Certificate resource
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: openshell-tls
  namespace: openshell
spec:
  secretName: openshell-server-tls
  issuerRef:
    name: letsencrypt-prod
    kind: ClusterIssuer
  dnsNames:
  - openshell.example.com
EOF
```

**Benefits:**
- Automatically renewed certificates
- Trusted by all browsers and clients
- No need to distribute CA certificates

### 2. Corporate PKI

Use your organization's certificate authority:

```bash
# Provide certificates from your PKI
kubectl -n openshell create secret generic openshell-server-tls \
  --from-file=tls.crt=/path/to/corp-cert.crt \
  --from-file=tls.key=/path/to/corp-cert.key \
  --from-file=ca.crt=/path/to/corp-ca.crt
```

**Benefits:**
- Centralized certificate management
- Compliance with corporate security policies
- Integration with existing infrastructure

### 3. Cloud Provider Certificate Services

- **AWS Certificate Manager (ACM)** with AWS Load Balancer Controller
- **Google Cloud Certificate Manager** with GKE Ingress
- **Azure Key Vault** with Application Gateway

## Security Considerations

### TLS Version and Ciphers

The gateway uses Rust's `rustls` library, which:
- Only supports TLS 1.2 and 1.3
- Uses secure cipher suites by default
- Rejects weak or deprecated algorithms

### mTLS for Sandbox Communication

Sandboxes authenticate to the gateway using:
1. **Client certificates** signed by the client CA
2. **JWT tokens** for additional authentication

This provides defense-in-depth security.

### Certificate Rotation

For self-signed certificates:
```bash
# Regenerate certificates
cd scripts
./generate-certs.sh

# Update secrets
cd ..
scripts/deploy.sh
```

For cert-manager, rotation is automatic before expiration.

## Troubleshooting

### Certificate Verification Fails

**Symptom:** `certificate verify failed: self signed certificate in certificate chain`

**Solution:** Ensure you're using the `--ca` flag with the correct CA certificate:
```bash
kubectl -n openshell get secret openshell-server-tls \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/openshell-ca.crt
openshell gateway add k8s --url https://localhost:8443 --ca /tmp/openshell-ca.crt
```

### Sandbox Pods Cannot Connect to Gateway

**Symptom:** Sandbox logs show connection errors to the gateway

**Possible causes:**
1. Incorrect `grpc_endpoint` in configuration
2. Missing or incorrect client CA configuration
3. Network policies blocking traffic

**Solution:**
```bash
# Check gateway logs
kubectl -n openshell logs -l app.kubernetes.io/name=openshell

# Verify grpc_endpoint is set correctly
kubectl -n openshell get configmap openshell-gateway-config -o yaml

# Should show: grpc_endpoint = "https://openshell.openshell.svc.cluster.local:8443"
```

### Certificate SANs Don't Match

**Symptom:** `certificate is valid for X, not Y`

**Solution:** Ensure you're connecting using a name that's in the certificate's SANs:
- Use `https://localhost:8443` when port-forwarding
- Use `https://openshell.openshell.svc.cluster.local:8443` from within the cluster
- Add additional SANs to `scripts/generate-certs.sh` if needed

## Verification

### Verify TLS is Enabled

```bash
# Check that the gateway is listening on 8443
kubectl -n openshell get svc openshell
# Should show port 8443

# Check TLS configuration in ConfigMap
kubectl -n openshell get configmap openshell-gateway-config -o yaml | grep -A 3 "tls"

# Test TLS connection
openssl s_client -connect localhost:8443 -showcerts
```

### Verify Certificates

```bash
# View server certificate details
kubectl -n openshell get secret openshell-server-tls \
  -o jsonpath='{.data.tls\.crt}' | base64 -d | openssl x509 -text -noout

# Check SANs
kubectl -n openshell get secret openshell-server-tls \
  -o jsonpath='{.data.tls\.crt}' | base64 -d | \
  openssl x509 -text -noout | grep -A1 "Subject Alternative Name"
```

## Summary

- **TLS is enabled** on all gateway connections (port 8443)
- **Self-signed certificates** require clients to trust the CA
- **Extract the CA certificate** from the secret and use `--ca` flag
- **For production**, use cert-manager, corporate PKI, or cloud provider certificates
- **Never disable TLS** in production environments