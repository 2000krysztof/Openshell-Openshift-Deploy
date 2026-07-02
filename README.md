# OpenShell Kubernetes Deployment

This directory contains YAML manifests and scripts to deploy OpenShell to a Kubernetes cluster with TLS enabled.

## Quick Start

### Prerequisites

- Kubernetes cluster (1.29+) or OpenShift 4.x with RBAC enabled
- `kubectl` or `oc` CLI configured to access your cluster
- `openssl` installed (for certificate generation)
- `openshell` CLI installed (for connecting to the gateway)
- Cluster admin access or sufficient RBAC permissions

### One-Command Deploy

```bash
# Complete deployment including cluster setup and local CLI configuration
cd scripts
./deploy-all.sh
```

This script will:
1. Install Agent Sandbox CRDs and controller (if needed)
2. Generate TLS certificates with auto-detected route hostname
3. Deploy gateway to the `openshell` namespace
4. Create OpenShift Route (if on OpenShift)
5. Setup local CLI certificates
6. Add gateway to your OpenShell CLI

### Manual Deploy (Step-by-Step)

If you prefer manual control:

```bash
# 1. Deploy to cluster
cd scripts
./deploy.sh

# 2. Setup local CLI certificates
./setup-local-cli.sh

# 3. Add gateway to CLI
# For OpenShift (with route):
ROUTE_HOST=$(oc get route openshell -n openshell -o jsonpath='{.spec.host}')
openshell gateway add https://$ROUTE_HOST --name k8s --local

# For Kubernetes (with port-forward):
kubectl -n openshell port-forward svc/openshell 8443:8443 &
openshell gateway add https://localhost:8443 --name k8s --local
```

### Connect to the Gateway

If you used `deploy-all.sh`, the gateway is already configured. Test it:

```bash
# Create a test sandbox
openshell sandbox create test

# List sandboxes
openshell sandbox list

# Connect to the sandbox
openshell sandbox connect test
```

### Manual Connection (if not using deploy-all.sh)

**For OpenShift (with Route):**
```bash
# Get route hostname
ROUTE_HOST=$(oc get route openshell -n openshell -o jsonpath='{.spec.host}')

# Setup local certificates
cd scripts
./setup-local-cli.sh

# Add gateway
openshell gateway add https://$ROUTE_HOST --name k8s --local
```

**For Kubernetes (with port-forward):**
```bash
# Port-forward to the gateway
kubectl -n openshell port-forward svc/openshell 8443:8443 &

# Setup local certificates
cd scripts
./setup-local-cli.sh

# Add gateway
openshell gateway add https://localhost:8443 --name k8s --local
```

**Note on Self-Signed Certificates:**
The deployment uses self-signed certificates by default. The `setup-local-cli.sh` script:
1. Copies the CA certificate to `~/.config/openshell/gateways/k8s/ca.crt`
2. Generates client mTLS certificates for authentication
3. Enables secure connection without browser authentication

For production deployments, consider using:
- **cert-manager** with Let's Encrypt for automated certificate management
- **Your organization's PKI** for enterprise deployments
- **Cloud provider certificate services** for managed Kubernetes clusters

## Directory Structure

```
openshellDeployment/
├── manifests/              # Kubernetes YAML manifests
│   ├── 00-namespace.yaml          # Namespace definition
│   ├── 01-agent-sandbox-prereq.yaml  # Reference for prerequisites
│   ├── 02-rbac.yaml               # RBAC (ServiceAccounts, Roles, Bindings)
│   ├── 03-pki-secrets.yaml        # Placeholder (secrets created by script)
│   ├── 04-configmap.yaml          # Gateway configuration
│   ├── 05-gateway-statefulset.yaml  # Gateway StatefulSet
│   └── 06-service.yaml            # Gateway Service
├── scripts/                # Deployment automation scripts
│   ├── deploy.sh          # Main deployment script
│   ├── generate-certs.sh  # Certificate generation script
│   └── cleanup.sh         # Cleanup script
├── values/                 # Configuration values
│   └── deployment-config.env  # Environment variables for deployment
├── certs/                  # Generated certificates (git-ignored)
├── DEPLOYMENT_CHECKLIST.md  # Detailed deployment checklist
└── README.md              # This file
```

## Configuration

### Basic Configuration

Edit `values/deployment-config.env` to customize:

- `OPENSHELL_NAMESPACE` - Kubernetes namespace (default: `openshell`)
- `OPENSHELL_GATEWAY_IMAGE` - Gateway container image
- `OPENSHELL_SANDBOX_IMAGE` - Sandbox container image
- `OPENSHELL_SUPERVISOR_IMAGE` - Supervisor container image

### Advanced Configuration

#### Using a Specific Version

```bash
export OPENSHELL_GATEWAY_IMAGE="ghcr.io/nvidia/openshell/gateway:v0.6.0"
export OPENSHELL_SANDBOX_IMAGE="ghcr.io/nvidia/openshell/sandbox:v0.6.0"
export OPENSHELL_SUPERVISOR_IMAGE="ghcr.io/nvidia/openshell/supervisor:v0.6.0"
```

#### Using Development Builds

```bash
export OPENSHELL_GATEWAY_IMAGE="ghcr.io/nvidia/openshell/gateway:dev"
export OPENSHELL_SANDBOX_IMAGE="ghcr.io/nvidia/openshell/sandbox:dev"
export OPENSHELL_SUPERVISOR_IMAGE="ghcr.io/nvidia/openshell/supervisor:dev"
```

#### Gateway Configuration

Edit `manifests/04-configmap.yaml` to modify gateway behavior:

