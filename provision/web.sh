#!/usr/bin/env bash
# =====================================================================
# web.sh - Servidor web Nginx (web1Marcos y web2Marcos).
# Monta WordPress por NFS (solo lectura) y manda el PHP a PHP-FPM, que
# está en nfsMarcos. Añade la cabecera X-Servidor para ver qué web
# ha respondido y comprobar el reparto de carga.
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }

log "Instalando Nginx y el cliente NFS"
apt-get update -qq
apt-get install -y -qq nginx nfs-common >/dev/null

log "Montando $IP_NFS:$WP_PATH por NFS"
mkdir -p "$WP_PATH"
LINEA="$IP_NFS:$WP_PATH $WP_PATH nfs ro,_netdev,noatime 0 0"
grep -qF "$LINEA" /etc/fstab || echo "$LINEA" >> /etc/fstab
systemctl daemon-reload
mountpoint -q "$WP_PATH" || mount "$WP_PATH"

log "Configurando Nginx"
echo "server_tokens off;" > /etc/nginx/conf.d/seguridad.conf
echo "client_max_body_size ${UPLOAD_MAX};" > /etc/nginx/conf.d/subidas.conf
cat > /etc/nginx/sites-available/wordpress <<CONF
# Sitio WordPress (creado por web.sh)
server {
    listen 80 default_server;
    server_name _;
    root ${WP_PATH};
    index index.php;

    # IP real del cliente (la manda HAProxy en X-Forwarded-For)
    set_real_ip_from ${IP_BAL};
    real_ip_header X-Forwarded-For;

    # Para comprobar qué servidor web ha atendido la petición
    add_header X-Servidor \$hostname always;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass ${IP_NFS}:9000;
    }

    location = /xmlrpc.php { deny all; }
    location ~* ^/wp-content/uploads/.*\.php\$ { deny all; }
    location ~ /\.(?!well-known) { deny all; }
}
CONF
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable nginx >/dev/null
systemctl reload nginx
log "Servidor web listo"
