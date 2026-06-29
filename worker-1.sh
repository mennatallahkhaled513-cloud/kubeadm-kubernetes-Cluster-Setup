
#!/usr/bin/env bash
# =============================================================================
# Kubernetes Worker-1 Setup Script
# Node: worker-1 (Amazon Linux 2023)
# Private IP: 172.31.26.71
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
# ./02-worker1-setup.sh "sudo kubeadm join 172.31.21.8:6443 --token xxx --discovery-token-ca-cert-hash sha256:yyy"
# -----------------------------------------------------------------------------

JOIN_CMD="${1:-}"

if [[ -z "${JOIN_CMD}" ]]; then
    die "Usage: $0 \"sudo kubeadm join ${CONTROL_PLANE_IP}:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>\""
fi

echo ""
echo "============================================================"
echo " Kubernetes Worker-1 Setup - Amazon Linux 2023"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------------
# Hostname
# -----------------------------------------------------------------------------
info "Setting hostname..."

sudo hostnamectl set-hostname worker-1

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
info "Applying sysctl configuration..."

cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables=1
net.bridge.bridge-nf-call-ip6tables=1
net.ipv4.ip_forward=1
EOF

sudo sysctl --system >/dev/null

success "Sysctl configured."

# -----------------------------------------------------------------------------
# SELinux
# -----------------------------------------------------------------------------
info "Setting SELinux permissive..."

sudo setenforce 0 || true
sudo sed -i 's/^SELINUX=enforcing$/SELINUX=permissive/' /etc/selinux/config || true

success "SELinux configured."

# -----------------------------------------------------------------------------
# Install containerd
# -----------------------------------------------------------------------------
info "Installing containerd..."

sudo dnf install -y containerd

sudo mkdir -p /etc/containerd

containerd config default | sudo tee /etc/containerd/config.toml >/dev/null

sudo sed -i \
's/SystemdCgroup = false/SystemdCgroup = true/' \
/etc/containerd/config.toml

sudo systemctl enable --now containerd

success "containerd installed."

# -----------------------------------------------------------------------------
# Kubernetes Repository
# -----------------------------------------------------------------------------
info "Adding Kubernetes repository..."

cat <<EOF | sudo tee /etc/yum.repos.d/kubernetes.repo
[kubernetes]
name=Kubernetes
baseurl=https://pkgs.k8s.io/core:/stable:/v1.31/rpm/
enabled=1
gpgcheck=1
gpgkey=https://pkgs.k8s.io/core:/stable:/v1.31/rpm/repodata/repomd.xml.key
exclude=kubelet kubeadm kubectl cri-tools kubernetes-cni
EOF

# -----------------------------------------------------------------------------
# Install Kubernetes Packages
# -----------------------------------------------------------------------------
info "Installing kubelet kubeadm kubectl..."

sudo dnf install -y \
kubelet \
kubeadm \
kubectl \
--disableexcludes=kubernetes

sudo systemctl enable --now kubelet

success "Kubernetes packages installed."

# -----------------------------------------------------------------------------
# Dependencies
# -----------------------------------------------------------------------------
info "Installing dependencies..."

sudo dnf install -y conntrack-tools iproute

success "Dependencies installed."

# -----------------------------------------------------------------------------
# Join Cluster
# -----------------------------------------------------------------------------
info "Joining Kubernetes cluster..."

eval "${JOIN_CMD}"

echo ""
success "Worker-1 joined the cluster successfully."
echo ""

echo "Verify from the Control Plane:"
echo ""

echo "kubectl get nodes -o wide"

echo ""


