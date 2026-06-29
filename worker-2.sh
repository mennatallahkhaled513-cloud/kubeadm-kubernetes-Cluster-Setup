
#!/usr/bin/env bash
# =============================================================================
# Kubernetes Worker-2 Setup Script
# Node: worker-2 (Ubuntu 22.04 LTS)
# Private IP: 172.31.6.43
# Kubernetes version: 1.31
# =============================================================================

set -euo pipefail

# -- Color output -------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()     { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# -----------------------------------------------------------------------------
# AWS EC2 Private IPs
# -----------------------------------------------------------------------------
CONTROL_PLANE_IP="172.31.21.8"
WORKER1_IP="172.31.26.71"
WORKER2_IP="172.31.6.43"

K8S_VERSION="v1.31.14"

# -----------------------------------------------------------------------------
# Join command
#
# Usage:
# ./03-worker2-setup.sh "sudo kubeadm join 172.31.21.8:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>"
# -----------------------------------------------------------------------------
JOIN_CMD="${1:-}"

if [[ -z "${JOIN_CMD}" ]]; then
    die "Usage: $0 \"sudo kubeadm join ${CONTROL_PLANE_IP}:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>\""
fi

echo ""
echo "============================================================"
echo " Kubernetes Worker-2 Setup - Ubuntu 22.04 LTS"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------------
# Hostname
# -----------------------------------------------------------------------------
info "Setting hostname..."

sudo hostnamectl set-hostname worker-2

# -----------------------------------------------------------------------------
# /etc/hosts
# -----------------------------------------------------------------------------
info "Updating /etc/hosts..."

grep -q "control-plane" /etc/hosts || cat <<EOF | sudo tee -a /etc/hosts

${CONTROL_PLANE_IP}   control-plane
${WORKER1_IP}         worker-1
${WORKER2_IP}         worker-2

EOF

success "/etc/hosts updated."

# -----------------------------------------------------------------------------
# Disable Swap
# -----------------------------------------------------------------------------
info "Disabling swap..."

sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab

success "Swap disabled."

# -----------------------------------------------------------------------------
# Kernel Modules
# -----------------------------------------------------------------------------
info "Loading kernel modules..."

cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF

sudo modprobe overlay
sudo modprobe br_netfilter

success "Kernel modules loaded."

# -----------------------------------------------------------------------------
# Sysctl
# -----------------------------------------------------------------------------
info "Configuring sysctl..."

cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables=1
net.bridge.bridge-nf-call-ip6tables=1
net.ipv4.ip_forward=1
EOF

sudo sysctl --system >/dev/null

success "Sysctl configured."

# Ubuntu uses AppArmor (no SELinux configuration)

# -----------------------------------------------------------------------------
# Install containerd
# -----------------------------------------------------------------------------
info "Installing containerd dependencies..."

sudo apt-get update
sudo apt-get install -y \
ca-certificates \
curl \
gnupg \
lsb-release

info "Adding Docker repository..."

sudo install -m 0755 -d /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

sudo chmod a+r /etc/apt/keyrings/docker.gpg

echo \
"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
| sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

sudo apt-get update
sudo apt-get install -y containerd.io

success "containerd installed."

info "Configuring containerd..."

sudo mkdir -p /etc/containerd

containerd config default | \
sudo tee /etc/containerd/config.toml >/dev/null

sudo sed -i \
's/SystemdCgroup = false/SystemdCgroup = true/' \
/etc/containerd/config.toml

sudo systemctl restart containerd
sudo systemctl enable containerd

success "containerd configured."

# -----------------------------------------------------------------------------
# Kubernetes Repository
# -----------------------------------------------------------------------------
info "Installing Kubernetes repository..."

sudo apt-get install -y \
apt-transport-https \
ca-certificates \
curl \
gpg

curl -fsSL \
https://pkgs.k8s.io/core:/stable:/v1.31/deb/Release.key \
| sudo gpg --dearmor -o \
/etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo \
"deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.31/deb/ /" \
| sudo tee /etc/apt/sources.list.d/kubernetes.list

sudo apt-get update

sudo apt-get install -y \
kubelet \
kubeadm \
kubectl

sudo apt-mark hold \
kubelet \
kubeadm \
kubectl

sudo systemctl enable --now kubelet

success "Kubernetes packages installed."

# -----------------------------------------------------------------------------
# Dependencies
# -----------------------------------------------------------------------------
info "Installing conntrack..."

sudo apt-get install -y conntrack

success "Dependencies installed."

# -----------------------------------------------------------------------------
# Join Cluster
# -----------------------------------------------------------------------------
info "Joining Kubernetes cluster..."

eval "${JOIN_CMD}"

echo ""
success "Worker-2 joined the cluster successfully."
echo ""

echo "Verify from the Control Plane:"
echo ""

echo "kubectl get nodes -o wide"

echo ""

