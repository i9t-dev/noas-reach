#!/usr/bin/env bash
# In-VM provisioner: Apache+PHP+MariaDB+WP+Civi.
# Runs in VM via colima ssh. Env vars expected:
# CIVICRM_VERSION, WP_ADMIN_*

set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# -- Configuration --
# CiviCRM version passed from host script
CIVICRM_VERSION="${CIVICRM_VERSION:-6.21.1}"
WP_ADMIN_USER="${WP_ADMIN_USER:-admin}"     # from host script env
WP_ADMIN_PASS="${WP_ADMIN_PASS:-admin}"     # from host script env
WP_ADMIN_EMAIL="${WP_ADMIN_EMAIL:-admin@example.org}"
WP_PATH="/var/www/html/wordpress"           # WordPress install path
DB_NAME="wordpress"                         # MariaDB database name
DB_USER="wp"                                # MariaDB user
DB_PASS="wp"                                # MariaDB password
CLI_TOOLS_VERSION="v2026.03.20.1773986462"  # same as ddev setup script
# First IP of the VM, used for WP/CiviCRM URLs
# Prefer the vzNAT (col0/lima*) address; fall back to the first IPv4
VM_IP="$(ip -4 -o addr show 2>/dev/null | awk '$2 ~ /^(col|lima)/ {print $4}' | cut -d/ -f1 | head -1)"
[ -z "$VM_IP" ] && VM_IP="$(hostname -I | awk '{print $1}')"
SITE_URL="${SITE_URL:-http://localhost:8080}"

log() {
  # Prefix every log line for greppable output
  echo "[provision] $*"
}

# -- System packages --
# Refresh apt index before installing packages
log "updating apt package index"
apt-get update -y

log "installing web/db stack and PHP extensions"
apt-get install -y \
  apache2 mariadb-server mariadb-client \
  php8.3 php8.3-cli php8.3-fpm \
  php8.3-mysql php8.3-gd php8.3-curl php8.3-mbstring \
  php8.3-xml php8.3-zip php8.3-intl php8.3-bcmath \
  php8.3-soap php8.3-fileinfo \
  unzip curl composer ca-certificates

log "installing wp-cli phar"
curl -fsSL https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar -o /usr/local/bin/wp
chmod +x /usr/local/bin/wp

# -- PHP configuration --
# Loop over FPM and CLI ini files to patch limits
for ini in /etc/php/8.3/fpm/php.ini /etc/php/8.3/cli/php.ini; do
  # Raise CiviCRM-required PHP limits in FPM and CLI ini
  sed -i \
    -e 's/^memory_limit = .*/memory_limit = 512M/' \
    -e 's/^max_execution_time = .*/max_execution_time = 300/' \
    -e 's/^max_input_time = .*/max_input_time = 120/' \
    -e 's/^post_max_size = .*/post_max_size = 64M/' \
    -e 's/^upload_max_filesize = .*/upload_max_filesize = 64M/' \
    "$ini"
done

# -- Services --
# Enable services at boot and start them now
log "enabling apache php-fpm proxy and starting services"
a2enmod proxy_fcgi setenvif rewrite
a2enconf php8.3-fpm
systemctl enable --now apache2 mariadb php8.3-fpm
systemctl restart apache2

# -- Apache vhost --
# Serve on 8080 so the guest URL http://localhost:8080 (SITE_URL) is the same
# URL the host reaches through the tunnel (host :8080 -> VM :8080); WordPress
# loopback/REST self-calls to localhost:8080 then work inside the VM too
sed -i 's/^Listen 80$/Listen 8080/' /etc/apache2/ports.conf
cat > /etc/apache2/sites-available/wordpress.conf <<EOF
<VirtualHost *:8080>
  ServerName ${VM_IP}
  DocumentRoot ${WP_PATH}
  <Directory ${WP_PATH}>
    AllowOverride All
    Require all granted
  </Directory>
</VirtualHost>
EOF
# Disable default site, enable wordpress vhost, reload
a2dissite 000-default >/dev/null
a2ensite wordpress >/dev/null
systemctl reload apache2

