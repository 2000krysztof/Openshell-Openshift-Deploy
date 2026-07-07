# OpenShell Quickstart

Get OpenShell running on Kubernetes/OpenShift in 5 minutes.

## Prerequisites

✅ Kubernetes or OpenShift cluster access  
✅ `helm` installed  
✅ `kubectl` or `oc` CLI installed and configured  
✅ `openshell` CLI installed  

## Deploy

```bash
./scripts/deploy.sh
```

Wait for completion (2-3 minutes).

## Verify

```bash
openshell status
openshell sandbox list
```

## Create Sandbox

```bash
openshell sandbox create --name test
```

## Grant Network Access

Sandboxes have no network access by default. Grant permissions:

```bash
# Allow curl to Google
openshell policy update test \
  --add-endpoint google.com:443:read-only:rest:enforce \
  --binary /usr/bin/curl \
  --wait
```

## Test

```bash
# SSH to sandbox
openshell sandbox ssh test

# Inside sandbox, try:
curl https://google.com
```

You should see the Google homepage HTML.

## Common Policies

```bash
# GitHub API access
openshell policy update test \
  --add-endpoint api.github.com:443:read-only:rest:enforce \
  --binary /usr/bin/curl \
  --wait

# Multiple endpoints
openshell policy update test \
  --add-endpoint github.com:443:read-only:rest:enforce --binary /usr/bin/curl \
  --add-endpoint npmjs.com:443:read-only:rest:enforce --binary /usr/bin/npm \
  --wait
```

## Cleanup

```bash
./scripts/cleanup.sh
```

## Next Steps

- See [README.md](README.md) for full documentation
- Check [policies/](policies/) for example policy files
- See [BUILDING_IMAGES.md](BUILDING_IMAGES.md) for custom image builds

## Troubleshooting

```bash
# Check pods
kubectl get pods -n openshell

# View logs
kubectl logs -n openshell -l app.kubernetes.io/name=openshell

# Check route (OpenShift)
oc get route openshell -n openshell
```