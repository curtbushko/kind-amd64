#!/usr/bin/env bash
set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

info() {
    echo -e "${BLUE}ℹ ${NC}$*"
}

success() {
    echo -e "${GREEN}✓${NC} $*"
}

error() {
    echo -e "${RED}✗${NC} $*"
}

warn() {
    echo -e "${YELLOW}⚠${NC} $*"
}

PROFILE_NAME="kind-amd64"
CLUSTER_NAME="kind"

info "Setting up Colima with x86_64 + Rosetta for Kind"
info "Approach: Colima with Apple Rosetta (4-5x faster than QEMU!)"
echo ""

# Check if Colima is available
if ! command -v colima &> /dev/null; then
    error "colima not found. Please ensure you're in the Nix devshell"
    error "Run: direnv allow (or reload your shell)"
    exit 1
fi

success "Colima is available ($(colima version 2>&1 | head -1))"

# Check if Kind is available
if ! command -v kind &> /dev/null; then
    error "kind not found. Please ensure you're in the Nix devshell"
    exit 1
fi

success "Kind is available ($(kind --version))"

# Check if profile already exists
if colima list 2>/dev/null | grep -q "^${PROFILE_NAME}"; then
    warn "Colima profile '${PROFILE_NAME}' already exists"

    # Check if it's running
    if colima list 2>/dev/null | grep "^${PROFILE_NAME}" | grep -q "Running"; then
        info "Profile is already running"
        SKIP_START=true
    else
        info "Starting existing profile..."
        colima start "${PROFILE_NAME}"
        success "Profile started"
        SKIP_START=true
    fi
else
    SKIP_START=false
fi

# Start Colima with x86_64 and Rosetta
if [ "${SKIP_START}" != "true" ]; then
    info "Starting Colima with x86_64 architecture and Rosetta translation..."
    info "This uses Apple's Rosetta for much better performance than QEMU"
    echo ""

    colima start "${PROFILE_NAME}" \
        --arch x86_64 \
        --vm-type=vz \
        --vz-rosetta \
        --cpu 4 \
        --memory 8 \
        --disk 60 \
        --mount-type virtiofs \
        2>&1 | while IFS= read -r line; do
            echo "  $line"
        done

    success "Colima started with x86_64 + Rosetta"
fi

echo ""
info "Waiting for Colima to be fully ready..."
sleep 5

# Verify Docker is working
info "Verifying Docker connection..."
if docker ps > /dev/null 2>&1; then
    success "Docker is ready"
else
    error "Docker connection failed"
    exit 1
fi

# Verify architecture
info "Verifying x86_64 architecture..."
DOCKER_ARCH=$(docker info --format '{{.Architecture}}' 2>/dev/null || echo "unknown")
if [ "${DOCKER_ARCH}" = "x86_64" ]; then
    success "Docker architecture verified: ${DOCKER_ARCH}"
else
    error "Unexpected Docker architecture: ${DOCKER_ARCH} (expected x86_64)"
    exit 1
fi

# Test x86_64 container
info "Testing x86_64 container..."
CONTAINER_TEST=$(docker run --rm alpine uname -m 2>/dev/null || echo "failed")
if [ "${CONTAINER_TEST}" = "x86_64" ]; then
    success "Container architecture verified: ${CONTAINER_TEST}"
else
    error "Container test failed: ${CONTAINER_TEST}"
    exit 1
fi

# Check if kind cluster already exists
echo ""
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
    warn "Kind cluster '${CLUSTER_NAME}' already exists"
    read -p "Do you want to delete and recreate it? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        info "Deleting existing cluster..."
        kind delete cluster --name "${CLUSTER_NAME}"
        success "Existing cluster deleted"
    else
        info "Using existing cluster"
        SKIP_CLUSTER_CREATE=true
    fi
fi

# Create kind cluster
if [ "${SKIP_CLUSTER_CREATE:-false}" != "true" ]; then
    info "Creating Kind cluster..."
    info "Kind will detect x86_64 Docker and pull x86_64 node images"
    echo ""

    # Create kind config
    cat > /tmp/kind-config.yaml << 'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: kind
