#!/usr/bin/env bash
# =====================================================================
# galera-arranque.sh - Se ejecuta en cada arranque de los nodos.
# Tras un "vagrant halt" ningún nodo puede arrancar solo: Galera necesita
# que uno cree el clúster de nuevo. Lo hace db1 y los demás se unen.
# =====================================================================
. /vagrant/provision/comun.sh || { echo "ERROR: no existe /vagrant/provision/comun.sh (la carpeta /vagrant no se ha sincronizado)"; exit 1; }
PAPEL=$1

# La primera vez aún no está configurado Galera: no hay nada que hacer
[ -f /etc/mysql/mariadb.conf.d/60-galera.cnf ] || exit 0
grep -q wsrep_on /etc/mysql/mariadb.conf.d/60-galera.cnf || exit 0

# Esperar a que systemd termine de intentar arrancar MariaDB
for _ in $(seq 1 40); do
  [ "$(systemctl is-active mariadb || true)" = "activating" ] || break
  sleep 3
done

if systemctl is-active --quiet mariadb; then
  log "MariaDB ya está en marcha"
  exit 0
fi

if [ "$PAPEL" = "primero" ]; then
  log "Volviendo a crear el clúster desde este nodo"
  systemctl stop mariadb || true
  # Permite arrancar desde este nodo aunque no fuera el último en pararse
  sed -i 's/^safe_to_bootstrap:.*/safe_to_bootstrap: 1/' /var/lib/mysql/grastate.dat
  galera_new_cluster
else
  log "Uniéndose al clúster"
  systemctl start mariadb
fi
log "Nodos en el clúster: $(mariadb -NBe "SHOW STATUS LIKE 'wsrep_cluster_size'" | cut -f2)"
