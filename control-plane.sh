
#!/usr/bin/env bash
# =============================================================================
# Kubernetes Control Plane Setup Script
# Node: control-plane (Amazon Linux 2023)
# Private IP: 172.31.21.8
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
POD_CIDR="10.244.0.0/16"

echo ""
echo "============================================================"
echo " Kubernetes Control Plane Setup - Amazon Linux 2023"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------------
# Hostname
# -----------------------------------------------------------------------------
info "Setting hostname..."
sudo hostnamectl set-hostname control-plane

# -----------------------------------------------------------------------------
# /etc/hosts
# -----------------------------------------------------------------------------
info "Updating /etc/hosts..."

grep -q "control-plane" /etc/hosts || cat <<EOF | sudo tee -a /etc/hosts

172.31.21.8   control-plane
172.31.26.71  worker-1
172.31.6.43   worker-2

EOF

success "/etc/hosts updated."

# -----------------------------------------------------------------------------
# Disable swap
# -----------------------------------------------------------------------------
info "Disabling swap..."

sudo swapoff -a
sudo sed -i '/ swap / s/^/#/' /etc/fstab

success "Swap disabled."

# -----------------------------------------------------------------------------
# Kernel modules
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

sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' \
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
# Install Kubernetes packages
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

# -----------------------------------------------------------------------------
# Pull Images
# -----------------------------------------------------------------------------
EXACT_VERSION=$(kubeadm version -o short)

info "Pulling images..."

sudo kubeadm config images pull \
--kubernetes-version="${EXACT_VERSION}"

success "Images downloaded."

# -----------------------------------------------------------------------------
# Initialize Cluster
# -----------------------------------------------------------------------------
info "Initializing Kubernetes Control Plane..."

sudo kubeadm init \
--apiserver-advertise-address="${CONTROL_PLANE_IP}" \
--pod-network-cidr="${POD_CIDR}" \
--kubernetes-version="${EXACT_VERSION}" \
2>&1 | tee /tmp/kubeadm-init.log

# -----------------------------------------------------------------------------
# Configure kubectl
# -----------------------------------------------------------------------------
info "Configuring kubectl..."

mkdir -p $HOME/.kube

sudo cp /etc/kubernetes/admin.conf \
$HOME/.kube/config

sudo chown $(id -u):$(id -g) \
$HOME/.kube/config

success "kubectl configured."

# -----------------------------------------------------------------------------
# Install Flannel
# -----------------------------------------------------------------------------
info "Installing Flannel..."

kubectl apply -f \
https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml

kubectl wait \
--namespace kube-flannel \
--for=condition=Ready pod \
--selector=app=flannel \
--timeout=180s || true

success "Flannel installed."

# -----------------------------------------------------------------------------
# Save Join Command
# -----------------------------------------------------------------------------
JOIN_CMD=$(grep "kubeadm join" /tmp/kubeadm-init.log -A1 | tr -d '\\\n')

echo ""
echo "============================================================"
echo "JOIN COMMAND"
echo "============================================================"
echo ""

echo "sudo ${JOIN_CMD#kubeadm }"

echo ""

echo "sudo ${JOIN_CMD#kubeadm }" > /tmp/k8s-join-command.txt

success "Join command saved."

# -----------------------------------------------------------------------------
# Cluster Status
# -----------------------------------------------------------------------------
echo ""

kubectl get nodes -o wide

echo ""

success "Control Plane setup completed successfully."

echo ""
echo "Run the worker setup scripts next."
echo ""

