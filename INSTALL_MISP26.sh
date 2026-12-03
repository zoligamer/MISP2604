#!/usr/bin/env bash
#
# MISP 2.5 installation for Ubuntu 26.04 LTS
#
# Usage:
#   sudo bash INSTALL_MISP26.sh
#
# Log:
#   /var/log/misp_install.log
#
# Credentials:
#   /root/misp_settings.txt

set -Eeuo pipefail
umask 022

export DEBIAN_FRONTEND=noninteractive

LOGFILE=/var/log/misp_install.log
MISP_BRANCH=2.5
APACHE_USER=www-data

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

: "${MISP_PATH:=/var/www/MISP}"
: "${MISP_DOMAIN:=misp.local}"
: "${MISP_BASEURL:=https://${MISP_DOMAIN}}"
: "${PASSWORD:=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)}"

: "${DBNAME:=misp}"
: "${DBUSER_MISP:=misp}"
: "${DBPASSWORD_MISP:=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)}"

: "${GPG_EMAIL_ADDRESS:=admin@admin.test}"
: "${GPG_PASSPHRASE:=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)}"

: "${PATH_TO_SSL_CERT:=}"
: "${PATH_TO_SSL_KEY:=}"

: "${PHP_MEMORY_LIMIT:=2048M}"
: "${PHP_UPLOAD_LIMIT:=50M}"

# ------------------------------------------------------------
# Preliminary checks
# ------------------------------------------------------------

if [[ $EUID -ne 0 ]]; then
    exec sudo -E bash "$0" "$@"
fi

install -m 0600 /dev/null "$LOGFILE"
exec > >(tee -a "$LOGFILE") 2>&1

trap 'echo "[ERROR] Failed at line $LINENO. See $LOGFILE"' ERR

status() { echo -e "\n[STATUS] $*"; }
ok()     { echo "[OK] $*"; }
warn()   { echo "[WARNING] $*"; }
die()    { echo "[ERROR] $*"; exit 1; }

source /etc/os-release

[[ "$ID" == "ubuntu" ]] || die "Ubuntu is required."
[[ "$VERSION_ID" == "26.04" ]] || die "Ubuntu 26.04 is required. Detected: $VERSION_ID"
command -v apt-get >/dev/null || die "APT is required."

[[ "$DBNAME" =~ ^[a-zA-Z0-9_]+$ ]] || die "Invalid database name."
[[ "$DBUSER_MISP" =~ ^[a-zA-Z0-9_]+$ ]] || die "Invalid database username."
[[ "$MISP_DOMAIN" =~ ^[a-zA-Z0-9.-]+$ ]] || die "Invalid domain name."

if [[ -e "$MISP_PATH" ]]; then
    die "$MISP_PATH already exists. This installer supports fresh installations only."
fi

status "Starting MISP 2.5 installation on Ubuntu 26.04"

# ------------------------------------------------------------
# Update Ubuntu
# ------------------------------------------------------------

status "Updating APT"

apt-get update
apt-get -y \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    upgrade

# ------------------------------------------------------------
# Base dependencies
# ------------------------------------------------------------

status "Installing system dependencies"

apt-get install -y \
    apache2 \
    mariadb-server \
    mariadb-client \
    redis-server \
    supervisor \
    git \
    curl \
    wget \
    sudo \
    zip \
    unzip \
    rsync \
    gcc \
    make \
    autoconf \
    pkg-config \
    binutils \
    openssl \
    gnupg \
    jq \
    python3 \
    python3-dev \
    python3-venv \
    python3-pip \
    libfuzzy-dev \
    libssl-dev \
    libffi-dev \
    libxml2-dev \
    libxslt1-dev \
    zlib1g-dev

# ------------------------------------------------------------
# PHP
# ------------------------------------------------------------

status "Installing Ubuntu native PHP packages"

PHP_PACKAGES=(
    php
    php-cli
    php-dev
    php-pear
    php-common
    php-mysql
    php-xml
    php-curl
    php-mbstring
    php-zip
    php-intl
    php-bcmath
    php-gd
    php-readline
    php-redis
    php-gnupg
    php-apcu
    libapache2-mod-php
)

# php-opcache is built into newer PHP releases; install only if packaged separately
if apt-cache show php-opcache >/dev/null 2>&1; then
    PHP_PACKAGES+=(php-opcache)
fi

apt-get install -y "${PHP_PACKAGES[@]}"

PHP_VERSION=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
[[ -n "$PHP_VERSION" ]] || die "Unable to detect PHP version."

PHP_ETC="/etc/php/$PHP_VERSION"
PHP_INI="$PHP_ETC/apache2/php.ini"
[[ -f "$PHP_INI" ]] || die "PHP Apache configuration not found at $PHP_INI."

