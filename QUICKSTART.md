# OpenShell OpenShift Quick Start

## Prerequisites

✅ OpenShift 4.x cluster  
✅ `oc` CLI configured and logged in  
✅ `openssl` installed  
✅ `openshell` CLI installed  
✅ Cluster admin access  

## Deploy in 1 Step

### One-Command Deployment

```bash
cd scripts
./deploy-all.sh
```

This will:
- Install Agent Sandbox CRDs and controller
- Generate TLS certificates with auto-detected route hostname
- Create the `openshell` namespace
- Deploy the gateway with all required resources
- Create OpenShift SecurityContextConstraints (SCC)
- Create OpenShift Route
- Wait for route to propagate
- Add gateway to your OpenShell CLI with mTLS
- Setup local CLI certificates

### Test the Deployment

```bash
# Create a sandbox
openshell sandbox create test

# List sandboxes
openshell sandbox list

# Connect to it
openshell sandbox connect test
```

## Verify Deployment

```bash
# Check gateway
oc -n openshell get pods

# Check route
oc -n openshell get route

# Check SCC
oc get scc openshell-sandbox-scc

# Check secrets
oc -n openshell get secrets

# View logs
oc -n openshell logs -f -l app.kubernetes.io/name=openshell

# Check gateway configuration
openshell gateway list
```

## Cleanup

```bash
cd scripts
./cleanup.sh
```

## Need Help?

See [README.md](README.md) for detailed documentation, configuration options, and troubleshooting.