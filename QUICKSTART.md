# OpenShell Kubernetes Quick Start

## Prerequisites

✅ Kubernetes cluster (1.29+)  
✅ `kubectl` configured  
✅ `openssl` installed  
✅ Cluster admin access  

## Deploy in 3 Steps

### 1. Install Agent Sandbox Controller

```bash
kubectl apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/latest/download/manifest.yaml
```

Wait for it to be ready:
```bash
kubectl -n agent-sandbox-system get pods
```

### 2. Deploy OpenShell

```bash
cd scripts
./deploy.sh
```

This will:
- Generate TLS certificates
- Create the `openshell` namespace
- Deploy the gateway with all required resources
- Wait for everything to be ready

### 3. Connect and Test

In one terminal:
```bash
kubectl -n openshell port-forward svc/openshell 8443:8443
```

In another terminal:
```bash
# Add the gateway
openshell gateway add k8s --url https://localhost:8443

# Create a sandbox
openshell sandbox create test

# Connect to it
openshell sandbox connect test
```

## Verify Deployment

```bash
# Check gateway
kubectl -n openshell get pods

# Check secrets
kubectl -n openshell get secrets

# View logs
kubectl -n openshell logs -f -l app.kubernetes.io/name=openshell
```

## Cleanup

```bash
cd scripts
./cleanup.sh
```

## Need Help?

See [README.md](README.md) for detailed documentation, configuration options, and troubleshooting.