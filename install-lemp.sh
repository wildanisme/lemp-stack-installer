#!/usr/bin/env bash
set -euo pipefail

SUPPORTED_PHP_VERSIONS=("8.1" "8.2" "8.3" "8.4")
PHP_VERSIONS=("8.1" "8.2" "8.3" "8.4")

DB_ENGINE="auto"
DB_ADMIN_PASSWORD=""
DB_ROOT_NEW_PASSWORD=""
DB_APP_NAME=""
DB_APP_USER=""
DB_APP_PASSWORD=""
PROMPT_DB="yes"

INSTALL_EXTRAS="yes"
INSTALL_COMPOSER="yes"
ENABLE_HARDENING="no"
ENABLE_SSH_HARDENING="no"
DRY_RUN="no"
LOG_FILE="/var/log/lemp-installer.log"

OS_ID=""
OS_VERSION_ID=""
OS_FAMILY=""
PKG_MGR=""
DB_PACKAGE=""
DB_SERVICE=""

log() {
  printf "\n[+] %s\n" "$*"
}

warn() {
  printf "\n[!] %s\n" "$*" >&2
}

die() {
  printf "\n[ERROR] %s\n" "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Usage:
  sudo bash install-lemp.sh [options]

Core:
  --php 8.1,8.2,8.3,8.4      PHP versions to install (default: all)
  --db auto|mysql|mariadb    Database engine (default: auto)
  --extras yes|no             Install common extras (default: yes)
  --composer yes|no           Install Composer globally (default: yes)

DB credentials:
  --prompt-db yes|no          Prompt DB credentials interactively (default: yes)
  --db-admin-pass PASS        Existing DB admin/root password (for SQL auth)
  --db-root-pass PASS         New root password to set
  --db-app-name NAME          Application database name
  --db-app-user USER          Application DB username
  --db-app-pass PASS          Application DB user password

Ops:
  --hardening yes|no          Firewall hardening (default: no)
  --ssh-hardening yes|no      SSH hardening: disable password auth (default: no)
  --dry-run                   Show planned changes without executing
  --log-file PATH             Installer log file (default: /var/log/lemp-installer.log)
  -h, --help                  Show this help

Examples:
  sudo bash install-lemp.sh
  sudo bash install-lemp.sh --php 8.2,8.3 --db mariadb
  sudo bash install-lemp.sh --db-root-pass 'RootPass#123' --db-app-name appdb --db-app-user app --db-app-pass 'AppPass#123'
  sudo bash install-lemp.sh --hardening yes --ssh-hardening yes
  sudo bash install-lemp.sh --dry-run
EOF
}

require_root() {
  [[ "${EUID}" -eq 0 ]] || die "Run as root (use sudo)."
}

cmd_to_string() {
  local out=""
  local arg
  for arg in "$@"; do
    printf -v out "%s%q " "$out" "$arg"
  done
  printf "%s" "${out% }"
}

run_cmd() {
  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] $(cmd_to_string "$@")"
    return 0
  fi
  "$@"
}

run_shell() {
  local script="$1"
  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] bash -c $(printf '%q' "$script")"
    return 0
  fi
  bash -c "$script"
}

is_tty() {
  [[ -t 0 ]]
}

ask_yes_no() {
  local prompt="$1"
  local default="${2:-no}"
  local answer=""

  if [[ "$default" == "yes" ]]; then
    read -r -p "$prompt [Y/n]: " answer || true
    answer="${answer:-Y}"
  else
    read -r -p "$prompt [y/N]: " answer || true
    answer="${answer:-N}"
  fi

  [[ "$answer" =~ ^[Yy]$ ]]
}

prompt_secret_twice() {
  local label="$1"
  local val1=""
  local val2=""
  while true; do
    read -r -s -p "$label: " val1
    echo
    read -r -s -p "Ulangi $label: " val2
    echo
    [[ -n "$val1" ]] || { warn "Password tidak boleh kosong."; continue; }
    [[ "$val1" == "$val2" ]] || { warn "Password tidak sama."; continue; }
    printf "%s" "$val1"
    return 0
  done
}

