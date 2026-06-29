# Kubernetes Cluster on AWS EC2

Bootstrap a 3-node Kubernetes 1.31 cluster on AWS EC2 - one script per node, no EKS, no Terraform.

---

## Project Structure

```
kubeadm-kubernetes-Cluster-Setup/
│
├── README.md
├── .gitignore
│
└── scripts/
    ├── control-plane.sh       # Run on control-plane (Amazon Linux 2023)
    ├── worker-1.sh            # Run on worker-1    (Amazon Linux 2023)
    └── worker-2.sh            # Run on worker-2    (Ubuntu 22.04 LTS)
```

### What each script does

| Script | Node | Covers |
|--------|------|--------|
| `control-plane.sh` | control-plane | Kernel config -> SELinux -> containerd -> kubeadm/kubelet/kubectl -> `kubeadm init` -> Flannel CNI. Prints the join command at the end. |
| `worker-1.sh` | worker-1 | Kernel config -> SELinux -> containerd -> kubeadm/kubelet/kubectl -> joins the cluster. |
| `worker-2.sh` | worker-2 | Kernel config -> containerd (Docker CE repo) -> kubeadm/kubelet/kubectl -> joins the cluster. |

---

## Cluster Overview

```
Your Device (SSH)
      |
      v
+-------------------------------------------------------------+
|  AWS VPC  10.0.0.0/16                                       |
|  +-----------------------------------------------------+    |
|  |  Subnet  10.0.1.0/24  (same AZ for all nodes)       |    |
|  |                                                      |    |
|  |  +----------------+ +------------+ +------------+   |    |
|  |  | control-plane  | |  worker-1  | |  worker-2  |   |    |
|  |  | Amazon Linux   | |  Amazon    | |  Ubuntu    |   |    |
|  |  | 2023           | |  Linux     | |  22.04 LTS |   |    |
|  |  | 10.0.1.10      | | 10.0.1.11  | | 10.0.1.12  |   |    |
|  |  | t3.medium      | | t3.medium  | | t3.medium  |   |    |
|  |  +----------------+ +------------+ +------------+   |    |
|  +-----------------------------------------------------+    |
+-------------------------------------------------------------+
```

| Node | Private IP | OS | Instance |
|------|------------|----|----------|
| control-plane | 10.0.1.10 | Amazon Linux 2023 | t3.medium |
| worker-1 | 10.0.1.11 | Amazon Linux 2023 | t3.medium |
| worker-2 | 10.0.1.12 | Ubuntu 22.04 LTS | t3.medium |

**Stack:** Kubernetes 1.31 - containerd - Flannel CNI

---

## AWS Prerequisites (one-time manual setup)

### 1. Launch EC2 Instances

| Setting | Value |
|---------|-------|
| AMI - control-plane + worker-1 | Amazon Linux 2023 (latest) |
| AMI - worker-2 | Ubuntu Server 22.04 LTS |
| Instance type | t3.medium (2 vCPU, 4 GB RAM) |
| Storage | 20 GB gp3 EBS |
| VPC + Subnet | Same VPC, same subnet, same AZ for all three |
| Auto-assign public IP | Enabled |
| Key pair | Same `.pem` key for all three |

### 2. Security Group

Create **one** security group and attach it to all three instances.

**Inbound rules:**

| Port | Protocol | Source | Purpose |
|------|----------|--------|---------|
| 22 | TCP | Your public IP | SSH |
| 6443 | TCP | Security group (self) | kube-apiserver |
| 2379-2380 | TCP | Security group (self) | etcd |
| 10250 | TCP | Security group (self) | kubelet API |
| 10257 | TCP | Security group (self) | kube-controller-manager |
| 10259 | TCP | Security group (self) | kube-scheduler |
| 8472 | UDP | Security group (self) | Flannel VXLAN |
| 4789 | UDP | Security group (self) | Flannel VXLAN (alt) |
| All traffic | All | Security group (self) | Pod networking |
| 30000-32767 | TCP | 0.0.0.0/0 | NodePort services |

**Outbound:** Allow all to `0.0.0.0/0`.

### 3. Note Your Private IPs

Record the private IP of each instance from the AWS Console and substitute them wherever this guide shows `10.0.1.10`, `10.0.1.11`, `10.0.1.12`.

---

## Getting Started - Clone & Run From Scratch

### Step 0 - SSH into each node

Open **three terminals**, one per node.

```bash
# Terminal 1 - control-plane (Amazon Linux)
ssh -i /path/to/key.pem ec2-user@<CONTROL-PLANE-PUBLIC-IP>

# Terminal 2 - worker-1 (Amazon Linux)
ssh -i /path/to/key.pem ec2-user@<WORKER-1-PUBLIC-IP>

# Terminal 3 - worker-2 (Ubuntu)
ssh -i /path/to/key.pem ubuntu@<WORKER-2-PUBLIC-IP>
```

> Find each public IP in the AWS Console under **EC2 -> Instances -> Public IPv4 address**.
> Public IPs change on every stop/start - re-check after each restart.

---

### Step 1 - Install git on each node

Run this on **all three nodes** before cloning:

```bash
# Amazon Linux (control-plane + worker-1)
sudo dnf install -y git

# Ubuntu (worker-2)
sudo apt-get update -y && sudo apt-get install -y git
```

---

### Step 2 - Clone the repo on each node

Run this on **all three nodes**:

```bash
git clone https://github.com/mennatallahkhaled513-cloud/kubeadm-kubernetes-Cluster-Setup.git
cd kubeadm-kubernetes-Cluster-Setup
chmod +x scripts/*.sh
```

Verify the scripts are there:

```bash
ls scripts/
# control-plane.sh  worker-1.sh  worker-2.sh
```

