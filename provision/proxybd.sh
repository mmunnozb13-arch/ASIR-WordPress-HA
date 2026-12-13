#!/usr/bin/env bash
# =====================================================================
# proxybd.sh - HAProxy en modo TCP delante de los tres nodos Galera.
# WordPress se conecta a proxyBD:3306 y HAProxy reparte las conexiones.
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }

log "Instalando HAProxy y el cliente de MariaDB"
apt-get update -qq
apt-get install -y -qq haproxy mariadb-client >/dev/null

log "Configurando HAProxy para MySQL"
# Permite escuchar en la IP aunque la red privada tarde en subir al arrancar
echo "net.ipv4.ip_nonlocal_bind = 1" > /etc/sysctl.d/99-nonlocal-bind.conf
sysctl -q -p /etc/sysctl.d/99-nonlocal-bind.conf
cat > /etc/haproxy/haproxy.cfg <<CFG
# HAProxy para el clúster Galera (creado por proxybd.sh)
global
    log /dev/log local0
    user haproxy
    group haproxy
    daemon
    maxconn 2048

defaults
    log     global
    mode    tcp
    option  tcplog
    timeout connect 5s
    timeout client  1h
    timeout server  1h

# Conexiones de WordPress -> nodos Galera
listen galera
    bind ${IP_PROXYBD}:3306
    balance roundrobin
    option mysql-check user haproxy post-41
    server db1Marcos ${IP_DB1}:3306 check
    server db2Marcos ${IP_DB2}:3306 check
    server db3Marcos ${IP_DB3}:3306 check

# Página de estadísticas: http://${IP_PROXYBD}:8404/stats
listen estadisticas
    bind ${IP_PROXYBD}:8404
    mode http
    stats enable
    stats uri /stats
    stats refresh 5s
    stats auth ${STATS_USER}:${STATS_PASSWORD}
CFG
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy >/dev/null
systemctl restart haproxy

esperar 12 "el clúster a través de HAProxy" \
  mariadb -h "$IP_PROXYBD" -u "$DB_USER" -p"$DB_PASSWORD" -e "SELECT 1"
log "proxyBD listo: $(mariadb -h "$IP_PROXYBD" -u "$DB_USER" -p"$DB_PASSWORD" -NBe 'SELECT @@hostname') responde"
