# Building OpenShell Images

This document explains the three different container images used in OpenShell and how to build custom versions if needed.

## Understanding the Three Images

OpenShell uses three distinct container images:

1. **Gateway Image** (`ghcr.io/nvidia/openshell/gateway:latest`)
   - The main gateway service that orchestrates sandboxes
   - Built from `openshell-gateway` crate

2. **Supervisor Image** (`ghcr.io/nvidia/openshell/supervisor:latest`)
   - Contains the `openshell-sandbox` binary
   - Injected into sandbox pods to monitor and supervise processes
   - Built from `openshell-sandbox` crate
   - Uses a `scratch` base image with only the static binary

3. **Sandbox Image** (`ghcr.io/nvidia/openshell-community/sandboxes/base:latest`)
   - The actual container environment where user commands execute
   - Provides shell, tools, and runtime environment
   - NOT built from the main openshell repo
   - Community-maintained base image with common tools

## Building Custom Images

All images are built from the `openshell` repository.

### Prerequisites

```bash
cd ../openshell
```

### Building the Supervisor Image

The supervisor image contains the `openshell-sandbox` binary:

```bash
# Build for your local architecture
mise run build:docker:supervisor

# Or manually:
# 1. Build the Rust binary with musl target
cargo build --release --target x86_64-unknown-linux-musl -p openshell-sandbox

# 2. Stage the binary
mkdir -p deploy/docker/.build/prebuilt-binaries/amd64
cp target/x86_64-unknown-linux-musl/release/openshell-sandbox \
   deploy/docker/.build/prebuilt-binaries/amd64/

# 3. Build the Docker image
IMAGE_TAG=latest tasks/scripts/docker-build-image.sh supervisor
```

To push to your registry:

```bash
# Tag and push
docker tag openshell/supervisor:latest quay.io/rh-ee-kmalczuk/openshell-supervisor:latest
docker push quay.io/rh-ee-kmalczuk/openshell-supervisor:latest
```

### Building the Gateway Image

The gateway image contains the main gateway service:

```bash
# Build for your local architecture
mise run build:docker:gateway

# Or manually build the Rust binary and use docker-build-image.sh
IMAGE_TAG=latest tasks/scripts/docker-build-image.sh gateway

# Tag and push
docker tag openshell/gateway:latest quay.io/rh-ee-kmalczuk/openshell-gateway:latest
docker push quay.io/rh-ee-kmalczuk/openshell-gateway:latest
```

### Building a Custom Sandbox Image

The sandbox image is the environment where user code runs. To create a custom one:

```bash
# Create a Dockerfile with your desired tools and environment
cat > Dockerfile.sandbox <<EOF
FROM ubuntu:22.04

# Install common tools
RUN apt-get update && apt-get install -y \
    bash \
    curl \
    git \
    vim \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /workspace

CMD ["/bin/bash"]
EOF

# Build and push
docker build -f Dockerfile.sandbox -t quay.io/rh-ee-kmalczuk/openshell-sandbox:latest .
docker push quay.io/rh-ee-kmalczuk/openshell-sandbox:latest
```

## Configuring Images in Deployment

After building custom images, update `values/deployment-config.env`:

```bash
# Use custom images
export OPENSHELL_GATEWAY_IMAGE="quay.io/rh-ee-kmalczuk/openshell-gateway:latest"
export OPENSHELL_SANDBOX_IMAGE="quay.io/rh-ee-kmalczuk/openshell-sandbox:latest"
export OPENSHELL_SUPERVISOR_IMAGE="quay.io/rh-ee-kmalczuk/openshell-supervisor:latest"
```

Then run the deployment:

```bash
cd scripts
./deploy.sh
```

## Multi-Architecture Builds

For building multi-arch images (amd64 + arm64):

```bash
# Set platform before building
export DOCKER_PLATFORM="linux/amd64,linux/arm64"

# Build and push (requires pushing to registry)
export DOCKER_PUSH=1
export IMAGE_REGISTRY="quay.io/rh-ee-kmalczuk"
tasks/scripts/docker-build-image.sh supervisor
```

## Troubleshooting

### ImagePullBackOff Errors

If you see `ImagePullBackOff` errors:

```bash
# Check which image is failing
kubectl describe pod <pod-name> -n openshell | grep -A 10 "Events:"

# Common issues:
# 1. Sandbox image - make sure OPENSHELL_SANDBOX_IMAGE points to accessible image
# 2. Supervisor image - verify the supervisor image exists in your registry
# 3. Gateway image - check gateway image is accessible
```

### Verifying Images

```bash
# Check what images are configured
kubectl get configmap openshell-gateway-config -n openshell -o yaml | grep image

# Check gateway StatefulSet
kubectl get statefulset openshell -n openshell -o yaml | grep image:
```