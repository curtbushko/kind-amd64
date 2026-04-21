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

echo ""
info "Tearing down Kind + Colima + OpenShift Router setup"
echo ""

warn "This will delete:"
echo "  • Kind cluster '${CLUSTER_NAME}'"
echo "  • Colima profile '${PROFILE_NAME}'"
echo "  • Local router repository"
echo "  • Test application manifests"
echo ""

read -p "Are you sure you want to continue? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    info "Teardown cancelled"
    exit 0
fi

echo ""
info "Starting teardown..."
echo ""

# Delete Kind cluster
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
    info "Deleting Kind cluster '${CLUSTER_NAME}'..."
    kind delete cluster --name "${CLUSTER_NAME}" 2>&1 | grep -v "^Deleting cluster" || true
    success "Kind cluster deleted"
else
    info "Kind cluster '${CLUSTER_NAME}' not found (already deleted)"
fi

# Stop and delete Colima profile
if colima list 2>/dev/null | grep -q "^${PROFILE_NAME}"; then
    info "Stopping Colima profile '${PROFILE_NAME}'..."
    colima stop "${PROFILE_NAME}" 2>&1 | grep -v "^INFO" || true

    info "Deleting Colima profile '${PROFILE_NAME}'..."
    colima delete "${PROFILE_NAME}" --force 2>&1 | grep -v "^INFO" || true
    success "Colima profile deleted"
else
    info "Colima profile '${PROFILE_NAME}' not found (already deleted)"
fi

# Remove router repository
if [ -d "router" ]; then
    info "Removing router repository..."
    rm -rf router
    success "Router repository removed"
else
    info "Router repository not found (already removed)"
fi

# Remove test application manifest
if [ -f "test-app.yaml" ]; then
    info "Removing test application manifest..."
    rm -f test-app.yaml
    success "Test application manifest removed"
else
    info "Test application manifest not found (already removed)"
fi

# Remove Colima config override if it exists
if [ -f "${HOME}/.config/containers/containers.conf" ]; then
    warn "Found Colima/Podman config at ~/.config/containers/containers.conf"
    read -p "Remove this config file? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -f "${HOME}/.config/containers/containers.conf"
        success "Config file removed"
    else
        info "Config file preserved"
    fi
fi

# Clean up downloaded Fedora CoreOS image (from earlier Podman attempts)
if [ -d "${HOME}/.local/share/podman-machine-x86" ]; then
    warn "Found Podman machine images at ~/.local/share/podman-machine-x86"
    read -p "Remove these images (~650MB)? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "${HOME}/.local/share/podman-machine-x86"
        success "Podman machine images removed"
    else
        info "Podman machine images preserved"
    fi
fi

echo ""
success "Teardown complete!"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
info "What was removed:"
echo "  ✓ Kind cluster with Kubernetes nodes"
echo "  ✓ Colima profile with Docker"
echo "  ✓ OpenShift Router repository"
echo "  ✓ Test application manifests"
echo ""
info "What remains:"
echo "  • Nix development shell (flake.nix)"
echo "  • setup.sh and teardown.sh scripts"
echo ""
info "To start fresh, run: ${YELLOW}./setup.sh${NC}"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
