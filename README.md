# OpenShell Kubernetes/OpenShift Deployment

This repository provides a simple, Helm-based deployment of [OpenShell](https://github.com/NVIDIA/openshell) on Kubernetes and OpenShift clusters.

## Overview

OpenShell is a secure sandbox environment for running AI agents and code execution. This deployment uses the official Helm chart and handles all certificate generation and configuration automatically.

## Prerequisites

- **Kubernetes/OpenShift cluster** with cluster-admin or sufficient permissions
- **Helm 3** installed
- **kubectl** or **oc** CLI installed and configured
- **openshell CLI** installed ([installation guide](https://github.com/NVIDIA/openshell))

## Quick Start

### Deploy OpenShell

```bash
./scripts/deploy.sh
```

This will:
1. Install the Agent Sandbox CRD (required for sandboxes)
2. Deploy OpenShell via Helm with automatic certificate generation
3. Create an OpenShift route (if on OpenShift)
4. Configure your local CLI with proper credentials

### Verify Installation

```bash
openshell status
openshell sandbox list
```

### Create a Sandbox

```bash
openshell sandbox create --name test
```

### Apply Network Policies

By default, sandboxes have no network access. Grant access with policies:

```bash
# Allow curl to access google.com
openshell policy update test \
  --add-endpoint google.com:443:read-only:rest:enforce \
  --binary /usr/bin/curl \
  --wait
```

Or use a YAML policy file:

```bash
openshell policy set test --policy policies/github-policy.yaml
```

### Use the Sandbox

```bash
# SSH into the sandbox
openshell sandbox ssh test

# Execute commands
openshell sandbox exec test -- curl https://google.com
```

## Directory Structure

```
openshellDeployment/
├── policies/              # Example network policy files
│   └── github-policy.yaml
├── scripts/               # Deployment scripts
│   ├── deploy.sh         # Main Helm-based deployment
│   └── cleanup.sh        # Cleanup script
├── values/                # Configuration
│   ├── deployment-config.env         # Active configuration
│   └── deployment-config.env.example # Example configuration
├── BUILDING_IMAGES.md     # Guide for building custom images
├── QUICKSTART.md          # Quick reference guide
└── README.md              # This file
```

## Configuration

Edit `values/deployment-config.env` to customize:

```bash
# Namespace
export OPENSHELL_NAMESPACE="openshell"

# Gateway name in CLI
export OPENSHELL_GATEWAY_NAME="k8s"

# Helm chart version
export OPENSHELL_HELM_VERSION="0.0.73"
```

The configuration file is git-ignored so each user can maintain their own settings.

## Network Policies

OpenShell uses fine-grained network policies to control sandbox access. 

### Command-line Policy Updates

```bash
openshell policy update <sandbox-name> \
  --add-endpoint <host>:<port>:<access>:<protocol>:<enforcement> \
  --binary <path> \
  --wait
```

Parameters:
- `access`: `read-only` (GET only) or `read-write` (all HTTP methods)
- `protocol`: `rest`, `grpc`, etc.
- `enforcement`: `enforce` or `monitor`

### YAML Policy Files

See `policies/github-policy.yaml` for an example. Structure:

```yaml
version: 1

filesystem_policy:
  include_workdir: true
  read_only: [/usr, /lib, /proc, /etc]
  read_write: [/sandbox, /tmp]

process:
  run_as_user: sandbox
  run_as_group: sandbox

network_policies:
  my_policy:
    name: my-policy-name
    endpoints:
      - host: example.com
        port: 443
        protocol: rest
        enforcement: enforce
        access: read-only
    binaries:
      - { path: /usr/bin/curl }
```

## Architecture

The deployment includes:

1. **Gateway** (StatefulSet): Main orchestration service
2. **Agent Sandbox Controller**: Kubernetes controller for sandbox CRDs
3. **Sandboxes**: Dynamically created pods for code execution
4. **Network Policies**: Fine-grained egress control per sandbox

## Troubleshooting

### Check Gateway Status

```bash
kubectl get pods -n openshell
kubectl logs -n openshell -l app.kubernetes.io/name=openshell
```

### Check Route (OpenShift)

```bash
oc get route openshell -n openshell
```

### Verify Certificates

```bash
kubectl get secrets -n openshell | grep openshell
```

### Test Connectivity

```bash
openshell status
```

### Agent Sandbox CRD Issues

```bash
# Verify CRD exists
kubectl get crd sandboxes.agents.x-k8s.io

# Check controller status
kubectl -n agent-sandbox-system get pods -l app=agent-sandbox-controller
```

## Advanced Usage

### Port Forwarding (non-OpenShift)

If not using OpenShift routes:

```bash
kubectl -n openshell port-forward svc/openshell 8080:8080
```

Then configure gateway:

```bash
openshell gateway add https://127.0.0.1:8080 --local --name k8s
```

### Custom Helm Values

To pass additional Helm values, edit `scripts/deploy.sh` and add `--set` flags to the `helm install` command.

Example:
```bash
--set server.replicas=2 \
--set resources.limits.memory=2Gi
```

### Using Custom Images

For development or testing custom builds, see [BUILDING_IMAGES.md](BUILDING_IMAGES.md).

## Cleanup

```bash
./scripts/cleanup.sh
```

This removes:
- OpenShell Helm release
- Agent Sandbox CRD and controller
- OpenShift route
- Namespace and all resources

## Resources

- [OpenShell GitHub](https://github.com/NVIDIA/openshell)
- [OpenShell Documentation](https://docs.openshell.ai/)
- [Helm Chart Repository](https://github.com/NVIDIA/openshell/tree/main/deploy/helm/openshell)
- [Agent Sandbox Project](https://agent-sandbox.sigs.k8s.io)

## License

This deployment repository follows the same license as OpenShell (Apache 2.0).