- Database URL (SQLite by default)
- TLS settings
- Kubernetes driver configuration
- Logging level and format

#### Resource Limits

Edit `manifests/05-gateway-statefulset.yaml` to adjust:

```yaml
resources:
  requests:
    cpu: 100m
    memory: 256Mi
  limits:
    cpu: 1000m
    memory: 1Gi
```

#### Storage

Default storage sizes:
- Gateway database PVC: 10Gi
- Sandbox workspace PVC: 2Gi (per sandbox)

Modify these in:
- `manifests/05-gateway-statefulset.yaml` (gateway database)
- `manifests/04-configmap.yaml` (sandbox workspace default)

## TLS Certificates

Certificates are automatically generated by `scripts/generate-certs.sh` during deployment.

### Certificate Details

Generated certificates:
- **CA Certificate** - Root CA for signing server certificates
- **Server Certificate** - Gateway TLS certificate with SANs:
  - `openshell`
  - `openshell.openshell.svc`
  - `openshell.openshell.svc.cluster.local`
  - `localhost`
  - `127.0.0.1`
- **Client CA** - CA for validating sandbox mTLS connections
- **JWT Signing Key** - Key for signing sandbox authentication JWTs

### Manual Certificate Generation

```bash
cd scripts
./generate-certs.sh
```

Certificates are stored in `certs/` directory (git-ignored).

### Using Custom Certificates

1. Place your certificates in the `certs/` directory:
   - `server.crt` - Server certificate
   - `server.key` - Server private key
   - `client-ca.crt` - Client CA certificate
   - `jwt-signing-key` - JWT signing key

2. Run the deployment script - it will detect existing certificates and ask if you want to regenerate them.

## Verification

### Check Gateway Status

```bash
# View gateway pods
kubectl -n openshell get pods -l app.kubernetes.io/name=openshell

# View gateway logs
kubectl -n openshell logs -f -l app.kubernetes.io/name=openshell

# Check StatefulSet status
kubectl -n openshell get statefulset openshell
```

### Check Sandbox Pods

```bash
# List sandbox pods
kubectl -n openshell get pods -l openshell.io/sandbox-id

# View sandbox Sandbox CRDs
kubectl -n openshell get sandboxes.agents.x-k8s.io
```

### Check Secrets

```bash
kubectl -n openshell get secrets
```

Expected secrets:
- `openshell-server-tls` - Server TLS certificate and key
- `openshell-server-client-ca` - Client CA certificate
- `openshell-sandbox-jwt-signing-secret` - JWT signing key

## Troubleshooting

### Gateway Pod Not Starting

Check logs:
```bash
kubectl -n openshell logs -l app.kubernetes.io/name=openshell
```

Common issues:
- **TLS certificate errors** - Regenerate certificates with `./scripts/generate-certs.sh`
- **Database errors** - Check PVC is bound: `kubectl -n openshell get pvc`
- **RBAC errors** - Verify RBAC resources: `kubectl -n openshell get role,rolebinding`

### Agent Sandbox Controller Not Found

```bash
# Verify CRD exists
kubectl get crd sandboxes.agents.x-k8s.io

# Verify controller is running
kubectl -n agent-sandbox-system get pods
```

If missing, install:
```bash
kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml
```

### Sandbox Pods Not Creating

Check:
1. Gateway logs for errors
2. Sandbox CRD status: `kubectl -n openshell get sandboxes.agents.x-k8s.io -o yaml`
3. Agent Sandbox controller logs: `kubectl -n agent-sandbox-system logs -l app=agent-sandbox-controller`

### Port-Forward Connection Issues

Verify:
```bash
# Check gateway service
kubectl -n openshell get svc openshell

# Check gateway pod is ready
kubectl -n openshell get pods -l app.kubernetes.io/name=openshell

# Verify TLS is working
openssl s_client -connect localhost:8443 -showcerts
```

## Cleanup

To remove the deployment:

```bash
cd scripts
./cleanup.sh
```

This will:
1. Delete the `openshell` namespace (cascades to all resources)
2. Delete cluster-scoped RBAC resources
3. Optionally remove the Agent Sandbox controller
4. Optionally remove generated certificates

## Advanced Scenarios

### Using External PostgreSQL

1. Create a PostgreSQL database and user
2. Create a secret with the connection URI:
   ```bash
   kubectl -n openshell create secret generic openshell-db \
     --from-literal=uri="postgresql://user:pass@host:5432/dbname"
   ```

3. Modify `manifests/04-configmap.yaml`:
   ```toml
   [server]
   db_url = "postgresql://user:pass@host:5432/dbname"
   ```

4. Change `manifests/05-gateway-statefulset.yaml` to a Deployment:
   - Change `kind: StatefulSet` to `kind: Deployment`
   - Remove `volumeClaimTemplates` section
   - Remove the `data` volume mount
   - Set `replicas` to desired count (>1 for HA)

### Using cert-manager

See the OpenShell Helm chart documentation for cert-manager integration examples.

### Enabling SPIFFE/SPIRE

For advanced identity and token grants, see the SPIFFE/SPIRE integration guide in the OpenShell documentation.

## Resources

- [OpenShell Documentation](https://docs.nvidia.com/openshell/latest/index.html)
- [Kubernetes Setup Guide](https://docs.nvidia.com/openshell/latest/kubernetes/setup.html)
- [Agent Sandbox Project](https://agent-sandbox.sigs.k8s.io)
- [Deployment Checklist](DEPLOYMENT_CHECKLIST.md)

## License

Apache-2.0 - See LICENSE file in the OpenShell repository.