ok "Detected PHP $PHP_VERSION"

# ------------------------------------------------------------
# PHP configuration
# ------------------------------------------------------------

status "Configuring PHP"

for INI in "$PHP_ETC/apache2/php.ini" "$PHP_ETC/cli/php.ini"; do
    [[ -f "$INI" ]] || continue

    sed -i \
        -e "s|^upload_max_filesize.*|upload_max_filesize = ${PHP_UPLOAD_LIMIT}|" \
        -e "s|^post_max_size.*|post_max_size = ${PHP_UPLOAD_LIMIT}|" \
        -e "s|^max_execution_time.*|max_execution_time = 300|" \
        -e "s|^max_input_time.*|max_input_time = 300|" \
        -e "s|^memory_limit.*|memory_limit = ${PHP_MEMORY_LIMIT}|" \
        "$INI"
done

a2enmod rewrite ssl headers

# ------------------------------------------------------------
# MariaDB
# ------------------------------------------------------------

status "Configuring MariaDB"

systemctl enable --now mariadb

MEMORY_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
BUFFER_MB=$(( MEMORY_MB / 2 ))
(( BUFFER_MB > 2048 )) && BUFFER_MB=2048
(( BUFFER_MB < 128 )) && BUFFER_MB=128

cat > /etc/mysql/mariadb.conf.d/z-misp.cnf <<EOF
[mariadb]
innodb_buffer_pool_size = ${BUFFER_MB}M
innodb_io_capacity = 1000
innodb_read_io_threads = 16
EOF
chmod 644 /etc/mysql/mariadb.conf.d/z-misp.cnf

systemctl restart mariadb

# ------------------------------------------------------------
# Redis
# ------------------------------------------------------------

status "Configuring Redis"

systemctl enable --now redis-server
redis-cli ping | grep -q PONG || die "Redis is not responding."

# ------------------------------------------------------------
# Composer
# ------------------------------------------------------------

status "Installing Composer"