prompt_secret_once() {
  local label="$1"
  local val=""
  read -r -s -p "$label: " val
  echo
  printf "%s" "$val"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --php)
        [[ $# -ge 2 ]] || die "Missing value for --php"
        IFS=',' read -r -a PHP_VERSIONS <<<"$2"
        shift 2
        ;;
      --db)
        [[ $# -ge 2 ]] || die "Missing value for --db"
        DB_ENGINE="$2"
        shift 2
        ;;
      --extras)
        [[ $# -ge 2 ]] || die "Missing value for --extras"
        INSTALL_EXTRAS="$2"
        shift 2
        ;;
      --composer)
        [[ $# -ge 2 ]] || die "Missing value for --composer"
        INSTALL_COMPOSER="$2"
        shift 2
        ;;
      --prompt-db)
        [[ $# -ge 2 ]] || die "Missing value for --prompt-db"
        PROMPT_DB="$2"
        shift 2
        ;;
      --db-admin-pass)
        [[ $# -ge 2 ]] || die "Missing value for --db-admin-pass"
        DB_ADMIN_PASSWORD="$2"
        shift 2
        ;;
      --db-root-pass)
        [[ $# -ge 2 ]] || die "Missing value for --db-root-pass"
        DB_ROOT_NEW_PASSWORD="$2"
        shift 2
        ;;
      --db-app-name)
        [[ $# -ge 2 ]] || die "Missing value for --db-app-name"
        DB_APP_NAME="$2"
        shift 2
        ;;
      --db-app-user)
        [[ $# -ge 2 ]] || die "Missing value for --db-app-user"
        DB_APP_USER="$2"
        shift 2
        ;;
      --db-app-pass)
        [[ $# -ge 2 ]] || die "Missing value for --db-app-pass"
        DB_APP_PASSWORD="$2"
        shift 2
        ;;
      --hardening)
        [[ $# -ge 2 ]] || die "Missing value for --hardening"
        ENABLE_HARDENING="$2"
        shift 2
        ;;
      --ssh-hardening)
        [[ $# -ge 2 ]] || die "Missing value for --ssh-hardening"
        ENABLE_SSH_HARDENING="$2"
        shift 2
        ;;
      --dry-run)
        DRY_RUN="yes"
        shift
        ;;
      --log-file)
        [[ $# -ge 2 ]] || die "Missing value for --log-file"
        LOG_FILE="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown argument: $1"
        ;;
    esac
  done
}

contains() {
  local needle="$1"
  shift
  local item
  for item in "$@"; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

validate_name_pattern() {
  local val="$1"
  local label="$2"
  [[ "$val" =~ ^[a-zA-Z0-9_]+$ ]] || die "$label hanya boleh huruf/angka/underscore."
}

validate_inputs() {
  [[ "$DB_ENGINE" =~ ^(auto|mysql|mariadb)$ ]] || die "--db must be auto|mysql|mariadb"
  [[ "$INSTALL_EXTRAS" =~ ^(yes|no)$ ]] || die "--extras must be yes|no"
  [[ "$INSTALL_COMPOSER" =~ ^(yes|no)$ ]] || die "--composer must be yes|no"
  [[ "$PROMPT_DB" =~ ^(yes|no)$ ]] || die "--prompt-db must be yes|no"
  [[ "$ENABLE_HARDENING" =~ ^(yes|no)$ ]] || die "--hardening must be yes|no"
  [[ "$ENABLE_SSH_HARDENING" =~ ^(yes|no)$ ]] || die "--ssh-hardening must be yes|no"

  local cleaned=()
  local v
  for v in "${PHP_VERSIONS[@]}"; do
    v="$(echo "$v" | xargs)"
    [[ -n "$v" ]] || continue
    contains "$v" "${SUPPORTED_PHP_VERSIONS[@]}" || die "Unsupported PHP version: $v"
    cleaned+=("$v")
  done
  [[ "${#cleaned[@]}" -gt 0 ]] || die "No valid PHP version selected."
  PHP_VERSIONS=("${cleaned[@]}")

  if [[ -n "$DB_APP_NAME" ]]; then
    validate_name_pattern "$DB_APP_NAME" "db-app-name"
  fi
  if [[ -n "$DB_APP_USER" ]]; then
    validate_name_pattern "$DB_APP_USER" "db-app-user"
  fi

  if [[ "$PROMPT_DB" == "no" ]]; then
    if [[ -n "$DB_APP_NAME" || -n "$DB_APP_USER" || -n "$DB_APP_PASSWORD" ]]; then
      [[ -n "$DB_APP_NAME" && -n "$DB_APP_USER" && -n "$DB_APP_PASSWORD" ]] \
        || die "Saat --prompt-db no, set lengkap: --db-app-name --db-app-user --db-app-pass"
    fi
  fi
}

setup_logging() {
  if [[ "$DRY_RUN" == "yes" ]]; then
    log "Dry-run aktif. Logging ke file dinonaktifkan."
    return
  fi

  run_cmd mkdir -p "$(dirname "$LOG_FILE")"
  run_cmd touch "$LOG_FILE"
  run_cmd chmod 640 "$LOG_FILE"
  exec > >(tee -a "$LOG_FILE") 2>&1
  log "Logging to $LOG_FILE"
}

detect_os() {
  [[ -r /etc/os-release ]] || die "/etc/os-release not found."
  # shellcheck disable=SC1091
  . /etc/os-release

  OS_ID="${ID:-}"
  OS_VERSION_ID="${VERSION_ID:-}"

  if command -v apt-get >/dev/null 2>&1; then
    PKG_MGR="apt"
    OS_FAMILY="debian"
    return
  fi
  if command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
    OS_FAMILY="rpm"
    return
  fi
  if command -v yum >/dev/null 2>&1; then
    PKG_MGR="yum"
    OS_FAMILY="rpm"
    return
  fi

  die "Unsupported distro. Need apt, dnf, or yum."
}

refresh_cache() {
  case "$PKG_MGR" in
    apt) run_cmd apt-get update -y ;;
    dnf) run_cmd dnf makecache -y ;;
    yum) run_cmd yum makecache -y ;;
    *) die "Unknown package manager: $PKG_MGR" ;;
  esac
}

install_packages() {
  [[ "$#" -gt 0 ]] || return 0
  case "$PKG_MGR" in
    apt) run_cmd apt-get install -y "$@" ;;
    dnf) run_cmd dnf install -y "$@" ;;
    yum) run_cmd yum install -y "$@" ;;
    *) die "Unknown package manager: $PKG_MGR" ;;
  esac
}

package_available() {
  local pkg="$1"
  case "$PKG_MGR" in
    apt)
      apt-cache show "$pkg" >/dev/null 2>&1
      ;;
    dnf)
      dnf list --available "$pkg" >/dev/null 2>&1 || dnf list --installed "$pkg" >/dev/null 2>&1
      ;;
    yum)
      yum list available "$pkg" >/dev/null 2>&1 || yum list installed "$pkg" >/dev/null 2>&1
      ;;
    *)
      return 1
      ;;
  esac
}

enable_service() {
  local svc="$1"
  run_cmd systemctl enable --now "$svc"
}

setup_php_repo_debian() {
  log "Preparing PHP repository (Debian/Ubuntu)"
  install_packages software-properties-common ca-certificates lsb-release gnupg curl apt-transport-https

  if [[ "$OS_ID" == "ubuntu" ]]; then
    run_cmd add-apt-repository -y ppa:ondrej/php
  else
    local codename
    codename="$(. /etc/os-release && echo "${VERSION_CODENAME:-}")"
    [[ -n "$codename" ]] || die "Cannot detect Debian codename."

    run_shell "curl -fsSL https://packages.sury.org/php/apt.gpg | gpg --dearmor -o /usr/share/keyrings/sury-php.gpg"
    run_shell "printf 'deb [signed-by=/usr/share/keyrings/sury-php.gpg] https://packages.sury.org/php/ ${codename} main\n' > /etc/apt/sources.list.d/sury-php.list"
  fi

  refresh_cache
}

setup_php_repo_rpm() {
  log "Preparing PHP repository (Remi)"
  if [[ "$OS_ID" != "fedora" ]]; then
    install_packages epel-release || warn "epel-release not installed (continuing)."
  fi

  local major="${OS_VERSION_ID%%.*}"
  local remi_url=""
  if [[ "$OS_ID" == "fedora" ]]; then
    remi_url="https://rpms.remirepo.net/fedora/remi-release-${major}.rpm"
  else
    remi_url="https://rpms.remirepo.net/enterprise/remi-release-${major}.rpm"
  fi

  if ! rpm -q remi-release >/dev/null 2>&1; then
    install_packages "$remi_url"
  fi
  refresh_cache
}

select_database_package() {
  case "$OS_FAMILY" in
    debian)
      if [[ "$DB_ENGINE" == "mysql" ]]; then
        package_available mysql-server || die "mysql-server package unavailable."
        DB_PACKAGE="mysql-server"
        DB_SERVICE="mysql"
      elif [[ "$DB_ENGINE" == "mariadb" ]]; then
        package_available mariadb-server || die "mariadb-server package unavailable."
        DB_PACKAGE="mariadb-server"
        DB_SERVICE="mariadb"
      else
        if package_available mysql-server; then
          DB_PACKAGE="mysql-server"
          DB_SERVICE="mysql"
        elif package_available default-mysql-server; then
          DB_PACKAGE="default-mysql-server"
          DB_SERVICE="mariadb"
        elif package_available mariadb-server; then
          DB_PACKAGE="mariadb-server"
          DB_SERVICE="mariadb"
        else
          die "No MySQL-compatible package available."
        fi
      fi
      ;;
    rpm)
      if [[ "$DB_ENGINE" == "mysql" ]]; then
        package_available mysql-server || die "mysql-server package unavailable."
        DB_PACKAGE="mysql-server"
        DB_SERVICE="mysqld"
      elif [[ "$DB_ENGINE" == "mariadb" ]]; then
        package_available mariadb-server || die "mariadb-server package unavailable."
        DB_PACKAGE="mariadb-server"
        DB_SERVICE="mariadb"
      else
        if package_available mysql-server; then
          DB_PACKAGE="mysql-server"
          DB_SERVICE="mysqld"
        elif package_available mariadb-server; then
          DB_PACKAGE="mariadb-server"
          DB_SERVICE="mariadb"
        else
          die "No MySQL-compatible package available."
        fi
      fi
      ;;
    *)
      die "Unknown OS family: $OS_FAMILY"
      ;;
  esac
}