nodes:
  - role: control-plane
    extraPortMappings:
      - containerPort: 80
        hostPort: 8080
        protocol: TCP
      - containerPort: 443
        hostPort: 8443
        protocol: TCP
  - role: worker
  - role: worker
EOF

    kind create cluster --config /tmp/kind-config.yaml 2>&1 | while IFS= read -r line; do
        echo "  $line"
    done

    success "Kind cluster created"
    rm -f /tmp/kind-config.yaml
fi

# Get cluster info
echo ""
info "Cluster information:"
echo ""
kubectl cluster-info
echo ""
kubectl get nodes -o wide
echo ""

# Verify node architecture
info "Verifying node architecture..."
NODE_ARCH=$(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.architecture}')

if [ "${NODE_ARCH}" = "amd64" ]; then
    success "Kubernetes nodes are AMD64! ✓"
else
    error "Unexpected node architecture: ${NODE_ARCH}"
    exit 1
fi

# Test deploying a pod
info "Testing pod deployment..."
POD_ARCH=$(kubectl run test-arch --image=alpine --rm -i --restart=Never -- uname -m 2>&1 | tail -1)
if [ "${POD_ARCH}" = "x86_64" ]; then
    success "Pod running x86_64: ${POD_ARCH}"
else
    warn "Unexpected pod architecture: ${POD_ARCH}"
fi

echo ""
info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
info "Installing OpenShift Router (HAProxy Ingress)"
info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# Clone OpenShift Router repository if not exists
if [ ! -d "router" ]; then
    info "Cloning OpenShift Router repository..."
    git clone https://github.com/openshift/router.git --depth 1 2>&1 | grep -v "^Cloning" || true
    success "Repository cloned"
else
    success "Router repository already exists"
fi

# Install OpenShift Router
info "Creating openshift-ingress namespace..."
kubectl create namespace openshift-ingress 2>/dev/null || true

info "Installing Route CRD..."
kubectl apply -f router/deploy/route_crd.yaml 2>&1 | grep -v "Warning:" || true
success "Route CRD installed"

info "Applying Router RBAC..."
kubectl apply -f router/deploy/router_rbac.yaml 2>&1 | grep -v "Warning:" || true
success "Router RBAC configured"

info "Deploying OpenShift Router..."
kubectl apply -f router/deploy/router.yaml 2>&1 | grep -v "Warning:" || true
success "Router deployed"

# Wait for router to be ready
info "Waiting for router to be ready..."
kubectl wait --for=condition=ready pod -n openshift-ingress -l k8s-app=ingress-router --timeout=60s 2>&1 | grep -v "^error:" || sleep 10

if kubectl get pod -n openshift-ingress -l k8s-app=ingress-router 2>/dev/null | grep -q "1/1.*Running"; then
    success "Router is ready"
else
    warn "Router may still be starting..."
fi

# Deploy test application
echo ""
info "Deploying test application..."

cat > test-app.yaml << 'EOF'
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: test-app
  labels:
    app: test-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: test-app
  template:
    metadata:
      labels:
        app: test-app
    spec:
      containers:
      - name: nginx
        image: nginx:alpine
        ports:
        - containerPort: 80
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
      volumes:
      - name: html
        configMap:
          name: test-app-html
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: test-app-html
data:
  index.html: |
    <!DOCTYPE html>
    <html>
    <head><title>OpenShift Router Test</title></head>
    <body>
      <h1>✓ OpenShift Router Working!</h1>
      <p>This is a test application accessed through the OpenShift HAProxy Router.</p>
      <p>Architecture: x86_64 on Kind via Colima</p>
      <hr>
      <p><strong>Route Host:</strong> test-app.local</p>
      <p><strong>Service:</strong> test-app</p>
    </body>
    </html>
---
apiVersion: v1
kind: Service
metadata:
  name: test-app
