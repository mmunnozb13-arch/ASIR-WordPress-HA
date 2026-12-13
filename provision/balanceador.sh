#!/usr/bin/env bash
# =====================================================================
# balanceador.sh - HAProxy delante de los servidores web.
#  - Termina el HTTPS (certificado autofirmado) con HTTP/2
#  - Redirige HTTP a HTTPS
#  - Reparte las peticiones entre web1 y web2 (round robin)
#  - Página de estadísticas en el puerto 8404
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }

log "Instalando HAProxy"
apt-get update -qq
apt-get install -y -qq haproxy openssl curl >/dev/null

# ---------------------------------------------------------------------
# 1. Certificado autofirmado (HAProxy quiere certificado y clave juntos)
# ---------------------------------------------------------------------
CERT=/etc/haproxy/certs/wordpress.pem
mkdir -p /etc/haproxy/certs
if [ ! -f "$CERT" ]; then
  log "Generando certificado autofirmado"
  openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
    -keyout /tmp/wp.key -out /tmp/wp.crt \
    -subj "/C=ES/ST=Badajoz/L=Merida/O=IES Albarregas/OU=ASIR/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1,IP:$IP_BAL"
  cat /tmp/wp.crt /tmp/wp.key > "$CERT"
  rm -f /tmp/wp.key /tmp/wp.crt
  chmod 600 "$CERT"
fi

# ---------------------------------------------------------------------
# 2. Configuración de HAProxy
# ---------------------------------------------------------------------
log "Configurando HAProxy"
cat > /etc/haproxy/haproxy.cfg <<CFG
# Balanceador web (creado por balanceador.sh)
global
    log /dev/log local0
    user haproxy
    group haproxy
    daemon
    maxconn 4096
    ssl-default-bind-options ssl-min-ver TLSv1.2

defaults
    log     global
    mode    http
    option  httplog
    timeout connect 5s
    timeout client  60s
    timeout server  120s

# HTTP -> HTTPS
frontend http
    bind *:80
    http-request redirect prefix ${WP_URL} code 301

# HTTPS (con HTTP/2) -> servidores web
frontend https
    bind *:443 ssl crt ${CERT} alpn h2,http/1.1
    option forwardfor
    http-request set-header X-Forwarded-Proto https
    default_backend webs

backend webs
    balance roundrobin
    # Se comprueba un fichero estático para saber si cada web está vivo
    option httpchk
    http-check send meth HEAD uri /wp-includes/images/blank.gif
    server web1Marcos ${IP_WEB1}:80 check
    server web2Marcos ${IP_WEB2}:80 check

# Estadísticas: http://<IP del balanceador>:8404/stats
listen estadisticas
    bind *:8404
    stats enable
    stats uri /stats
    stats refresh 5s
    stats auth ${STATS_USER}:${STATS_PASSWORD}
CFG
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy >/dev/null
systemctl restart haproxy

esperar 6 "WordPress a través del balanceador" curl -skf -o /dev/null https://127.0.0.1/
log "Balanceador listo"
