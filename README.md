# FERZPEDIA — Debian VM automated webserver setup

This repository contains a single automated script to configure a Debian VM (VirtualBox / Oracle VM / other) so it will:

- Configure IP address (temporary or persistent)
- Configure DNS
- Install and configure nginx to serve a simple page that shows “it works!”
- Obtain HTTPS certificates either via Let's Encrypt (certbot) or generate a self-signed certificate
- Make minimal firewall adjustments (via UFW) if available

Features added:
- Preflight check mode (`--preflight`) to validate network, DNS, and port readiness before making changes.
- Persistent network config support for multiple backends: ifupdown (`/etc/network/interfaces.d/`), systemd-networkd (`/etc/systemd/network/`), and NetworkManager (via `nmcli`). The script auto-detects the active backend and writes the appropriate files when `--persist` is used.

Creator: FERZPEDIA

Files
 - `setup_debian_webserver.sh` — the main script. Run as root (sudo).

Quick summary / contract
 - Inputs: IP, netmask, gateway, DNS servers, domain (optional), email for certbot
 - Outputs: nginx serves `/var/www/ferzpedia_site/index.html` with "it works!"; HTTPS configured (if possible)
 - Error modes: Network restart may disrupt SSH; Let's Encrypt can fail if domain doesn't resolve or ports are closed
 - Success criteria: curl http://VM_IP/ and https://domain/ (if domain + cert worked) return a page with "it works!"

Usage
 1. Put a snapshot of the VM before running.
 2. Copy `setup_debian_webserver.sh` to the Debian VM (it's already in this workspace if you opened the VM's shared folder).
 3. Make it executable:

```bash
sudo chmod +x /home/ferdinand/Documents/Client74/setup_debian_webserver.sh
```

4. Example (non-interactive):

```bash
sudo /home/ferdinand/Documents/Client74/setup_debian_webserver.sh \
  -i 192.168.56.101 -m 24 -g 192.168.56.1 -n 1.1.1.1,8.8.8.8 \
  -D example.com --persist --https auto -e admin@example.com -y
```

Preflight mode (recommended before first run)

```bash
sudo /home/ferdinand/Documents/Client74/setup_debian_webserver.sh --preflight -D example.com
```

This prints interface / routing info, DNS resolution for `example.com`, local port checks, environment hints (NAT vs bridged), and certbot presence. Review output and ensure:
- If VM is NAT (e.g., VirtualBox NAT with address 10.0.2.x), configure host port forwarding for 80 and 443.
- Domain points to VM public IP if you plan to use Let's Encrypt.

Network backend notes
- ifupdown: the script writes `/etc/network/interfaces.d/99-ferzpedia-<iface>.cfg`.
- systemd-networkd: the script writes `/etc/systemd/network/10-ferzpedia-<iface>.network` and restarts `systemd-networkd`.
- NetworkManager: the script uses `nmcli` to create a connection profile and bring it up. `nmcli` must be present.

Safety
- Always take a VM snapshot before running with `--persist` (changing persistent network settings can drop SSH access). Use the VM console to recover if needed.