curl -fsSL https://getcomposer.org/installer -o /tmp/composer-setup.php
COMPOSER_HASH=$(curl -fsSL https://composer.github.io/installer.sig)

php -r '
$hash = hash_file("SHA384", "/tmp/composer-setup.php");
if ($hash !== trim($argv[1])) {
    fwrite(STDERR, "Composer signature verification failed\n");
    exit(1);
}
' "$COMPOSER_HASH"

php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
rm -f /tmp/composer-setup.php

# ------------------------------------------------------------
# Clone MISP
# ------------------------------------------------------------

status "Cloning MISP 2.5"

install -d -o "$APACHE_USER" -g "$APACHE_USER" "$(dirname "$MISP_PATH")"

git clone \
    --depth 1 \
    --branch "$MISP_BRANCH" \
    --single-branch \
    https://github.com/MISP/MISP.git \
    "$MISP_PATH"

cd "$MISP_PATH"
git submodule update --init --recursive --depth 1
git config --global --add safe.directory "$MISP_PATH"

chown -R "$APACHE_USER:$APACHE_USER" "$MISP_PATH"

# ------------------------------------------------------------
# Composer dependencies
# ------------------------------------------------------------

status "Installing Composer dependencies"

cd "$MISP_PATH/app"
sudo -H -u "$APACHE_USER" composer install \
    --no-dev \
    --no-interaction \
    --prefer-dist

# ------------------------------------------------------------
# Database
# ------------------------------------------------------------

status "Creating MISP database"

mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DBNAME}\`
    DEFAULT CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS '${DBUSER_MISP}'@'localhost'
    IDENTIFIED BY '${DBPASSWORD_MISP}';

ALTER USER '${DBUSER_MISP}'@'localhost'
    IDENTIFIED BY '${DBPASSWORD_MISP}';

GRANT ALL PRIVILEGES ON \`${DBNAME}\`.*
    TO '${DBUSER_MISP}'@'localhost';

FLUSH PRIVILEGES;
SQL

TABLE_COUNT=$(mariadb -Nse \
    "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${DBNAME}'")

if [[ "$TABLE_COUNT" -eq 0 ]]; then
    mariadb "$DBNAME" < "$MISP_PATH/INSTALL/MYSQL.sql"
fi

# ------------------------------------------------------------
# MISP configuration files
# ------------------------------------------------------------

status "Configuring MISP application files"

cd "$MISP_PATH/app/Config"

for FILE in bootstrap database core config; do
    if [[ -f "${FILE}.default.php" && ! -f "${FILE}.php" ]]; then
        cp -a "${FILE}.default.php" "${FILE}.php"
    fi
done

# Populate database.php safely with pipe delimiters
sed -i "s|'login' => 'db login'|'login' => '${DBUSER_MISP}'|" database.php
sed -i "s|'password' => 'db password'|'password' => '${DBPASSWORD_MISP}'|" database.php
sed -i "s|'database' => 'misp'|'database' => '${DBNAME}'|" database.php

if grep -q "'db login'\|'db password'" database.php; then
    die "Failed to inject database credentials into $MISP_PATH/app/Config/database.php"
fi

# Generate a unique CakePHP Security.salt
CAKE_SALT=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32)
sed -i "s|'Security.salt', '[^']*'|'Security.salt', '${CAKE_SALT}'|" core.php

chown "$APACHE_USER:$APACHE_USER" bootstrap.php database.php core.php config.php
chmod 640 database.php core.php config.php

# ------------------------------------------------------------
# Python virtual environment
# ------------------------------------------------------------

status "Creating Python virtual environment"

cd "$MISP_PATH"
sudo -H -u "$APACHE_USER" python3 -m venv "$MISP_PATH/venv"
sudo -H -u "$APACHE_USER" "$MISP_PATH/venv/bin/pip" install --upgrade pip setuptools wheel
sudo -H -u "$APACHE_USER" "$MISP_PATH/venv/bin/pip" install -r "$MISP_PATH/requirements.txt"

# ------------------------------------------------------------
# GPG
# ------------------------------------------------------------

status "Configuring GPG"

install -d -o "$APACHE_USER" -g "$APACHE_USER" -m 0700 "$MISP_PATH/.gnupg"

sudo -H -u "$APACHE_USER" gpg \
    --homedir "$MISP_PATH/.gnupg" \
    --batch \
    --pinentry-mode loopback \
    --passphrase "$GPG_PASSPHRASE" \
    --quick-generate-key \
    "$GPG_EMAIL_ADDRESS" ed25519 sign never

sudo -H -u "$APACHE_USER" gpg \
    --homedir "$MISP_PATH/.gnupg" \
    --export --armor "$GPG_EMAIL_ADDRESS" \
    > "$MISP_PATH/app/webroot/gpg.asc"

chown "$APACHE_USER:$APACHE_USER" "$MISP_PATH/app/webroot/gpg.asc"
chmod 644 "$MISP_PATH/app/webroot/gpg.asc"

# ------------------------------------------------------------
# Initialize MISP settings & Admin user
# ------------------------------------------------------------

status "Initializing MISP database settings and admin account"

CAKE="$MISP_PATH/app/Console/cake"
chmod +x "$CAKE"

sudo -H -u "$APACHE_USER" "$CAKE" userInit -q
sudo -H -u "$APACHE_USER" "$CAKE" Admin runUpdates || true
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "MISP.baseurl" "$MISP_BASEURL"
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "MISP.python_bin" "$MISP_PATH/venv/bin/python"
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "GnuPG.email" "$GPG_EMAIL_ADDRESS"
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "GnuPG.homedir" "$MISP_PATH/.gnupg"
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "GnuPG.password" "$GPG_PASSPHRASE"
sudo -H -u "$APACHE_USER" "$CAKE" Admin setSetting "MISP.live" true
sudo -H -u "$APACHE_USER" "$CAKE" Password "admin@admin.test" "$PASSWORD" || true

# ------------------------------------------------------------
# SSL
# ------------------------------------------------------------

status "Configuring SSL"

SSL_CERT_PATH=/etc/ssl/certs/misp.local.crt
SSL_KEY_PATH=/etc/ssl/private/misp.local.key

if [[ -n "$PATH_TO_SSL_CERT" && -n "$PATH_TO_SSL_KEY" ]]; then
    SSL_CERT_PATH="$PATH_TO_SSL_CERT"
    SSL_KEY_PATH="$PATH_TO_SSL_KEY"

    [[ -r "$SSL_CERT_PATH" ]] || die "SSL certificate unreadable."
    [[ -r "$SSL_KEY_PATH" ]] || die "SSL key unreadable."
else
    openssl req -newkey rsa:4096 \
        -days 365 \
        -nodes \
        -x509 \
        -subj "/CN=${MISP_DOMAIN}" \
        -keyout "$SSL_KEY_PATH" \
        -out "$SSL_CERT_PATH"

    chmod 644 "$SSL_CERT_PATH"
    chmod 600 "$SSL_KEY_PATH"
fi

# ------------------------------------------------------------
# Apache
# ------------------------------------------------------------

status "Configuring Apache"

cat > /etc/apache2/sites-available/misp-ssl.conf <<EOF
<VirtualHost *:80>
    ServerName ${MISP_DOMAIN}
    Redirect permanent / https://${MISP_DOMAIN}/
</VirtualHost>

<VirtualHost *:443>
    ServerName ${MISP_DOMAIN}

    DocumentRoot ${MISP_PATH}/app/webroot

    <Directory ${MISP_PATH}/app/webroot>
        Options -Indexes
        AllowOverride All
        Require all granted
    </Directory>

    SSLEngine on
    SSLCertificateFile ${SSL_CERT_PATH}
    SSLCertificateKeyFile ${SSL_KEY_PATH}

    Header always set X-Content-Type-Options nosniff
    Header always set X-Frame-Options DENY

    ErrorLog \${APACHE_LOG_DIR}/misp-ssl-error.log
    CustomLog \${APACHE_LOG_DIR}/misp-ssl-access.log combined
</VirtualHost>
EOF

a2dissite 000-default.conf || true
a2ensite misp-ssl.conf
apache2ctl configtest

# ------------------------------------------------------------
# Supervisor
# ------------------------------------------------------------

status "Configuring Supervisor"

install -d -o "$APACHE_USER" -g "$APACHE_USER" "$MISP_PATH/app/tmp/logs"

cat > /etc/supervisor/conf.d/misp-workers.conf <<EOF
[program:misp-default]
directory=${MISP_PATH}
command=${MISP_PATH}/app/Console/cake start_worker default
user=${APACHE_USER}
numprocs=2
process_name=%(program_name)s_%(process_num)02d
autostart=true
autorestart=true
stdout_logfile=${MISP_PATH}/app/tmp/logs/misp-workers.log
stderr_logfile=${MISP_PATH}/app/tmp/logs/misp-workers-errors.log

[program:misp-email]
directory=${MISP_PATH}
command=${MISP_PATH}/app/Console/cake start_worker email
user=${APACHE_USER}
numprocs=1
process_name=%(program_name)s_%(process_num)02d
autostart=true
autorestart=true
stdout_logfile=${MISP_PATH}/app/tmp/logs/misp-workers.log
stderr_logfile=${MISP_PATH}/app/tmp/logs/misp-workers-errors.log

[program:misp-cache]
directory=${MISP_PATH}
command=${MISP_PATH}/app/Console/cake start_worker cache
user=${APACHE_USER}
numprocs=2
process_name=%(program_name)s_%(process_num)02d
autostart=true
autorestart=true
stdout_logfile=${MISP_PATH}/app/tmp/logs/misp-workers.log
stderr_logfile=${MISP_PATH}/app/tmp/logs/misp-workers-errors.log
EOF

# ------------------------------------------------------------
# Final permissions & services
# ------------------------------------------------------------

status "Setting final permissions and starting services"

chown -R "$APACHE_USER:$APACHE_USER" "$MISP_PATH"
chmod -R g+ws "$MISP_PATH/app/tmp" "$MISP_PATH/app/files"
chmod 700 "$MISP_PATH/.gnupg"

systemctl enable apache2 mariadb redis-server supervisor

systemctl restart mariadb
systemctl restart redis-server
systemctl restart supervisor
systemctl restart apache2

supervisorctl reread
supervisorctl update

# ------------------------------------------------------------
# Save credentials
# ------------------------------------------------------------

cat > /root/misp_settings.txt <<EOF
MISP installation
Date: $(date)

URL: ${MISP_BASEURL}

Admin username: admin@admin.test
Admin password: ${PASSWORD}

Database:
Name: ${DBNAME}
User: ${DBUSER_MISP}
Password: ${DBPASSWORD_MISP}

PHP version: ${PHP_VERSION}

GPG email: ${GPG_EMAIL_ADDRESS}
GPG passphrase: ${GPG_PASSPHRASE}

Installation path: ${MISP_PATH}
EOF

chmod 600 /root/misp_settings.txt

# ------------------------------------------------------------
# Final checks
# ------------------------------------------------------------

status "Running final checks"

systemctl is-active --quiet apache2 || die "Apache is not running."
systemctl is-active --quiet mariadb || die "MariaDB is not running."
systemctl is-active --quiet redis-server || die "Redis is not running."
systemctl is-active --quiet supervisor || die "Supervisor is not running."

apache2ctl configtest

ok "Installation completed"

echo
echo "============================================"
echo " MISP 2.5 - Ubuntu 26.04"
echo "============================================"
echo " URL:      ${MISP_BASEURL}"
echo " Username: admin@admin.test"
echo " Password: ${PASSWORD}"
echo
echo " Credentials: /root/misp_settings.txt"
echo " Log:         ${LOGFILE}"
echo " PHP:         ${PHP_VERSION}"
echo "============================================"
