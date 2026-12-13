#!/usr/bin/env bash
# =====================================================================
# comprobaciones.sh - Se ejecuta en el ANFITRIÓN, desde la carpeta del
# proyecto:  bash scripts/comprobaciones.sh
# Muestra todo lo que hay que capturar para la práctica y lo guarda
# también en comprobaciones.txt.
# =====================================================================
cd "$(dirname "$0")/.." || exit 1
URL=https://localhost:8443

titulo() { printf '\n\033[1;34m===== %s =====\033[0m\n' "$*"; }
ssh_() { vagrant ssh "$1" -c "$2" 2>/dev/null; }

{
titulo "1. Estado de las máquinas"
vagrant status

titulo "2. Clúster Galera (tamaño, estado y nodos)"
for n in db1Marcos db2Marcos db3Marcos; do
  echo "--- $n"
  ssh_ "$n" "sudo mariadb -e \"SHOW STATUS WHERE Variable_name IN ('wsrep_cluster_size','wsrep_cluster_status','wsrep_local_state_comment','wsrep_incoming_addresses')\""
done

titulo "3. La BD se replica: se crea una tabla en db1 y se lee en db3"
ssh_ db1Marcos "sudo mariadb -e \"CREATE DATABASE IF NOT EXISTS prueba_galera; CREATE TABLE IF NOT EXISTS prueba_galera.t (id INT AUTO_INCREMENT PRIMARY KEY, nodo VARCHAR(30)); INSERT INTO prueba_galera.t (nodo) VALUES (@@hostname);\""
ssh_ db3Marcos "sudo mariadb -e 'SELECT * FROM prueba_galera.t'"

titulo "4. proxyBD reparte las conexiones entre los nodos"
for i in 1 2 3 4 5 6; do
  ssh_ nfsMarcos "set -a; . /vagrant/.env 2>/dev/null || . /vagrant/.env.example; mariadb -h 192.168.57.30 -u \$DB_USER -p\$DB_PASSWORD -NBe 'SELECT @@hostname'"
done

titulo "5. NFS y PHP-FPM"
ssh_ nfsMarcos "sudo exportfs -v; ss -ltnp | grep 9000"
ssh_ web1Marcos "df -hT /var/www/wordpress"
ssh_ web2Marcos "df -hT /var/www/wordpress"

titulo "6. El balanceador reparte entre web1 y web2 (cabecera X-Servidor)"
for i in 1 2 3 4 5 6; do
  curl -skI "$URL/" | grep -i -E '^(HTTP|x-servidor)' | tr '\r\n' '  '; echo
done

titulo "7. Redirección HTTP -> HTTPS"
curl -sI http://localhost:8080/ | head -3

titulo "8. HTTP/2"
curl -sk -o /dev/null -w 'Protocolo: HTTP/%{http_version}\n' "$URL/"

} 2>&1 | tee comprobaciones.txt
echo; echo "Guardado en comprobaciones.txt"