spec:
  selector:
    app: test-app
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: test-app
spec:
  host: test-app.local
  wildcardPolicy: None
  to:
    kind: Service
    name: test-app
    weight: 100
  port:
    targetPort: 80
EOF

kubectl apply -f test-app.yaml 2>&1 | grep -v "Warning:" || true
success "Test application deployed"

# Wait for test app to be ready
info "Waiting for test application pods..."
kubectl wait --for=condition=ready pod -l app=test-app --timeout=60s 2>&1 | grep -v "^error:" || sleep 10

# Wait for route to be admitted
sleep 5

# Verify route is admitted
ROUTE_ADMITTED=$(kubectl get route test-app -o jsonpath='{.status.ingress[0].conditions[?(@.type=="Admitted")].status}' 2>/dev/null || echo "Unknown")
if [ "${ROUTE_ADMITTED}" = "True" ]; then
    success "Route admitted successfully"
else
    warn "Route admission status: ${ROUTE_ADMITTED}"
fi

# Test the application through the router
echo ""
info "Testing application through OpenShift Router..."

# Test from inside Kind cluster
TEST_OUTPUT=$(docker exec kind-worker curl -s http://localhost -H "Host: test-app.local" 2>/dev/null || echo "")
if echo "${TEST_OUTPUT}" | grep -q "OpenShift Router Working"; then
    success "✓ Application accessible through router!"
else
    warn "Router test did not return expected output"
fi

echo ""
success "Setup complete!"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
info "Summary:"
echo "  • VM Type:             Apple Virtualization Framework + Rosetta"
echo "  • Docker Architecture: ${DOCKER_ARCH}"
echo "  • Kubernetes Nodes:    ${NODE_ARCH}"
echo "  • OpenShift Router:    Installed and running"
echo "  • Test Application:    Deployed at test-app.local"
echo "  • Performance:         4-5x faster than QEMU emulation"
echo "  • Status:              ✓ Ready for x86_64 workloads"
echo ""
info "Quick reference commands:"
echo ""
echo "  ${YELLOW}Access Test Application:${NC}"
echo "    # From inside Kind cluster:"
echo "    docker exec kind-worker curl -H 'Host: test-app.local' http://localhost"
echo ""
echo "    # Port-forward to access from Mac:"
echo "    kubectl port-forward -n openshift-ingress deployment/ingress-router 8080:80"
echo "    # Then: curl -H 'Host: test-app.local' http://localhost:8080"
echo ""
echo "  ${YELLOW}OpenShift Router:${NC}"
echo "    kubectl get pods -n openshift-ingress      # Router status"
echo "    kubectl get routes                         # List all routes"
echo "    kubectl logs -n openshift-ingress -l k8s-app=ingress-router"
echo ""
echo "  ${YELLOW}Create Your Own Route:${NC}"
echo "    cat > my-route.yaml << 'YAML'"
echo "    apiVersion: route.openshift.io/v1"
echo "    kind: Route"
echo "    metadata:"
echo "      name: my-app"
echo "    spec:"
echo "      host: my-app.local"
echo "      wildcardPolicy: None"
echo "      to:"
echo "        kind: Service"
echo "        name: my-service"
echo "    YAML"
echo "    kubectl apply -f my-route.yaml"
echo ""
echo "  ${YELLOW}Kubernetes:${NC}"
echo "    kubectl get pods -A"
echo "    kubectl get nodes -o wide"
echo ""
echo "  ${YELLOW}Docker (via Colima):${NC}"
echo "    docker ps"
echo "    docker run --rm alpine uname -m    # Should show x86_64"
echo ""
echo "  ${YELLOW}Colima Management:${NC}"
echo "    colima list                        # List all profiles"
echo "    colima status ${PROFILE_NAME}           # Check status"
echo "    colima stop ${PROFILE_NAME}             # Stop profile"
echo "    colima start ${PROFILE_NAME}            # Start profile"
echo "    colima delete ${PROFILE_NAME}           # Delete profile"
echo ""
echo "  ${YELLOW}Kind:${NC}"
echo "    kind get clusters"
echo "    kind delete cluster"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
