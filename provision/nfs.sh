#!/usr/bin/env bash
# =====================================================================
# nfs.sh - Servidor NFS (comparte WordPress con los web) y PHP-FPM
# (ejecuta el PHP que le envían los web por FastCGI en el puerto 9000).
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }

log "Instalando NFS, PHP-FPM y extensiones de WordPress"
apt-get update -qq
apt-get install -y -qq nfs-kernel-server \
  php-fpm php-cli php-mysql php-curl php-gd php-intl php-mbstring \
  php-soap php-xml php-zip php-imagick php-bcmath \
  mariadb-client curl unzip >/dev/null
PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

# ---------------------------------------------------------------------
# 1. NFS: exporta la carpeta de WordPress solo a la red frontal
# ---------------------------------------------------------------------
log "Exportando $WP_PATH por NFS"
mkdir -p "$WP_PATH"
chown www-data:www-data "$WP_PATH"
mkdir -p /etc/exports.d
echo "$WP_PATH $RED_FRONTAL(rw,sync,no_subtree_check)" > /etc/exports.d/wordpress.exports
systemctl enable nfs-server >/dev/null
systemctl restart nfs-server
exportfs -ra

# ---------------------------------------------------------------------
# 2. PHP-FPM: escucha por TCP en la red frontal y solo acepta a los web
# ---------------------------------------------------------------------
log "Configurando PHP-FPM $PHP_VER en $IP_NFS:9000"
# Permite escuchar en la IP aunque la red privada tarde en subir al arrancar
echo "net.ipv4.ip_nonlocal_bind = 1" > /etc/sysctl.d/99-nonlocal-bind.conf
sysctl -q -p /etc/sysctl.d/99-nonlocal-bind.conf
POOL=/etc/php/$PHP_VER/fpm/pool.d/www.conf
sed -i "s|^listen = .*|listen = $IP_NFS:9000|" "$POOL"
sed -i "s|^;\?listen.allowed_clients = .*|listen.allowed_clients = $IP_WEB1,$IP_WEB2|" "$POOL"
cat > "/etc/php/$PHP_VER/fpm/conf.d/99-wordpress.ini" <<INI
; Ajustes para WordPress (creado por nfs.sh)
upload_max_filesize = ${UPLOAD_MAX}
post_max_size       = ${UPLOAD_MAX}
memory_limit        = 256M
max_execution_time  = 300
expose_php          = Off
INI
php-fpm"$PHP_VER" -t
systemctl enable "php$PHP_VER-fpm" >/dev/null
systemctl restart "php$PHP_VER-fpm"
log "NFS y PHP-FPM listos"