# -- MariaDB --
log "configuring MariaDB bind address and sql_mode"
cat > /etc/mysql/mariadb.conf.d/99-civicrm.cnf <<'EOF'
[mysqld]
bind-address = 0.0.0.0
thread_stack = 256K
sql_mode = "STRICT_TRANS_TABLES,ERROR_FOR_DIVISION_BY_ZERO,NO_AUTO_CREATE_USER,NO_ENGINE_SUBSTITUTION"
EOF
# Restart mariadb so the new config takes effect
systemctl restart mariadb

log "loading timezone data into MariaDB"
mysql_tzinfo_to_sql /usr/share/zoneinfo | mysql -u root mysql

log "creating wordpress database and user"
mysql -u root <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASS}';
GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,DROP,INDEX,ALTER,CREATE TEMPORARY TABLES,LOCK TABLES,TRIGGER,CREATE ROUTINE,ALTER ROUTINE,REFERENCES,CREATE VIEW,SHOW VIEW ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,DROP,INDEX,ALTER,CREATE TEMPORARY TABLES,LOCK TABLES,TRIGGER,CREATE ROUTINE,ALTER ROUTINE,REFERENCES,CREATE VIEW,SHOW VIEW ON \`${DB_NAME}\`.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL

# -- WordPress --
mkdir -p "$WP_PATH"
# Download WP core only if not already present (idempotent)
if [ ! -f "${WP_PATH}/wp-includes/version.php" ]; then
  log "downloading WordPress"
  wp core download --path="$WP_PATH" --allow-root
fi
# Create wp-config only if missing (idempotent)
if [ ! -f "${WP_PATH}/wp-config.php" ]; then
  log "creating wp-config.php"
  wp config create --path="$WP_PATH" --allow-root \
    --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASS" --dbhost="localhost"
fi
# Install WP core only if not already installed (idempotent)
if ! wp core is-installed --path="$WP_PATH" --allow-root 2>/dev/null; then
  log "installing WordPress core"
  wp core install --path="$WP_PATH" --allow-root \
    --url="${SITE_URL}" \
    --title="CiviCRM Sandbox" \
    --admin_user="$WP_ADMIN_USER" \
    --admin_password="$WP_ADMIN_PASS" \
    --admin_email="$WP_ADMIN_EMAIL"
fi

# -- CiviCRM --
# Fetch the official CiviCRM wordpress plugin distribution
log "downloading CiviCRM ${CIVICRM_VERSION} wordpress distribution"
curl -fsSL "https://download.civicrm.org/civicrm-${CIVICRM_VERSION}-wordpress.zip" -o /tmp/civicrm-wordpress.zip

log "extracting CiviCRM into wp-content/plugins"
unzip -q -o -d "${WP_PATH}/wp-content/plugins/" /tmp/civicrm-wordpress.zip </dev/null

log "downloading cv.phar directly"
curl -fsSL "https://download.civicrm.org/cv/cv.phar" -o /usr/local/bin/cv
chmod +x /usr/local/bin/cv

log "activating civicrm plugin"
wp plugin activate civicrm --path="$WP_PATH" --allow-root

log "running CiviCRM installer via cv core:install"
cd "$WP_PATH"
cv core:install \
  --url="${SITE_URL}" \
  --db="mysql://${DB_USER}:${DB_PASS}@localhost/${DB_NAME}" \
  -f \
  -m loadGenerated=1 \
  -m "extras.adminUser=${WP_ADMIN_USER}" \
  -m "extras.adminPass=${WP_ADMIN_PASS}" \
  -m "extras.adminEmail=${WP_ADMIN_EMAIL}"

log "fixing ownership for www-data writes"
chown -R www-data:www-data "${WP_PATH}/wp-content/uploads"

log "verifying civicrm.settings.php exists"
test -f "${WP_PATH}/wp-content/uploads/civicrm/civicrm.settings.php"

# Mark provisioning done so the host script can skip next run
# (single command, marker for idempotency)
touch /tmp/.civicrm-sandbox-provisioned
log "provisioning finished successfully"
