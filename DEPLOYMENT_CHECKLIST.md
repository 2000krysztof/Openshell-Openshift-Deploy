# OpenShell OpenShift Deployment Checklist

This checklist outlines the steps to deploy OpenShell to OpenShift with TLS using YAML manifests and automated deployment scripts.

## Prerequisites

- [ ] **OpenShift 4.x cluster** with RBAC enabled
- [ ] **oc CLI** configured and logged into your cluster
- [ ] **openshell CLI** installed
- [ ] **openssl** installed (for certificate generation)
- [ ] Cluster admin access or sufficient RBAC permissions

---

## Phase 1: Preparation

### 1.1 Directory Structure
- [ ] Verify directory structure:
  ```
  openshellDeployment/
  ├── manifests/
  │   ├── 00-namespace.yaml
  │   ├── 01-agent-sandbox-prereq.yaml
  │   ├── 02-rbac.yaml
  │   ├── 03-pki-secrets.yaml
  │   ├── 04-configmap.yaml
  │   ├── 05-gateway-statefulset.yaml
  │   ├── 06-service.yaml
  │   ├── 07-route.yaml              # OpenShift Route
  │   └── 08-openshell-scc.yaml      # SecurityContextConstraints
  ├── scripts/
  │   ├── deploy.sh                   # Cluster deployment
  │   ├── deploy-all.sh               # Full automated deployment
  │   ├── generate-certs.sh           # Certificate generation
  │   ├── setup-local-cli.sh          # Local mTLS setup
  │   └── cleanup.sh                  # Cleanup
  ├── values/
  │   └── deployment-config.env
  └── README.md
  ```

### 1.2 Configuration Planning
- [ ] Decide on namespace name (default: `openshell`)
- [ ] Choose TLS configuration method:
  - [ ] Self-signed certificates (auto-generated via script)
  - [ ] cert-manager integration
  - [ ] Bring-your-own certificates
- [ ] Decide on database backend:
  - [ ] SQLite (single replica StatefulSet)
  - [ ] External PostgreSQL (multi-replica Deployment)
- [ ] Determine storage class for PVCs
- [ ] Plan resource requests/limits

---

## Phase 2: External Dependencies

### 2.1 Install Agent Sandbox CRDs and Controller
- [ ] Download agent-sandbox manifest:
  ```bash
  curl -LO https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml
  ```
- [ ] Review the manifest for security/compliance
- [ ] Apply agent-sandbox manifest:
  ```bash
  kubectl apply -f manifest.yaml
  ```
- [ ] Verify controller is running:
  ```bash
  kubectl -n agent-sandbox-system get pods
  ```
- [ ] Verify CRD is installed:
  ```bash
  kubectl get crd sandboxes.agents.x-k8s.io
  ```

---

## Phase 3: PKI and TLS Setup

### 3.1 Generate TLS Certificates
- [ ] Create certificate generation script (`generate-certs.sh`)
- [ ] Generate CA certificate and key
- [ ] Generate server certificate for gateway:
  - [ ] DNS SANs: `openshell`, `openshell.openshell.svc`, `openshell.openshell.svc.cluster.local`, `localhost`
  - [ ] IP SANs: `127.0.0.1`
- [ ] Generate client certificate for sandbox mutual TLS
- [ ] Generate JWT signing key for sandbox authentication

### 3.2 Create Kubernetes Secrets
- [ ] Create `openshell-server-tls` Secret (server cert + key + CA)
- [ ] Create `openshell-server-client-ca` Secret (client CA for mTLS)
- [ ] Create `openshell-sandbox-jwt-signing-secret` Secret (JWT signing key)

---

## Phase 4: RBAC Configuration

### 4.1 Gateway RBAC
- [ ] Create ServiceAccount for gateway (`openshell`)
- [ ] Create ClusterRole for:
  - [ ] Node inspection (for GPU capacity checks)
  - [ ] TokenReview authentication
- [ ] Create ClusterRoleBinding
- [ ] Create Role in sandbox namespace for:
  - [ ] Sandbox CRD management (create, delete, get, list, patch, update, watch)
  - [ ] Event watching
  - [ ] Pod inspection (for per-sandbox identity)
- [ ] Create RoleBinding

### 4.2 Sandbox RBAC
- [ ] Create ServiceAccount for sandbox pods (`openshell-sandbox`)
- [ ] Verify sandbox SA has no additional permissions (minimal by design)

---

## Phase 5: Gateway Configuration

### 5.1 Gateway ConfigMap
- [ ] Create ConfigMap with `gateway.toml` configuration:
  - [ ] Database URL (SQLite or PostgreSQL)
  - [ ] TLS settings (enabled, cert paths)
  - [ ] Kubernetes driver configuration:
    - [ ] Namespace for sandboxes
    - [ ] Service account name
    - [ ] Supervisor image
    - [ ] Default sandbox image
    - [ ] SSH socket path
    - [ ] Client TLS secret name
  - [ ] gRPC endpoint
  - [ ] SSH relay settings

### 5.2 Environment Variables
- [ ] Define env vars for gateway:
  - [ ] `OPENSHELL_DB_URL`
  - [ ] `OPENSHELL_GRPC_BIND`
  - [ ] `OPENSHELL_TLS_*` paths
  - [ ] `RUST_LOG` for logging level

---

## Phase 6: Storage Configuration

