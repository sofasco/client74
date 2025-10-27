#!/bin/bash
# VirtualBox port forwarding setup script
# Creator: FERZPEDIA

VM_NAME=""
SSH_PORT="2222"
HTTP_PORT="8080"
HTTPS_PORT="8443"

# Warna untuk output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}=== FERZPEDIA VirtualBox Port Forward Setup ===${NC}"

# Cek VBoxManage ada
if ! command -v VBoxManage &> /dev/null; then
    echo -e "${RED}Error: VBoxManage tidak ditemukan. Pastikan VirtualBox terinstall dan dalam PATH${NC}"
    exit 1
fi

# Minta nama VM jika tidak disediakan
if [ -z "$VM_NAME" ]; then
    echo -e "${YELLOW}VMs yang tersedia:${NC}"
    VBoxManage list vms
    echo
    read -p "Masukkan nama VM Debian Anda: " VM_NAME
fi

# Validasi VM exists
if ! VBoxManage showvminfo "$VM_NAME" &> /dev/null; then
    echo -e "${RED}Error: VM '$VM_NAME' tidak ditemukan${NC}"
    exit 1
fi

echo -e "${YELLOW}Mengatur port forwarding untuk VM: $VM_NAME${NC}"

# Hapus rules yang ada (cleanup)
echo "Membersihkan rules port forwarding yang ada..."
VBoxManage modifyvm "$VM_NAME" --natpf1 delete "SSH" 2>/dev/null || true
VBoxManage modifyvm "$VM_NAME" --natpf1 delete "HTTP" 2>/dev/null || true
VBoxManage modifyvm "$VM_NAME" --natpf1 delete "HTTPS" 2>/dev/null || true

# Tambah rules baru
echo "Menambahkan rules port forwarding baru..."
VBoxManage modifyvm "$VM_NAME" --natpf1 "SSH,tcp,,$SSH_PORT,,22"
VBoxManage modifyvm "$VM_NAME" --natpf1 "HTTP,tcp,,$HTTP_PORT,,80"
VBoxManage modifyvm "$VM_NAME" --natpf1 "HTTPS,tcp,,$HTTPS_PORT,,443"

echo -e "${GREEN}Port forwarding berhasil dikonfigurasi:${NC}"
echo -e "SSH   : localhost:$SSH_PORT -> VM:22"
echo -e "HTTP  : localhost:$HTTP_PORT -> VM:80"
echo -e "HTTPS : localhost:$HTTPS_PORT -> VM:443"
echo
echo -e "${YELLOW}Untuk menggunakan:${NC}"
echo "1. SSH ke VM:"
echo "   ssh -p $SSH_PORT root@localhost"
echo
echo "2. Akses web (setelah menjalankan setup_debian_webserver.sh):"
echo "   http://localhost:$HTTP_PORT"
echo "   https://localhost:$HTTPS_PORT"
echo
echo -e "${GREEN}Creator: FERZPEDIA${NC}"