write_nginx_php_snippet() {
  local php_version="$1"
  local snippet_path="/etc/nginx/snippets/php${php_version}-fpm.conf"
  local content="$2"
  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] write ${snippet_path}"
    return 0
  fi
  printf "%s\n" "$content" >"$snippet_path"
}

install_main_stack() {
  log "Installing Nginx + database (${DB_PACKAGE})"
  install_packages nginx "$DB_PACKAGE"
  run_cmd mkdir -p /etc/nginx/snippets

  local v
  for v in "${PHP_VERSIONS[@]}"; do
    if [[ "$OS_FAMILY" == "debian" ]]; then
      install_packages \
        "php${v}" "php${v}-fpm" "php${v}-cli" "php${v}-common" "php${v}-mysql" "php${v}-curl" \
        "php${v}-mbstring" "php${v}-xml" "php${v}-zip" "php${v}-bcmath" "php${v}-gd" "php${v}-intl" "php${v}-opcache"

      write_nginx_php_snippet "$v" "location ~ \\.php$ {
    include snippets/fastcgi-php.conf;
    fastcgi_pass unix:/run/php/php${v}-fpm.sock;
}"
      enable_service "php${v}-fpm"
    else
      local nodot="${v/./}"
      install_packages \
        "php${nodot}-php-fpm" "php${nodot}-php-cli" "php${nodot}-php-common" "php${nodot}-php-mysqlnd" \
        "php${nodot}-php-curl" "php${nodot}-php-mbstring" "php${nodot}-php-xml" "php${nodot}-php-zip" \
        "php${nodot}-php-bcmath" "php${nodot}-php-gd" "php${nodot}-php-intl" "php${nodot}-php-opcache"

      write_nginx_php_snippet "$v" "location ~ \\.php$ {
    include fastcgi_params;
    fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
    fastcgi_pass unix:/var/opt/remi/php${nodot}/run/php-fpm/www.sock;
}"
      enable_service "php${nodot}-php-fpm"
    fi
  done

  enable_service nginx
  enable_service "$DB_SERVICE"
}

