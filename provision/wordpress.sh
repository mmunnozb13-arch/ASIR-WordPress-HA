#!/usr/bin/env bash
# =====================================================================
# wordpress.sh - Instala WordPress con WP-CLI en la carpeta compartida.
# Se ejecuta en nfsMarcos. La base de datos es el clúster Galera,
# al que se llega a través de proxyBDMarcos.
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }

wp_() {
  runuser -u www-data -- env HOME=/tmp/wp-cli WP_CLI_CACHE_DIR=/tmp/wp-cli/cache \
    wp --path="$WP_PATH" "$@"
}

if ! command -v wp >/dev/null; then
  log "Instalando WP-CLI"
  curl -sSL -o /usr/local/bin/wp \
    https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x /usr/local/bin/wp
fi
mkdir -p /tmp/wp-cli/cache
chown -R www-data:www-data /tmp/wp-cli "$WP_PATH"

esperar 12 "la base de datos (proxyBD)" \
  mariadb -h "$IP_PROXYBD" -u "$DB_USER" -p"$DB_PASSWORD" -e "USE \`$DB_NAME\`"

if [ ! -f "$WP_PATH/wp-includes/version.php" ]; then
  log "Descargando WordPress"
  if ! wp_ core download --locale="$WP_LOCALE"; then
    log "No hay paquete $WP_LOCALE para la última versión: se descarga en inglés"
    wp_ core download
  fi
fi

if [ ! -f "$WP_PATH/wp-config.php" ]; then
  log "Creando wp-config.php"
  # HAProxy descifra el HTTPS y manda HTTP a los web con la cabecera
  # X-Forwarded-Proto: así WordPress sabe que el cliente usa HTTPS
  wp_ config create --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASSWORD" \
    --dbhost="$IP_PROXYBD" --locale="$WP_LOCALE" --skip-check --extra-php <<'PHP'
if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
PHP
  wp_ config set FORCE_SSL_ADMIN true --raw
  wp_ config set DISALLOW_FILE_EDIT true --raw
fi

if ! wp_ core is-installed 2>/dev/null; then
  log "Instalando WordPress en $WP_URL"
  wp_ core install --url="$WP_URL" --title="$WP_TITLE" \
    --admin_user="$WP_ADMIN_USER" --admin_password="$WP_ADMIN_PASSWORD" \
    --admin_email="$WP_ADMIN_EMAIL" --skip-email
fi

# Si la URL cambia (por ejemplo, otro puerto), se actualiza en la BD
URL_ACTUAL=$(wp_ option get home)
if [ "$URL_ACTUAL" != "$WP_URL" ]; then
  log "Cambiando la URL de $URL_ACTUAL a $WP_URL"
  wp_ search-replace "$URL_ACTUAL" "$WP_URL" --skip-columns=guid --quiet
fi

log "Ajustes, tema y plugins"
wp_ option update blogname "$WP_TITLE"
wp_ language core install "$WP_LOCALE" --activate || true
wp_ option update timezone_string "$WP_TIMEZONE"
wp_ rewrite structure '/%postname%/'
wp_ theme is-installed "$WP_THEME" || wp_ theme install "$WP_THEME"
wp_ theme activate "$WP_THEME"
# Si un plugin no se puede instalar (por ejemplo, porque pide una versión
# de PHP más nueva que la 8.2 de Debian 12) se avisa y se sigue
for plugin in $WP_PLUGINS; do
  if wp_ plugin is-installed "$plugin" || wp_ plugin install "$plugin"; then
    wp_ plugin activate "$plugin" || true
  else
    log "AVISO: no se ha podido instalar el plugin $plugin"
  fi
done


# El contenido de ejemplo de WordPress se crea en el idioma de la descarga
# (inglés si no había paquete en español): se borra y se traduce la categoría
log "Quitando el contenido de ejemplo"
for slug in hello-world sample-page; do
  for id in $(wp_ post list --post_type=any --post_status=any --name="$slug" --field=ID); do
    wp_ post delete "$id" --force
  done
done
wp_ term update category 1 --name="Sin categoría" --slug=sin-categoria || true

ADMIN_ID=$(wp_ user get "$WP_ADMIN_USER" --field=ID)
ENTRADA=$(wp_ post list --post_type=post --name=alta-disponibilidad --field=ID)
if [ -z "$ENTRADA" ]; then
  wp_ post create --post_type=post --post_name=alta-disponibilidad --post_status=publish \
    --post_author="$ADMIN_ID" --post_title="WordPress en alta disponibilidad" \
    --post_content="Esta entrada se guarda en un clúster MariaDB Galera de tres nodos y se sirve desde dos servidores web detrás de HAProxy."
else
  wp_ post update "$ENTRADA" --post_author="$ADMIN_ID"
fi

chown -R www-data:www-data "$WP_PATH"
find "$WP_PATH" -type d -exec chmod 755 {} +
find "$WP_PATH" -type f -exec chmod 644 {} +
chmod 640 "$WP_PATH/wp-config.php"
log "WordPress listo en $WP_URL"
