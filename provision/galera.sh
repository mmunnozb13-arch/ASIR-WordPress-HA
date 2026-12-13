#!/usr/bin/env bash
# =====================================================================
# galera.sh - Nodo del clúster MariaDB Galera.
# Uso: galera.sh <nombre> <ip> primero|unirse
#   primero -> arranca el clúster (galera_new_cluster) y crea BD y usuarios
#   unirse  -> se une al clúster ya arrancado (recibe los datos por SST)
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }
NOMBRE=$1; IP=$2; PAPEL=$3

log "Instalando MariaDB y Galera"
apt-get update -qq
apt-get install -y -qq mariadb-server galera-4 rsync >/dev/null

estado() { mariadb -NBe "SHOW STATUS LIKE '$1'" 2>/dev/null | awk '{print $2}'; }

# Si el nodo ya está en el clúster y sincronizado, no se toca nada
if [ "$(estado wsrep_local_state_comment)" = "Synced" ]; then
  log "$NOMBRE ya está en el clúster (tamaño $(estado wsrep_cluster_size))"
  exit 0
fi

log "Configurando Galera en $NOMBRE ($IP)"
# MariaDB escucha en la IP de la red de datos, no solo en 127.0.0.1
sed -i "s/^\s*#\?\s*bind-address\s*=.*/bind-address = $IP/" \
  /etc/mysql/mariadb.conf.d/50-server.cnf
cat > /etc/mysql/mariadb.conf.d/60-galera.cnf <<CNF
# Configuración de Galera (creado por galera.sh)
[galera]
wsrep_on                 = ON
wsrep_provider           = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name       = ${GALERA_CLUSTER}
wsrep_cluster_address    = gcomm://${IP_DB1},${IP_DB2},${IP_DB3}
wsrep_node_name          = ${NOMBRE}
wsrep_node_address       = ${IP}
wsrep_sst_method         = rsync
binlog_format            = row
default_storage_engine   = InnoDB
innodb_autoinc_lock_mode = 2
CNF

systemctl stop mariadb
if [ "$PAPEL" = "primero" ]; then
  log "Arrancando el clúster con galera_new_cluster"
  galera_new_cluster
  log "Creando la base de datos y los usuarios (se replican al resto)"
  mariadb <<SQL
DROP DATABASE IF EXISTS test;
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
-- Usuario de WordPress: entra desde la red de datos (a través de proxyBD)
CREATE USER IF NOT EXISTS '${DB_USER}'@'${RED_DATOS_SQL}' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER '${DB_USER}'@'${RED_DATOS_SQL}' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'${RED_DATOS_SQL}';
-- Usuario sin privilegios ni contraseña para la comprobación de HAProxy
CREATE USER IF NOT EXISTS 'haproxy'@'${IP_PROXYBD}';
FLUSH PRIVILEGES;
SQL
else
  log "Uniendo $NOMBRE al clúster"
  systemctl start mariadb
fi

sincronizado() { [ "$(estado wsrep_local_state_comment)" = "Synced" ]; }
esperar 24 "la sincronización de $NOMBRE" sincronizado
log "$NOMBRE sincronizado. Nodos en el clúster: $(estado wsrep_cluster_size)"