install_extras() {
  [[ "$INSTALL_EXTRAS" == "yes" ]] || return 0
  log "Installing optional extras"

  if [[ "$OS_FAMILY" == "debian" ]]; then
    install_packages certbot python3-certbot-nginx fail2ban redis-server supervisor unzip git htop
    enable_service fail2ban || true
    enable_service redis-server || true
    enable_service supervisor || true
  else
    install_packages certbot fail2ban redis supervisor unzip git htop
    if package_available python3-certbot-nginx; then
      install_packages python3-certbot-nginx
    elif package_available certbot-nginx; then
      install_packages certbot-nginx
    else
      warn "Certbot Nginx plugin not found; install manually if needed."
    fi
    enable_service fail2ban || true
    enable_service redis || true
    enable_service supervisord || true
  fi
}

resolve_php_for_composer() {
  if command -v php >/dev/null 2>&1; then
    echo "php"
    return 0
  fi
  local v
  for v in "${PHP_VERSIONS[@]}"; do
    if [[ "$OS_FAMILY" == "debian" ]]; then
      [[ -x "/usr/bin/php${v}" ]] && { echo "/usr/bin/php${v}"; return 0; }
    else
      local nodot="${v/./}"
      [[ -x "/opt/remi/php${nodot}/root/usr/bin/php" ]] && { echo "/opt/remi/php${nodot}/root/usr/bin/php"; return 0; }
    fi
  done
  return 1
}