---

### Step 3 - Add node IPs to /etc/hosts on each node

This lets nodes find each other by hostname. Run on **all three nodes** - replace the IPs with your actual private IPs:

```bash
cat <<EOF | sudo tee -a /etc/hosts
10.0.1.10  control-plane
10.0.1.11  worker-1
10.0.1.12  worker-2
EOF
```

Verify connectivity:

```bash
ping -c 2 control-plane
ping -c 2 worker-1
ping -c 2 worker-2
```

---

### Step 4 - Run the control-plane script

**On the control-plane node only:**

```bash
./scripts/control-plane.sh 10.0.1.10
```

> Replace `10.0.1.10` with your actual control-plane **private** IP.

This script will:
- Disable swap
- Load kernel modules (`overlay`, `br_netfilter`)
- Apply sysctl networking parameters
- Disable SELinux (set to permissive)
- Install containerd and configure `SystemdCgroup = true`
- Install `kubeadm`, `kubelet`, `kubectl`
- Pull Kubernetes container images
- Run `kubeadm init` to bootstrap the cluster
- Configure `kubectl` for the current user
- Install Flannel CNI (pod networking)

When it finishes, it prints the join command - **copy it**:

```
========================================================================
  CONTROL PLANE IS READY.

  Run this command on EACH WORKER NODE:

  sudo kubeadm join 10.0.1.10:6443 --token <TOKEN> \
      --discovery-token-ca-cert-hash sha256:<HASH>

  Tokens expire in 24h.
  Regenerate: kubeadm token create --print-join-command
========================================================================
```

> The join command is also saved to `/tmp/worker-join-command.sh` on the control-plane.

Check the control-plane is up:

```bash
kubectl get nodes
# NAME            STATUS   ROLES           AGE   VERSION
# control-plane   Ready    control-plane   2m    v1.31.x
```

---

### Step 5 - Run the worker scripts (both at the same time)

Open your worker terminals and run both in parallel.

**On worker-1 (Amazon Linux):**

```bash
./scripts/worker-1.sh "kubeadm join 10.0.1.10:6443 --token <TOKEN> --discovery-token-ca-cert-hash sha256:<HASH>"
```

**On worker-2 (Ubuntu):**

```bash
./scripts/worker-2.sh "kubeadm join 10.0.1.10:6443 --token <TOKEN> --discovery-token-ca-cert-hash sha256:<HASH>"
```

> Paste the full join command from Step 4 inside double quotes.

Each worker script will:
- Disable swap
- Load kernel modules
- Apply sysctl parameters
- Install containerd with `SystemdCgroup = true`
- Install `kubeadm`, `kubelet`, `kubectl`
- Install missing preflight dependencies (`conntrack`, `iproute`)
- Run `kubeadm join` to connect to the control plane

> **Token expired?** Regenerate on the control-plane:
> ```bash
> kubeadm token create --print-join-command
> ```

---

## Run Order Summary

```
All 3 nodes ──► git clone + chmod + /etc/hosts
                        |
                        v
control-plane ────────► control-plane.sh 10.0.1.10
                        |
                        |  prints join command
                        v
worker-1 ────────────► worker-1.sh "kubeadm join ..."  ──┐ parallel
worker-2 ────────────► worker-2.sh "kubeadm join ..."  ──┘
```

---

## Troubleshooting

### Reset a node and start over

```bash
sudo kubeadm reset -f
sudo rm -rf /etc/kubernetes /var/lib/etcd ~/.kube
sudo iptables -F && sudo iptables -t nat -F && sudo iptables -t mangle -F && sudo iptables -X
```

Then re-run the node's script from scratch.

### Node stuck in NotReady

```bash
kubectl describe node <node-name>      # read the Conditions section
kubectl get pods -n kube-flannel       # Flannel must be Running on that node
```

### kubelet logs

```bash
sudo journalctl -xeu kubelet -f
```

### CoreDNS stuck Pending or CrashLoopBackOff

Flannel must be fully Running before CoreDNS can start - fix Flannel first.

```bash
kubectl get pods -n kube-flannel
kubectl get pods -n kube-system -l k8s-app=kube-dns
```

Test DNS resolution from inside the cluster:

```bash
kubectl run dnstest --rm -it --image=busybox:1.28 --restart=Never -- nslookup kubernetes.default
```

### API server reachable from a worker?

```bash
curl -k https://10.0.1.10:6443/healthz
# expected: ok
```

### SELinux blocking something (Amazon Linux only)

```bash
sudo ausearch -m avc -ts recent
getenforce   # should be Permissive
```

### Test Flannel VXLAN between nodes

```bash
nc -zuv 10.0.1.11 8472
```

---

## Optional: metrics-server

Enables `kubectl top nodes` and `kubectl top pods`:

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# Fix self-signed cert issue on kubeadm clusters:
kubectl -n kube-system patch deployment metrics-server --type='json' \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

kubectl top nodes
kubectl top pods -A
```

---

## Quick Reference

| Command | What it does |
|---------|-------------|
| `kubectl get nodes -o wide` | All nodes with IP and OS |
| `kubectl get pods -A` | Every pod in the cluster |
| `kubectl describe node <name>` | Conditions, events, resources |
| `kubectl drain <node> --ignore-daemonsets` | Evict pods before maintenance |
| `kubectl cordon <node>` | Stop scheduling new pods on this node |
| `kubectl uncordon <node>` | Allow scheduling again |
| `kubeadm token list` | See active bootstrap tokens |
| `kubeadm token create --print-join-command` | New join command (24h TTL) |
| `kubectl logs -n kube-system <pod>` | Control plane component logs |
| `sudo crictl ps` | Containers running on this node |
