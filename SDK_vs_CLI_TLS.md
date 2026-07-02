# SDK vs CLI: TLS Configuration Comparison

## Short Answer

**No, using the SDK does not bypass the TLS trust requirements.** The same TLS verification happens whether you use the CLI or the SDK - it's just that with the SDK, **you** have to handle it in your code instead of passing `--ca` to the CLI.

## The Core Problem

Both the CLI and SDK use the same underlying gRPC client code (`openshell-core/src/grpc_client.rs`) which requires:

1. **For HTTPS endpoints**: Three environment variables must be set:
   - `OPENSHELL_TLS_CA` - Path to the CA certificate
   - `OPENSHELL_TLS_CERT` - Path to the client certificate
   - `OPENSHELL_TLS_KEY` - Path to the client private key

2. **For HTTP endpoints**: No TLS configuration needed (plaintext)

The TLS verification happens **inside the gRPC connection code**, not in the CLI wrapper.

## How the CLI Handles It

The CLI (`openshell-cli`) provides a convenient wrapper:

```bash
openshell gateway add k8s \
  --url https://localhost:8443 \
  --ca /tmp/openshell-ca.crt
```

Behind the scenes, this:
1. Stores the CA path in its configuration
2. Sets the `OPENSHELL_TLS_CA` environment variable when connecting
3. The gRPC client reads this env var and configures TLS

## How the SDK Requires You to Handle It

If you're using the SDK directly, **you must set the environment variables yourself**:

### Option 1: Set Environment Variables

```rust
use std::env;

// Before connecting to the gateway
env::set_var("OPENSHELL_TLS_CA", "/path/to/ca.crt");
env::set_var("OPENSHELL_TLS_CERT", "/path/to/client.crt");
env::set_var("OPENSHELL_TLS_KEY", "/path/to/client.key");

// Now connect
let channel = openshell_core::grpc_client::connect_channel_pub("https://localhost:8443").await?;
```

### Option 2: Extract Certificates from Kubernetes

```rust
use std::env;
use std::fs;

async fn setup_tls_from_k8s_secret() -> Result<()> {
    // Extract CA certificate
    let output = tokio::process::Command::new("kubectl")
        .args(&[
            "-n", "openshell",
            "get", "secret", "openshell-server-tls",
            "-o", "jsonpath={.data.ca\\.crt}"
        ])
        .output()
        .await?;
    
    let ca_b64 = String::from_utf8(output.stdout)?;
    let ca_pem = base64::decode(ca_b64)?;
    fs::write("/tmp/openshell-ca.crt", ca_pem)?;
    
    // Extract client certificate and key (from client-ca secret)
    // ... similar process ...
    
    // Set environment variables
    env::set_var("OPENSHELL_TLS_CA", "/tmp/openshell-ca.crt");
    env::set_var("OPENSHELL_TLS_CERT", "/tmp/openshell-client.crt");
    env::set_var("OPENSHELL_TLS_KEY", "/tmp/openshell-client.key");
    
    Ok(())
}
```

### Option 3: Use HTTP (Not Recommended)

You could deploy the gateway **without TLS** and use `http://` endpoints:

```rust
// No TLS env vars needed
let channel = openshell_core::grpc_client::connect_channel_pub("http://localhost:8080").await?;
```

**But this is exactly what we're avoiding!** You specifically don't want to disable TLS.

## Why Self-Signed Certificates Are "Annoying"

The "annoyance" isn't unique to OpenShell - it's how TLS fundamentally works:

1. **Trust is not transitive**: Just because you trust `github.com`'s certificate doesn't mean you trust `random-service.cluster.local`
2. **Self-signed = no public CA**: There's no globally-trusted authority (like Let's Encrypt) that signed the certificate
3. **You must explicitly trust**: Either:
   - Trust the specific CA that signed the certificate (what we're doing)
   - Disable verification (insecure, defeats the purpose of TLS)

## The Real Solutions

### 1. Use Let's Encrypt (Best for Public Services)

If your OpenShell gateway has a public DNS name:

```bash
# Install cert-manager
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/latest/download/cert-manager.yaml

# Create Let's Encrypt issuer
kubectl apply -f - <<EOF
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: you@example.com
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
    - http01:
        ingress:
          class: nginx
EOF

# Create certificate
kubectl apply -f - <<EOF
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

**Result**: The CA is Let's Encrypt (publicly trusted), so:
- CLI: `openshell gateway add k8s --url https://openshell.example.com:8443` (no `--ca` needed!)
- SDK: No `OPENSHELL_TLS_CA` needed!

### 2. Use Your Corporate PKI

If you have an enterprise CA:

```bash
# Use your corp-issued certificates
kubectl -n openshell create secret generic openshell-server-tls \
  --from-file=tls.crt=/path/to/corp-cert.crt \
  --from-file=tls.key=/path/to/corp-cert.key \
  --from-file=ca.crt=/path/to/corp-ca.crt
```

**Result**: If the corporate CA is in your system's trust store:
- CLI: `openshell gateway add k8s --url https://openshell.corp:8443` (may not need `--ca`)
- SDK: May not need `OPENSHELL_TLS_CA` if system trust store is used

### 3. Embed Certificates in Your Application

For applications using the SDK, you can embed the CA certificate:

```rust
use std::env;
use std::fs;

const CA_CERT: &[u8] = include_bytes!("../certs/ca.crt");
const CLIENT_CERT: &[u8] = include_bytes!("../certs/client.crt");
const CLIENT_KEY: &[u8] = include_bytes!("../certs/client.key");

fn setup_embedded_tls() -> Result<()> {
    // Write to temp files
    fs::write("/tmp/app-ca.crt", CA_CERT)?;
    fs::write("/tmp/app-client.crt", CLIENT_CERT)?;
    fs::write("/tmp/app-client.key", CLIENT_KEY)?;
    
    // Set env vars
    env::set_var("OPENSHELL_TLS_CA", "/tmp/app-ca.crt");
    env::set_var("OPENSHELL_TLS_CERT", "/tmp/app-client.crt");
    env::set_var("OPENSHELL_TLS_KEY", "/tmp/app-client.key");
    
    Ok(())
}
```

**Pros**: No runtime certificate extraction needed
**Cons**: Certificates are baked into your binary (update requires rebuild)

## Comparison Table

| Approach | CLI Complexity | SDK Complexity | Security | Best For |
|----------|----------------|----------------|----------|----------|
| Self-signed + manual CA | Medium (use `--ca`) | Medium (set env vars) | ✅ Good | Dev/testing |
| Let's Encrypt | Low (just works) | Low (just works) | ✅ Excellent | Public services |
| Corporate PKI | Low (just works*) | Low (just works*) | ✅ Excellent | Enterprise |
| Embedded certs | N/A | Medium (include certs) | ⚠️ Key in binary | Closed applications |
| TLS disabled | Low (no config) | Low (no config) | ❌ **INSECURE** | **Never use** |

\* Assuming CA is in system trust store

## Recommendation

For your deployment:

### Short-term (Current Self-Signed Setup)
- **CLI users**: Extract CA and use `--ca` flag (already documented)
- **SDK users**: Set `OPENSHELL_TLS_CA` env var before connecting

### Long-term (Production)
- **If public**: Use cert-manager + Let's Encrypt → TLS "just works"
- **If internal**: Use your organization's PKI → TLS "just works"

## Code Example: Complete SDK Usage

```rust
use std::env;
use std::fs;
use miette::Result;

#[tokio::main]
async fn main() -> Result<()> {
    // Step 1: Extract CA from Kubernetes (one-time setup)
    extract_ca_from_k8s().await?;
    
    // Step 2: Set TLS environment variables
    env::set_var("OPENSHELL_TLS_CA", "/tmp/openshell-ca.crt");
    // Note: Client cert/key are injected by the Kubernetes driver
    // into sandbox pods, so this is only needed for external clients
    
    // Step 3: Connect to gateway
    let channel = openshell_core::grpc_client::connect_channel_pub(
        "https://localhost:8443"
    ).await?;
    
    // Step 4: Use the channel
    // ... your application code ...
    
    Ok(())
}

async fn extract_ca_from_k8s() -> Result<()> {
    let output = tokio::process::Command::new("sh")
        .arg("-c")
        .arg("kubectl -n openshell get secret openshell-server-tls -o jsonpath='{.data.ca\\.crt}' | base64 -d")
        .output()
        .await
        .expect("Failed to extract CA certificate");
    
    fs::write("/tmp/openshell-ca.crt", output.stdout)
        .expect("Failed to write CA certificate");
    
    Ok(())
}
```

## Bottom Line

**The SDK doesn't make TLS trust "easier" - it just moves the responsibility from the CLI to your code.** The same certificates are still required; you just have to manage them yourself.

The real solution to avoid the "annoyance" is to use publicly-trusted or corporate certificates, not to switch from CLI to SDK.