install_composer() {
  [[ "$INSTALL_COMPOSER" == "yes" ]] || return 0
  log "Installing Composer"

  local php_bin
  php_bin="$(resolve_php_for_composer)" || die "No PHP binary found for Composer."

  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] install Composer via ${php_bin}"
    return 0
  fi

  if [[ "$php_bin" != "php" ]] && [[ ! -x /usr/local/bin/php ]]; then
    ln -sf "$php_bin" /usr/local/bin/php
  fi

  local installer_file expected_sig actual_sig
  installer_file="$(mktemp)"

  curl -fsSL https://getcomposer.org/installer -o "$installer_file"
  expected_sig="$(curl -fsSL https://composer.github.io/installer.sig)"
  actual_sig="$("$php_bin" -r "echo hash_file('sha384', '$installer_file');")"
  [[ "$expected_sig" == "$actual_sig" ]] || die "Composer installer signature mismatch."

  "$php_bin" "$installer_file" --install-dir=/usr/local/bin --filename=composer
  rm -f "$installer_file"
}

detect_db_client() {
  if command -v mysql >/dev/null 2>&1; then
    echo "mysql"
    return 0
  fi
  if command -v mariadb >/dev/null 2>&1; then
    echo "mariadb"
    return 0
  fi
  die "MySQL/MariaDB client not found."
}

wait_for_db() {
  [[ "$DRY_RUN" == "yes" ]] && return 0
  local client
  client="$(detect_db_client)"
  local i
  for i in $(seq 1 30); do
    if [[ -n "$DB_ADMIN_PASSWORD" ]]; then
      if "$client" -u root "-p${DB_ADMIN_PASSWORD}" -e "SELECT 1;" >/dev/null 2>&1; then
        return 0
      fi
    else
      if "$client" -u root -e "SELECT 1;" >/dev/null 2>&1; then
        return 0
      fi
    fi
    sleep 1
  done
  warn "DB service belum siap atau butuh kredensial admin."
}

