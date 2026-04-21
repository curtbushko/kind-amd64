# Kind + Colima + OpenShift Router on Apple Silicon

Complete setup for running Kubernetes (Kind) with AMD64/x86_64 emulation and OpenShift Router on Apple Silicon M-series Macs.

## What This Provides

- ✅ **Colima** with x86_64 architecture (via Rosetta/QEMU)
- ✅ **Docker** engine running AMD64
- ✅ **Kind** Kubernetes cluster with 3 nodes (1 control-plane + 2 workers)
- ✅ **OpenShift Router** (HAProxy-based ingress controller)
- ✅ **Route CRD** for OpenShift-style routing
- ✅ **Test Application** to verify everything works

## Why This Setup?

This setup is specifically designed for running x86_64/AMD64 container images that don't have ARM64 variants on Apple Silicon Macs.

## Prerequisites

- macOS with Apple Silicon (M1/M2/M3)
- Nix with flakes enabled
- direnv (optional but recommended)

## Quick Start

### 1. Setup Everything

```bash
# Load Nix environment
direnv allow

# Run the setup script
./setup.sh
```

This will:
1. Start Colima with x86_64 emulation
2. Create a Kind Kubernetes cluster
3. Install OpenShift Router
4. Deploy a test application
5. Verify everything works

**Time**: ~5-10 minutes for first run

### 2. Verify Installation

```bash
# Check cluster nodes
kubectl get nodes -o wide

# Check OpenShift Router
kubectl get pods -n openshift-ingress

# Check routes
kubectl get routes

# Test the application
docker exec kind-worker curl -H 'Host: test-app.local' http://localhost
```

### 3. Clean Up

```bash
./teardown.sh
```

## Using OpenShift Router

### Creating a Route

Routes are OpenShift's way of exposing services to external traffic (similar to Ingress in vanilla Kubernetes).

```yaml
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: my-app
spec:
  host: my-app.local
  wildcardPolicy: None
  to:
    kind: Service
    name: my-service
    weight: 100
  port:
    targetPort: 80
```

Apply it:
```bash
kubectl apply -f my-route.yaml
```

### Accessing Applications

Since the router uses hostNetwork, you can access it from inside the Kind cluster:

```bash
# From inside a Kind node
docker exec kind-worker curl -H 'Host: my-app.local' http://localhost

# Or from your Mac (using port-forward)
kubectl port-forward -n openshift-ingress deployment/ingress-router 8080:80
curl -H 'Host: my-app.local' http://localhost:8080
```

### Checking Route Status

```bash
# List all routes
kubectl get routes

# Check route details
kubectl describe route my-app

# Check if route is admitted
kubectl get route my-app -o jsonpath='{.status.ingress[0].conditions[?(@.type=="Admitted")].status}'
```

## Architecture

```
┌─────────────────────────────────────────────┐
│           Mac (ARM64 - Apple Silicon)       │
│                                             │
│  ┌──────────────────────────────────────┐  │
│  │  Colima (x86_64 via Rosetta/QEMU)   │  │
│  │                                      │  │
│  │  ┌───────────────────────────────┐  │  │
│  │  │   Kind Cluster (x86_64)       │  │  │
│  │  │                               │  │  │
│  │  │  ┌─────────────────────────┐  │  │  │
│  │  │  │  OpenShift Router       │  │  │  │
│  │  │  │  (HAProxy)              │  │  │  │
│  │  │  │  - Reads Route CRDs     │  │  │  │
│  │  │  │  - Routes traffic       │  │  │  │
│  │  │  │  - Port 80/443          │  │  │  │
│  │  │  └─────────────────────────┘  │  │  │
│  │  │                               │  │  │
│  │  │  ┌─────────────────────────┐  │  │  │
│  │  │  │  Your Applications      │  │  │  │
│  │  │  │  (x86_64 containers)    │  │  │  │
│  │  │  └─────────────────────────┘  │  │  │
│  │  └───────────────────────────────┘  │  │
│  └──────────────────────────────────────┘  │
└─────────────────────────────────────────────┘
```

## Common Commands

### Colima Management

```bash
# Check status
colima status kind-amd64

# Stop profile
colima stop kind-amd64

# Start profile
colima start kind-amd64

# List all profiles
colima list

# Delete profile
colima delete kind-amd64
```

### Kind Management

```bash
# List clusters
kind get clusters

# Export kubeconfig
kind export kubeconfig --name kind

# Delete cluster
kind delete cluster --name kind
```

### Docker

```bash
# Verify architecture
docker info | grep Architecture

# Run x86_64 container
docker run --rm alpine uname -m  # Should show: x86_64
```

### Kubernetes

```bash
# Get all resources
kubectl get all -A

# Check node architecture
kubectl get nodes -o jsonpath='{.items[*].status.nodeInfo.architecture}'

# View router logs
kubectl logs -n openshift-ingress -l k8s-app=ingress-router --tail=100
```

## Troubleshooting

### Router Not Admitting Routes

Check the router logs:
```bash
kubectl logs -n openshift-ingress -l k8s-app=ingress-router
```

Ensure your Route has `wildcardPolicy: None`:
```yaml
spec:
  wildcardPolicy: None  # Required!
```

### Can't Access Application

1. Verify route is admitted:
   ```bash
   kubectl get route -o wide
   ```

2. Check pods are running:
   ```bash
   kubectl get pods
   ```

3. Test from inside Kind:
   ```bash
   docker exec kind-worker curl -H 'Host: your-app.local' http://localhost
   ```

### Performance Issues

The x86_64 emulation is slower than native ARM64. For production workloads:
- Use multi-arch images when possible
- Optimize container sizes
- Consider building ARM64 variants of your images

## Files in This Directory

- `setup.sh` - Main setup script
- `teardown.sh` - Cleanup script
- `flake.nix` - Nix development environment
- `test-app.yaml` - Test application manifest (created by setup)
- `router/` - OpenShift Router repository (cloned by setup)
- `README.md` - This file

## Performance Notes

- **Rosetta/QEMU**: Provides 70-80% of native x86_64 performance
- **Startup time**: First cluster creation takes 5-10 minutes
- **Subsequent starts**: 1-2 minutes

## References

- [OpenShift Router GitHub](https://github.com/openshift/router)
- [Colima Documentation](https://github.com/abiosoft/colima)
- [Kind Documentation](https://kind.sigs.k8s.io/)
- [OpenShift Routes](https://docs.openshift.com/container-platform/latest/networking/routes/route-configuration.html)

## Licensing

### Component Licenses

All components in this setup are **Apache 2.0 licensed** and **free for enterprise use**:

#### Docker CLI
- **Repository**: https://github.com/docker/cli
- **License**: https://github.com/docker/cli/blob/master/LICENSE
- **Type**: Apache License 2.0
- **Copyright**: Docker, Inc.

#### Docker Engine (Daemon)
- **Repository**: https://github.com/moby/moby
- **License**: https://github.com/moby/moby/blob/master/LICENSE
- **Type**: Apache License 2.0
- **Copyright**: Docker, Inc. / Moby Project

#### Other Components
- **Colima**: Apache 2.0 - https://github.com/abiosoft/colima
- **Kind**: Apache 2.0 - https://github.com/kubernetes-sigs/kind
- **OpenShift Router**: Apache 2.0 - https://github.com/openshift/router
- **Lima**: Apache 2.0 - https://github.com/lima-vm/lima

### Enterprise Use

✅ **All components are free for commercial/enterprise use**
✅ **No licensing fees or restrictions**
✅ **This setup does NOT use Docker Desktop** (which requires enterprise licensing)

### Note

This setup is provided as-is for development and testing purposes.
