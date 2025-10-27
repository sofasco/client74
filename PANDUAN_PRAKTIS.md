# Panduan Praktis Penggunaan Skrip Setup Debian Webserver
Creator: FERZPEDIA

## A. Persiapan Awal di VirtualBox

### 1. Siapkan VM Debian
- Buka VirtualBox
- Pastikan VM Debian sudah dibuat dan bisa boot
- **PENTING**: Ambil snapshot VM sebelum mulai (untuk backup)

### 2. Pilih Mode Network yang Sesuai
Anda punya 2 pilihan:

#### Mode NAT (Lebih aman untuk testing):
1. Di VirtualBox Manager, pilih VM Anda
2. Klik Settings -> Network
3. Di Adapter 1, pilih "Attached to: NAT"
4. Klik "Advanced" dan catat MAC Address
5. Klik "Port Forwarding"
6. Tambahkan rules berikut:
   ```
   Nama    | Protocol | Host IP   | Host Port | Guest IP   | Guest Port
   SSH     | TCP      |          | 2222      |           | 22
   HTTP    | TCP      |          | 8080      |           | 80
   HTTPS   | TCP      |          | 8443      |           | 443
   ```

#### Mode Bridged (Untuk production):
1. Di VirtualBox Manager, pilih VM Anda
2. Klik Settings -> Network
3. Di Adapter 1, pilih "Attached to: Bridged Adapter"
4. Pilih network card komputer Anda yang terhubung ke internet

## B. Menjalankan Skrip

### 1. Mode NAT (Testing)
```bash
# 1. Copy skrip ke VM (dari host ke VM):
scp -P 2222 setup_debian_webserver.sh root@localhost:/root/

# 2. SSH ke VM:
ssh -p 2222 root@localhost

# 3. Di dalam VM, jalankan preflight check dulu:
cd /root
chmod +x setup_debian_webserver.sh
./setup_debian_webserver.sh --preflight

# 4. Jika preflight OK, jalankan skrip (mode aman):
./setup_debian_webserver.sh -n "1.1.1.1,8.8.8.8" --https selfsigned -y
```

### 2. Mode Bridged (Production)
```bash
# 1. Di VM, cek interface dan gateway:
ip a
ip route

# 2. Jalankan preflight:
./setup_debian_webserver.sh --preflight

# 3. Jalankan dengan IP static (ganti sesuai network Anda):
./setup_debian_webserver.sh -i 192.168.1.100 -m 24 -g 192.168.1.1 \
    -n "1.1.1.1,8.8.8.8" -D "domain-anda.com" \
    --persist --https auto -e "email@anda.com" -y
```

## C. Verifikasi Instalasi

### 1. Cek Service Nginx
```bash
systemctl status nginx
```

### 2. Cek Web Server
```bash
# Via IP:
curl -I http://localhost
curl -I https://localhost -k  # -k untuk self-signed cert

# Dari host (mode NAT):
curl -I http://localhost:8080
curl -I https://localhost:8443 -k

# Dari host (mode bridged):
curl -I http://IP-VM
curl -I https://IP-VM -k
```

### 3. Cek HTTPS/Sertifikat
```bash
# Cek sertifikat yang terpasang:
ls -l /etc/letsencrypt/live/   # Jika pakai Let's Encrypt
ls -l /etc/ssl/ferzpedia/      # Jika pakai self-signed
```

## D. Auto-Renew Certificate (Untuk Let's Encrypt)

### 1. Setup Systemd Timer
```bash
# Copy file service & timer:
cp certbot-renew.service /etc/systemd/system/
cp certbot-renew.timer /etc/systemd/system/

# Aktifkan & jalankan timer:
systemctl enable certbot-renew.timer
systemctl start certbot-renew.timer

# Verifikasi timer aktif:
systemctl list-timers | grep certbot
```

## E. Troubleshooting Umum

### 1. Kehilangan Akses SSH
- Gunakan console VirtualBox untuk login
- Cek file backup di `/root/ferzpedia_backup_<TIMESTAMP>/`
- Atau revert ke snapshot yang dibuat sebelumnya

### 2. Nginx Error
```bash
# Cek config nginx:
nginx -t

# Cek error log:
tail -f /var/log/nginx/error.log
```

### 3. HTTPS/Certbot Issues
```bash
# Cek log certbot:
tail -f /var/log/letsencrypt/letsencrypt.log

# Test obtainment (dry-run):
certbot certonly --dry-run -d domain-anda.com
```

### 4. Network Issues
```bash
# Cek IP & routing:
ip a
ip route

# Cek DNS:
dig domain-anda.com
ping -c4 1.1.1.1
```

## F. Backup & Restore

### 1. Lokasi Backup
- Semua file yang dimodifikasi dibackup ke: `/root/ferzpedia_backup_<TIMESTAMP>/`
- Snapshot VirtualBox (sangat direkomendasikan sebelum menjalankan skrip)

### 2. Cara Restore
```bash
# Dari backup file:
cp -r /root/ferzpedia_backup_<TIMESTAMP>/* /

# Atau gunakan VirtualBox:
1. Matikan VM
2. Klik kanan pada VM -> Snapshots
3. Pilih snapshot sebelum perubahan
4. Klik Restore
```

---
Dibuat dengan ❤️ oleh FERZPEDIA