### 6.1 PersistentVolumeClaims
- [ ] Define PVC for SQLite database (if using SQLite):
  - [ ] Storage class
  - [ ] Size (e.g., 10Gi)
  - [ ] Access mode: ReadWriteOnce
- [ ] Configure default workspace storage size for sandboxes (e.g., 2Gi)

---

## Phase 7: Gateway Workload

### 7.1 StatefulSet/Deployment
- [ ] Create StatefulSet (SQLite) or Deployment (external DB)
- [ ] Configure:
  - [ ] Replica count (1 for SQLite, N for external DB)
  - [ ] Container image: `ghcr.io/nvidia/openshell/gateway:<version>`
  - [ ] Image pull policy
  - [ ] Security context (runAsUser: 1000, fsGroup: 1000)
  - [ ] Resource requests/limits
  - [ ] Volume mounts:
    - [ ] TLS secrets
    - [ ] Gateway config
    - [ ] Database volume (for SQLite)
  - [ ] Probes:
    - [ ] Liveness probe
    - [ ] Readiness probe
    - [ ] Startup probe

### 7.2 Service
- [ ] Create Service to expose gateway:
  - [ ] Type: ClusterIP (default) or LoadBalancer
  - [ ] Port: 8443 (gRPC with TLS)
  - [ ] Target port: 8443
  - [ ] Selector matching gateway pods

---

## Phase 8: Deployment Automation

### 8.1 Automated Deployment (Recommended)
- [ ] Run `deploy-all.sh` script which:
  - [ ] Checks prerequisites (oc, cluster access)
  - [ ] Validates/installs agent-sandbox controller
  - [ ] Generates PKI with auto-detected route hostname
  - [ ] Creates namespace
  - [ ] Applies all manifests including SCC and Route
  - [ ] Waits for gateway to be ready
  - [ ] Extracts route hostname
  - [ ] Waits for route to propagate (5 seconds)
  - [ ] Adds gateway to openshell CLI
  - [ ] Sets up local mTLS certificates

### 8.2 Manual Deployment
- [ ] Run `deploy.sh` script for cluster deployment only
- [ ] Manually extract route and configure gateway
- [ ] Run `setup-local-cli.sh` for mTLS certificates

### 8.3 Cleanup Script
- [ ] Run `cleanup.sh` script which:
  - [ ] Removes gateway from openshell CLI
  - [ ] Deletes namespace (cascades to all resources)
  - [ ] Deletes cluster-scoped RBAC resources
  - [ ] Optionally removes agent-sandbox controller
  - [ ] Optionally removes generated certificates
  - [ ] Optionally removes local CLI configuration

---

## Phase 9: Verification

### 9.1 Post-Deployment Checks
- [ ] Verify namespace created:
  ```bash
  kubectl get namespace openshell
  ```
- [ ] Verify secrets created:
  ```bash
  kubectl -n openshell get secrets
  ```
- [ ] Verify RBAC resources created:
  ```bash
  kubectl -n openshell get serviceaccount,role,rolebinding
  kubectl get clusterrole,clusterrolebinding | grep openshell
  ```
- [ ] Verify gateway pod is running:
  ```bash
  kubectl -n openshell get pods
  ```
- [ ] Check gateway logs:
  ```bash
  kubectl -n openshell logs -l app=openshell
  ```

### 9.2 Connectivity Test (Automated by deploy-all.sh)
- [ ] Verify gateway is configured:
  ```bash
  openshell gateway list
  ```
- [ ] Create a test sandbox:
  ```bash
  openshell sandbox create test
  ```
- [ ] Verify sandbox pod is created:
  ```bash
  oc -n openshell get pods -l openshell.io/sandbox-id
  ```
- [ ] Connect to sandbox:
  ```bash
  openshell sandbox connect test
  ```
- [ ] Verify route is accessible:
  ```bash
  oc -n openshell get route openshell
  ```

---

## Phase 10: Documentation

### 10.1 Usage Documentation
- [ ] Create README.md with:
  - [ ] Prerequisites
  - [ ] Quick start deployment instructions
  - [ ] Configuration options
  - [ ] Troubleshooting guide
  - [ ] Cleanup instructions

### 10.2 Configuration Reference
- [ ] Document all configurable values in deployment-config.env
- [ ] Provide examples for common scenarios:
  - [ ] SQLite vs PostgreSQL
  - [ ] Self-signed vs cert-manager vs custom certs
  - [ ] Resource tuning

---

## Optional Enhancements

- [ ] **NetworkPolicy**: Restrict traffic to/from gateway and sandboxes
- [ ] **Ingress/Gateway API**: External access without port-forward
- [ ] **cert-manager Integration**: Automatic certificate management
- [ ] **PostgreSQL**: Multi-replica HA setup
- [ ] **SPIFFE/SPIRE**: Advanced identity and token grants
- [ ] **Monitoring**: Prometheus metrics, Grafana dashboards
- [ ] **RBAC Refinement**: Namespace-scoped permissions instead of cluster-wide
- [ ] **Resource Quotas**: Limit sandbox resource consumption
- [ ] **Pod Security Standards**: Enforce restricted/baseline policies

---

## Success Criteria

- ✅ Gateway pod is running and healthy
- ✅ TLS is enabled and working
- ✅ CLI can connect to gateway
- ✅ Sandboxes can be created and connected to
- ✅ Sandbox pods have the supervisor running
- ✅ Network policy is being enforced in sandboxes
- ✅ All components survive pod restarts
- ✅ Deployment can be reproduced via script