Notes & environment tips
```markdown
# FERZPEDIA — Debian VM automated webserver setup (lengkap)

Dokumentasi lengkap untuk skrip otomatisasi yang menyiapkan webserver (nginx) pada Debian VM di VirtualBox / Oracle VM / lingkungan virtual lain.

## Isi repo
- `setup_debian_webserver.sh` — skrip utama (bash). Menangani konfigurasi IP/DNS, instalasi nginx, konfigurasi site, HTTPS (Let's Encrypt atau self-signed), dan mekanisme persistensi untuk beberapa backend jaringan.

Creator: FERZPEDIA

## Kontrak singkat (apa yang dilakukan skrip)
- **Input** (opsional/mandatory tergantung skenario):
  - `-i IP` : alamat IP yang ingin Anda atur di VM
  - `-m NETMASK` : prefix atau dotted netmask (contoh: `24` atau `255.255.255.0`)
  - `-g GATEWAY` : gateway IP
  - `-n DNS` : daftar DNS dipisah koma (contoh: `1.1.1.1,8.8.8.8`)
  - `-D DOMAIN` : domain yang ingin Anda gunakan untuk HTTPS
  - `-e EMAIL` : email untuk pendaftaran Let's Encrypt
  - `--persist` : tulis konfigurasi jaringan persistent sesuai backend
  - `--preflight` : jalankan pemeriksaan non-destruktif untuk kesiapan environment
  - `--https {auto|letsencrypt|selfsigned}` : metode HTTPS

- **Output**:
  - nginx terpasang dan melayani `/var/www/ferzpedia_site/index.html` berisi "it works!"
  - HTTPS disiapkan: Let's Encrypt jika memungkinkan, atau self-signed sebagai fallback
  - Jika `--persist` digunakan, file konfigurasi network akan ditulis sesuai backend (ifupdown, systemd-networkd, NetworkManager)
  - Backup file yang diubah disimpan di `/root/ferzpedia_backup_<TIMESTAMP>/`

- **Sukses** dikatakan bila:
  - `http://VM_IP/` menampilkan halaman dengan "it works!"
  - Jika domain + Let's Encrypt digunakan: `https://yourdomain/` memuat dengan sertifikat valid

## Persyaratan & Asumsi
- Debian (versi modern) di VM.
- Akses `root` / `sudo`.
- Untuk Let's Encrypt: domain harus mengarah ke IP publik VM (atau host yang mem-forward port 80/443 ke VM). Port 80/443 harus dapat diakses dari Internet.
- VirtualBox: jika VM di NAT (default), Anda harus atur port forwarding di host.

## Keamanan penting
- Ambil snapshot VM sebelum menjalankan skrip dengan `--persist`.
- Ganti password default atau jangan gunakan password lemah di sistem produksi.