prompt_db_credentials_if_needed() {
  [[ "$PROMPT_DB" == "yes" ]] || return 0
  is_tty || return 0

  if [[ -z "$DB_ROOT_NEW_PASSWORD" ]]; then
    if ask_yes_no "Set/update password root database?" "no"; then
      DB_ROOT_NEW_PASSWORD="$(prompt_secret_twice "Password root DB baru")"
    fi
  fi

  local need_app_prompt="no"
  if [[ -n "$DB_APP_NAME" || -n "$DB_APP_USER" || -n "$DB_APP_PASSWORD" ]]; then
    need_app_prompt="yes"
  elif ask_yes_no "Buat database + user aplikasi sekarang?" "no"; then
    need_app_prompt="yes"
  fi

  if [[ "$need_app_prompt" == "yes" ]]; then
    if [[ -z "$DB_APP_NAME" ]]; then
      read -r -p "Nama database aplikasi: " DB_APP_NAME
    fi
    if [[ -z "$DB_APP_USER" ]]; then
      read -r -p "Username database aplikasi: " DB_APP_USER
    fi
    if [[ -z "$DB_APP_PASSWORD" ]]; then
      DB_APP_PASSWORD="$(prompt_secret_twice "Password database aplikasi")"
    fi

    validate_name_pattern "$DB_APP_NAME" "db-app-name"
    validate_name_pattern "$DB_APP_USER" "db-app-user"
  fi

  if [[ -n "$DB_ROOT_NEW_PASSWORD" && -z "$DB_ADMIN_PASSWORD" ]]; then
    if ask_yes_no "Pakai password root lama untuk autentikasi SQL?" "no"; then
      DB_ADMIN_PASSWORD="$(prompt_secret_once "Password root lama (jika ada)")"
    fi
  fi
}

sql_escape_literal() {
  printf "%s" "$1" | sed "s/'/''/g"
}

mysql_exec_sql() {
  local sql="$1"
  local step="$2"
  local client
  client="$(detect_db_client)"

  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] SQL step: ${step}"
    return 0
  fi

  local cmd=("$client" "-u" "root" "-e" "$sql")
  if [[ -n "$DB_ADMIN_PASSWORD" ]]; then
    cmd=("$client" "-u" "root" "-p${DB_ADMIN_PASSWORD}" "-e" "$sql")
  fi

  if "${cmd[@]}" >/dev/null 2>&1; then
    log "SQL OK: ${step}"
    return 0
  fi

  if [[ "$PROMPT_DB" == "yes" ]] && is_tty; then
    warn "SQL gagal: ${step}. Coba input password admin DB."
    DB_ADMIN_PASSWORD="$(prompt_secret_once "Password admin/root DB saat ini")"
    cmd=("$client" "-u" "root" "-p${DB_ADMIN_PASSWORD}" "-e" "$sql")
    "${cmd[@]}" >/dev/null 2>&1 || die "SQL failed: ${step}"
    log "SQL OK after retry: ${step}"
    return 0
  fi

  die "SQL failed: ${step}"
}

configure_database() {
  if [[ -z "$DB_ROOT_NEW_PASSWORD" && -z "$DB_APP_NAME" && -z "$DB_APP_USER" && -z "$DB_APP_PASSWORD" ]]; then
    log "DB credential setup skipped."
    return 0
  fi

  wait_for_db
  log "Configuring DB credentials"

  if [[ -n "$DB_ROOT_NEW_PASSWORD" ]]; then
    local escaped_root
    escaped_root="$(sql_escape_literal "$DB_ROOT_NEW_PASSWORD")"
    mysql_exec_sql "ALTER USER 'root'@'localhost' IDENTIFIED BY '${escaped_root}'; FLUSH PRIVILEGES;" "set root password"
    DB_ADMIN_PASSWORD="$DB_ROOT_NEW_PASSWORD"
  fi

  if [[ -n "$DB_APP_NAME" || -n "$DB_APP_USER" || -n "$DB_APP_PASSWORD" ]]; then
    [[ -n "$DB_APP_NAME" && -n "$DB_APP_USER" && -n "$DB_APP_PASSWORD" ]] \
      || die "DB app credential belum lengkap."
    validate_name_pattern "$DB_APP_NAME" "db-app-name"
    validate_name_pattern "$DB_APP_USER" "db-app-user"

    local escaped_app_pass
    escaped_app_pass="$(sql_escape_literal "$DB_APP_PASSWORD")"

    mysql_exec_sql "CREATE DATABASE IF NOT EXISTS \`${DB_APP_NAME}\`;" "create database ${DB_APP_NAME}"
    mysql_exec_sql "CREATE USER IF NOT EXISTS '${DB_APP_USER}'@'localhost' IDENTIFIED BY '${escaped_app_pass}';" "create user ${DB_APP_USER}"
    mysql_exec_sql "GRANT ALL PRIVILEGES ON \`${DB_APP_NAME}\`.* TO '${DB_APP_USER}'@'localhost'; FLUSH PRIVILEGES;" "grant privileges ${DB_APP_USER} -> ${DB_APP_NAME}"
  fi
}

