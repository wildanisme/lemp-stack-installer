# LEMP Installer (Non-Ansible, Cross Distro)

Script Bash untuk setup VPS fresh:
- Nginx
- MySQL-compatible database (`mysql-server` / `mariadb-server`)
- PHP-FPM multi versi: `8.1`, `8.2`, `8.3`, `8.4`
- Composer global
- Opsional hardening firewall + SSH

Supported:
- Debian/Ubuntu (`apt`)
- RHEL/CentOS/Rocky/Alma/Fedora (`dnf`/`yum`)

## File

- `install-lemp.sh`

## Quick Start

```bash
chmod +x install-lemp.sh
sudo ./install-lemp.sh
```

## Opsi Utama

```bash
sudo ./install-lemp.sh \
  --php 8.1,8.2,8.3,8.4 \
  --db auto \
  --extras yes \
  --composer yes
```

- `--php`: versi PHP yang dipasang (valid: `8.1,8.2,8.3,8.4`)
- `--db`: `auto|mysql|mariadb`
- `--extras`: `yes|no` (certbot, fail2ban, redis, supervisor, dll)
- `--composer`: `yes|no`

## Credential Database

Installer bisa minta input credential DB interaktif:
- set/update password root DB
- buat database + user aplikasi

Default: `--prompt-db yes`

Untuk mode non-interaktif, kirim via argumen:

```bash
sudo ./install-lemp.sh \
  --prompt-db no \
  --db-admin-pass 'CurrentRootPass' \
  --db-root-pass 'NewRootPass#123' \
  --db-app-name appdb \
  --db-app-user appuser \
  --db-app-pass 'AppPass#123'
```

## Dry Run dan Logging

- `--dry-run`: tampilkan rencana perubahan tanpa eksekusi
- `--log-file /path/file.log`: ubah lokasi log (default `/var/log/lemp-installer.log`)

Contoh:

```bash
sudo ./install-lemp.sh --dry-run
sudo ./install-lemp.sh --log-file /var/log/lemp-client-a.log
```

## Hardening Opsional

- `--hardening yes`: aktifkan firewall
  - Debian/Ubuntu: `ufw` (allow SSH/80/443)
  - RPM family: `firewalld` (allow ssh/http/https)
- `--ssh-hardening yes`: nonaktifkan SSH password auth (`PasswordAuthentication no`)

Contoh:

```bash
sudo ./install-lemp.sh --hardening yes
sudo ./install-lemp.sh --hardening yes --ssh-hardening yes
```

## Catatan Teknis

- Script ini menambahkan repo PHP eksternal agar `8.1-8.4` tersedia:
  - Ubuntu: Ondrej PPA
  - Debian: Sury
  - RPM family: Remi
- Untuk host RPM, jika `mysql-server` tidak tersedia, mode `auto` fallback ke `mariadb-server`.
- Snippet Nginx per versi dibuat di `/etc/nginx/snippets/php<versi>-fpm.conf`.