## Opsi utama (ringkas)
- `-i IP` : alamat IP (opsional)
- `-m NETMASK` : prefix (24) atau dotted (255.255.255.0)
- `-g GATEWAY` : gateway
- `-n DNS` : DNS servers, koma pemisah
- `-D DOMAIN` : domain (untuk Let's Encrypt)
- `--persist` : buat konfigurasi jaringan persistent sesuai backend
- `--preflight` : jalankan pemeriksaan kesiapan (non-destructive)
- `--https auto|letsencrypt|selfsigned` : pilih cara HTTPS
- `-e EMAIL` : email untuk let's encrypt
- `-y` : non-interactive (jawab yes otomatis)

## Langkah pra-penerapan (Wajib direkomendasikan)
1. Ambil snapshot VM.
2. Jalankan preflight dan periksa output:

```bash
sudo ./setup_debian_webserver.sh --preflight -D example.com
```

Perhatikan:
- Apakah VM di NAT (contoh IP `10.0.2.15`)? Jika ya, Anda perlu port forwarding di host untuk ports 80 & 443.
- Jika domain diberikan, apakah `dig example.com` menunjuk ke IP VM atau IP publik host?

## Contoh penggunaan (praktis)

- Non-persistent (aman untuk NAT, tanpa mengubah konfigurasi jaringan permanent):
```bash
sudo ./setup_debian_webserver.sh -n 1.1.1.1,8.8.8.8 -D example.com --https auto -e admin@example.com -y
```

- Persistent (Bridged mode, Anda tahu IP/GW dan ingin men-setting static persist):
```bash
sudo ./setup_debian_webserver.sh -i 192.168.1.123 -m 24 -g 192.168.1.1 -n 1.1.1.1,8.8.8.8 -D example.com --persist --https auto -e admin@example.com -y
```

## VirtualBox notes
- NAT (default): VM alamat contoh `10.0.2.15` dan gateway `10.0.2.2`. Untuk akses dari host/Internet, buat port forwarding lewat `VBoxManage modifyvm` atau GUI settings.
- Bridged: VM dapat IP di jaringan yang sama seperti host — ini paling mudah untuk penggunaan domain/Let's Encrypt.

## Bagaimana skrip memilih cara membuat konfigurasi persistent
- Skrip mendeteksi backend jaringan dan menulis file yang sesuai:
  - ifupdown → `/etc/network/interfaces.d/99-ferzpedia-<iface>.cfg`
  - systemd-networkd → `/etc/systemd/network/10-ferzpedia-<iface>.network`
  - NetworkManager → membuat koneksi via `nmcli`

## HTTPS: Let's Encrypt vs Self-signed
- Jika `--https letsencrypt` atau `--https auto` with domain: skrip menginstal `certbot` dan mencoba `certbot --nginx`.
- Jika Let's Encrypt gagal (domain tidak resolve atau port tertutup), skrip membuat sertifikat self-signed dan menambahkan blok 443 yang sesuai.

## Systemd timer (saran untuk production)
Berikut contoh unit service + timer untuk menjalankan `certbot renew` otomatis. Simpan file ini di VM jika Anda menggunakan Let's Encrypt.

`/etc/systemd/system/certbot-renew.service`
```ini
[Unit]
Description=Run certbot renew

[Service]
Type=oneshot
ExecStart=/usr/bin/certbot renew --quiet
```

`/etc/systemd/system/certbot-renew.timer`
```ini
[Unit]
Description=Daily certbot renew timer

[Timer]
OnCalendar=daily
Persistent=true

[Install]
WantedBy=timers.target
```

Aktifkan:
```bash
sudo systemctl enable --now certbot-renew.timer
```

## Verifikasi pasca-run (cepat)
- Cek nginx status dan config:
```bash
sudo nginx -t
sudo systemctl status nginx
```
- Cek halaman:
```bash
curl -I http://<VM-IP>
curl -I https://<VM-IP> -k    # -k jika self-signed
curl -I https://<DOMAIN>     # valid jika Let's Encrypt issued
```
- Cek sertifikat:
```bash
sudo ls -l /etc/letsencrypt/live || sudo ls -l /etc/ssl/ferzpedia
```

## Troubleshooting (cepat)
- Certbot fails: periksa DNS (A record), port forwarding, dan `/var/log/letsencrypt/letsencrypt.log`.
- SSH lost after persist: gunakan VirtualBox console atau revert snapshot. Periksa file backup di `/root/ferzpedia_backup_<TIMESTAMP>/`.
- Nginx error: `nginx -t` lalu `journalctl -u nginx --no-pager`.

## Files yang dibuat/diubah oleh skrip
- `/var/www/ferzpedia_site/index.html` — webroot page (it works)
- `/etc/nginx/sites-available/ferzpedia.conf` dan symlink di `sites-enabled`
- certificate paths: `/etc/letsencrypt/...` (lets encrypt) atau `/etc/ssl/ferzpedia/*.crt` (self-signed)
- backup: `/root/ferzpedia_backup_<TIMESTAMP>/` (file konfigurasi asli yang diubah)

## FAQ cepat
- **Q:** Saya tidak punya domain, bisakah tetap dipakai?
  **A:** Ya — script akan buat self-signed cert dan Anda tetap bisa mengakses via IP (atau host port forwarding). Browser akan menampilkan warning untuk self-signed.

- **Q:** Saya takut kehilangan akses SSH setelah `--persist`. Bagaimana aman?
  **A:** Ambil snapshot VM. Alternatif: jalankan tanpa `--persist` di NAT mode, uji lalu jika oke, lakukan `--persist` di bridged mode atau via console.

## Support / Next steps
- Saya dapat menambahkan:
  - Vagrantfile untuk test-harness end-to-end
  - Mode dry-run yang menampilkan perubahan tanpa menerapkannya
  - Otomatisasi port-forwarding host (but this manipulates host VirtualBox; require host-side commands)

Terima kasih — Creator: FERZPEDIA

```