detect_ssh_service() {
  if systemctl list-unit-files | grep -q '^sshd\.service'; then
    echo "sshd"
  else
    echo "ssh"
  fi
}

set_sshd_option() {
  local key="$1"
  local value="$2"
  local file="/etc/ssh/sshd_config"

  if [[ "$DRY_RUN" == "yes" ]]; then
    log "[DRY-RUN] set ${key} ${value} in ${file}"
    return 0
  fi

  if grep -Eq "^[#[:space:]]*${key}[[:space:]]+" "$file"; then
    sed -Ei "s|^[#[:space:]]*${key}[[:space:]].*|${key} ${value}|g" "$file"
  else
    printf "\n%s %s\n" "$key" "$value" >>"$file"
  fi
}

apply_hardening() {
  [[ "$ENABLE_HARDENING" == "yes" ]] || return 0
  log "Applying firewall hardening"

  if [[ "$OS_FAMILY" == "debian" ]]; then
    install_packages ufw
    run_cmd ufw allow OpenSSH
    run_cmd ufw allow 80/tcp
    run_cmd ufw allow 443/tcp
    run_cmd ufw --force enable
  else
    install_packages firewalld
    enable_service firewalld
    run_cmd firewall-cmd --permanent --add-service=ssh
    run_cmd firewall-cmd --permanent --add-service=http
    run_cmd firewall-cmd --permanent --add-service=https
    run_cmd firewall-cmd --reload
  fi

  if [[ "$ENABLE_SSH_HARDENING" == "yes" ]]; then
    log "Applying SSH hardening (disable password auth)"
    if [[ "$PROMPT_DB" == "yes" ]] && is_tty; then
      ask_yes_no "Lanjutkan SSH hardening? (pastikan SSH key sudah siap)" "no" \
        || die "SSH hardening dibatalkan untuk mencegah lockout."
    fi

    if [[ "$DRY_RUN" == "no" ]]; then
      run_cmd cp /etc/ssh/sshd_config "/etc/ssh/sshd_config.bak.$(date +%Y%m%d%H%M%S)"
    else
      log "[DRY-RUN] backup /etc/ssh/sshd_config"
    fi

    set_sshd_option "PasswordAuthentication" "no"
    set_sshd_option "PubkeyAuthentication" "yes"
    set_sshd_option "PermitRootLogin" "prohibit-password"

    run_cmd systemctl restart "$(detect_ssh_service)"
  fi
}

print_summary() {
  log "Installation complete"
  nginx -v 2>&1 || true
  if command -v mysql >/dev/null 2>&1; then
    mysql --version || true
  fi
  if command -v mariadb >/dev/null 2>&1; then
    mariadb --version || true
  fi
  if command -v composer >/dev/null 2>&1; then
    composer --version || true
  fi

  echo
  echo "Nginx PHP snippets created:"
  local v
  for v in "${PHP_VERSIONS[@]}"; do
    echo "  - /etc/nginx/snippets/php${v}-fpm.conf"
  done
  echo
  if [[ "$DRY_RUN" == "no" ]]; then
    echo "Log file: ${LOG_FILE}"
  fi
  echo "Use one snippet in server block, example:"
  echo "  include snippets/php8.4-fpm.conf;"
  echo "Reload Nginx:"
  echo "  nginx -t && systemctl reload nginx"
}

main() {
  require_root
  parse_args "$@"
  validate_inputs
  setup_logging
  detect_os

  log "Detected OS: id=${OS_ID}, version=${OS_VERSION_ID}, family=${OS_FAMILY}, pkg=${PKG_MGR}"
  refresh_cache

  if [[ "$OS_FAMILY" == "debian" ]]; then
    setup_php_repo_debian
  else
    setup_php_repo_rpm
  fi

  select_database_package
  install_main_stack
  install_extras
  prompt_db_credentials_if_needed
  configure_database
  install_composer
  apply_hardening
  print_summary
}

main "$@"
