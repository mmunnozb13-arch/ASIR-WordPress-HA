# Práctica 2: WordPress en alta disponibilidad (HAProxy + NFS + Galera)

**Autor:** Marcos Muñoz Barroso · 2º ASIR · IES Albarregas · Curso 2026/27


## Índice

1. [Introducción](#1-introducción)
2. [Arquitectura](#2-arquitectura)
3. [Estructura del repositorio](#3-estructura-del-repositorio)
4. [Puesta en marcha](#4-puesta-en-marcha)
5. [Capa de datos: clúster Galera y proxyBD](#5-capa-de-datos-clúster-galera-y-proxybd)
6. [NFS y PHP-FPM](#6-nfs-y-php-fpm)
7. [Servidores web y balanceador](#7-servidores-web-y-balanceador)
8. [Comprobaciones y capturas](#8-comprobaciones-y-capturas)
9. [Problemas encontrados y soluciones](#9-problemas-encontrados-y-soluciones)
10. [Bibliografía](#10-bibliografía)

## 1. Introducción

Se despliega WordPress en una infraestructura de **alta disponibilidad** de ocho máquinas Debian 12 creadas con Vagrant. Los servidores web y la base de datos están duplicados, de modo que la caída de una de esas máquinas no deja el sitio sin servicio:

- un **balanceador HAProxy** recibe las peticiones por HTTPS y las reparte entre **dos servidores web Nginx**;
- los dos web leen WordPress de una carpeta compartida por **NFS** y mandan el PHP a **PHP-FPM**, que corre en el mismo servidor NFS;
- WordPress guarda los datos en un **clúster MariaDB Galera de tres nodos** (multimaestro, replicación síncrona), al que se accede a través de **otro HAProxy** (proxyBD).

Todo se instala con `vagrant up`, sin pasos manuales.

## 2. Arquitectura

| Máquina | Red frontal (192.168.56.0/24) | Red de datos (192.168.57.0/24) | Servicio |
|---|---|---|---|
| `balanceadorMarcos` | 192.168.56.10 | — | HAProxy (HTTPS, HTTP/2) · puertos 8080/8443 del anfitrión |
| `web1Marcos` | 192.168.56.11 | — | Nginx |
| `web2Marcos` | 192.168.56.12 | — | Nginx |
| `nfsMarcos` | 192.168.56.20 | 192.168.57.20 | NFS + PHP-FPM 8.2 + WP-CLI |
| `proxyBDMarcos` | — | 192.168.57.30 | HAProxy (TCP 3306) |
| `db1Marcos` | — | 192.168.57.41 | MariaDB Galera |
| `db2Marcos` | — | 192.168.57.42 | MariaDB Galera |
| `db3Marcos` | — | 192.168.57.43 | MariaDB Galera |

```
                    Navegador del anfitrión
                     https://localhost:8443
                               │
               ┌───────────────┴────────────────┐
               │ balanceadorMarcos (HAProxy)    │
               │ TLS + HTTP/2, round robin      │
               └───────┬───────────────┬────────┘
                       │ HTTP          │ HTTP
               ┌───────▼─────┐   ┌─────▼───────┐
               │ web1Marcos  │   │ web2Marcos  │   Nginx
               └───────┬─────┘   └─────┬───────┘
                       │ NFS (ficheros) + FastCGI :9000 (PHP)
                     ┌─▼───────────────▼─┐
                     │ nfsMarcos         │   NFS + PHP-FPM
                     └─────────┬─────────┘
   ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─│─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─  red de datos
                     ┌─────────▼─────────┐
                     │ proxyBDMarcos     │   HAProxy TCP :3306
                     └──┬───────┬──────┬─┘
                   ┌────▼┐  ┌───▼─┐  ┌─▼───┐
                   │ db1 │◀▶│ db2 │◀▶│ db3 │  Galera (replicación síncrona)
                   └─────┘  └─────┘  └─────┘
```

Las dos redes están separadas a propósito: los servidores web **no tienen acceso** a la red de datos. Solo `nfsMarcos` (donde se ejecuta el PHP) está en las dos.

## 3. Estructura del repositorio

```
.
├── Vagrantfile               # Las 8 máquinas y el orden de creación
├── .env.example              # Variables y contraseñas de ejemplo
├── .gitignore
├── README.md
├── img/                      # Capturas
├── provision/
│   ├── comun.sh              # Variables, IP y funciones comunes
│   ├── galera.sh             # Nodo Galera (crear el clúster o unirse)
│   ├── galera-arranque.sh    # Recupera el clúster en cada arranque
│   ├── proxybd.sh            # HAProxy para MySQL
│   ├── nfs.sh                # NFS + PHP-FPM
│   ├── wordpress.sh          # WordPress con WP-CLI
│   ├── web.sh                # Nginx + montaje NFS
│   └── balanceador.sh        # HAProxy web (HTTPS, HTTP/2, estadísticas)
└── scripts/
    └── comprobaciones.sh     # Pruebas para las capturas (se ejecuta en el anfitrión)
```

## 4. Puesta en marcha

```bash
git clone https://github.com/mmunnozb13-arch/ASIR-WordPress-HA.git
cd ASIR-WordPress-HA
cp .env.example .env        # cambiar las contraseñas
vagrant up
```

Las máquinas se crean **una detrás de otra** en este orden, porque cada capa necesita la anterior: `db1 → db2 → db3 → proxyBD → nfs → web1 → web2 → balanceador`. El Vagrantfile fuerza este comportamiento con `VAGRANT_NO_PARALLEL=yes` (libvirt, por defecto, las crearía a la vez).

Al terminar, WordPress está en **https://localhost:8443**. El certificado es autofirmado, así que el navegador pide aceptar el aviso.

Memoria total: unos 4,5 GB.

**Requisitos en Fedora.** Vale VirtualBox o libvirt/KVM. La carpeta `/vagrant` se sincroniza con rsync:

```bash
sudo dnf install vagrant vagrant-libvirt rsync
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt $USER      # cerrar sesión y volver a entrar
vagrant up --provider=libvirt
```

Con VirtualBox, si aparece `VERR_VMX_IN_VMX_ROOT_MODE`, hay que descargar KVM antes: `sudo modprobe -r kvm_intel` (o `kvm_amd`).

## 5. Capa de datos: clúster Galera y proxyBD

**galera.sh** instala `mariadb-server`, `galera-4` y `rsync` y escribe `/etc/mysql/mariadb.conf.d/60-galera.cnf`:

```ini
[galera]
wsrep_on                 = ON
wsrep_provider           = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name       = galera_marcos
wsrep_cluster_address    = gcomm://192.168.57.41,192.168.57.42,192.168.57.43
wsrep_node_name          = db1Marcos
wsrep_node_address       = 192.168.57.41
wsrep_sst_method         = rsync
binlog_format            = row
default_storage_engine   = InnoDB
innodb_autoinc_lock_mode = 2
```

- `db1Marcos` arranca el clúster con **`galera_new_cluster`** y crea la base de datos, el usuario de WordPress (`wp_marcos@'192.168.57.%'`) y el usuario `haproxy` sin contraseña que usa HAProxy para comprobar los nodos. Como Galera replica también las sentencias de usuarios, no hace falta repetirlas en los otros nodos.
- `db2Marcos` y `db3Marcos` arrancan MariaDB normalmente: al ver el clúster se unen y reciben una copia completa de los datos (**SST** por rsync).
- `binlog_format=row` e `innodb_autoinc_lock_mode=2` son obligatorios en Galera; `bind-address` se cambia a la IP de cada nodo.

**galera-arranque.sh** se ejecuta en cada `vagrant up`. Si se apagan todas las máquinas, ningún nodo puede volver a arrancar solo porque no encuentra el clúster; el script hace que `db1` lo cree de nuevo (marcando `safe_to_bootstrap: 1` en `grastate.dat`) y los otros dos se unen.

**proxybd.sh** configura HAProxy en modo TCP:

```
listen galera
    bind 192.168.57.30:3306
    balance roundrobin
    option mysql-check user haproxy post-41
    server db1Marcos 192.168.57.41:3306 check
    server db2Marcos 192.168.57.42:3306 check
    server db3Marcos 192.168.57.43:3306 check
```
### Cómo volver a arrancar el clúster Galera

Si se apagan todas las máquinas, ningún nodo puede arrancar MariaDB por sí solo, porque cada uno intenta unirse a los otros dos, que también están apagados. Hay que crear el clúster de nuevo desde un nodo y después arrancar los demás.

**Automático:** basta con `vagrant up`. `galera-arranque.sh` se ejecuta en cada arranque; en `db1Marcos` marca el nodo como seguro y vuelve a crear el clúster, y `db2Marcos` y `db3Marcos` se unen a él.

**A mano:**

1. Ver qué nodo tiene los datos más recientes (el de mayor `seqno`, o el que tenga `safe_to_bootstrap: 1`):
   `sudo cat /var/lib/mysql/grastate.dat`
2. En ese nodo, poner `safe_to_bootstrap: 1` en ese fichero si no lo tiene y crear el clúster:
   `sudo galera_new_cluster`
3. En los otros dos nodos: `sudo systemctl start mariadb`
4. Comprobar que el tamaño vuelve a ser 3:
   `sudo mariadb -e "SHOW STATUS LIKE 'wsrep_cluster_size'"`

## 6. NFS y PHP-FPM

`nfsMarcos` exporta `/var/www/wordpress` solo a la red frontal y ejecuta PHP-FPM escuchando por TCP:

```bash
# /etc/exports.d/wordpress.exports
/var/www/wordpress 192.168.56.0/24(rw,sync,no_subtree_check)

# /etc/php/8.2/fpm/pool.d/www.conf
listen = 192.168.56.20:9000
listen.allowed_clients = 192.168.56.11,192.168.56.12
```

**wordpress.sh** instala WordPress con WP-CLI (como `www-data`). El `DB_HOST` es `192.168.57.30` (proxyBD). Como HAProxy descifra el HTTPS, se añade a `wp-config.php`:

```php
if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
```

Sin esto, WordPress cree que la petición es HTTP y entra en un bucle de redirecciones al acceder al panel.

## 7. Servidores web y balanceador

**web.sh** monta la carpeta por NFS en **solo lectura** (los web nunca escriben; las subidas las guarda PHP en `nfsMarcos`) y configura Nginx:

```nginx
location ~ \.php$ {
    include snippets/fastcgi-php.conf;
    fastcgi_pass 192.168.56.20:9000;
}
add_header X-Servidor $hostname always;   # para ver qué web responde
```

**balanceador.sh** configura HAProxy con un certificado autofirmado, HTTP/2, redirección de HTTP a HTTPS y reparto round robin:

```
frontend https
    bind *:443 ssl crt /etc/haproxy/certs/wordpress.pem alpn h2,http/1.1
    option forwardfor
    http-request set-header X-Forwarded-Proto https
    default_backend webs

backend webs
    balance roundrobin
    option httpchk
    http-check send meth HEAD uri /wp-includes/images/blank.gif
    server web1Marcos 192.168.56.11:80 check
    server web2Marcos 192.168.56.12:80 check
```

Estadísticas en `http://192.168.56.10:8404/stats` (usuario y contraseña del `.env`).

![WordPress por HTTPS](img/wordpress-https.png)

## 8. Comprobaciones y capturas

Desde la carpeta del proyecto, en el anfitrión:

```bash
bash scripts/comprobaciones.sh        # guarda todo en comprobaciones.txt
```

| Captura (`img/`) | Qué tiene que verse | Cómo |
|---|---|---|
| `vagrant-status.png` | Las 8 máquinas `running` | `vagrant status` |
| `galera-cluster.png` | `wsrep_cluster_size = 3` y `Synced` | apartado 2 de `comprobaciones.sh` |
| `galera-replicacion.png` | Fila insertada en db1 leída en db3 | apartado 3 |
| `proxybd-reparto.png` | `@@hostname` alternando db1, db2, db3 | apartado 4 |
| `proxybd-stats.png` | Los tres nodos en verde | navegador: `http://192.168.57.30:8404/stats` |
| `nfs.png` | Exportación y montaje `nfs4` en los web | apartado 5 |
| `balanceo.png` | `X-Servidor` alternando web1 y web2 | apartado 6 |
| `redireccion.png` | `301` hacia `https://` | apartado 7 |
| `http2.png` | Protocolo `h2` | navegador (F12 → Red → columna Protocolo) |
| `wordpress-https.png` | WordPress con el candado y la entrada de alta disponibilidad | navegador |
| `balanceador-stats.png` | web1 y web2 en verde | `http://192.168.56.10:8404/stats` |
| `caida-web.png` | Con `vagrant halt web1Marcos` la web sigue y en estadísticas web1 sale en rojo | navegador + terminal |
| `caida-db.png` | Con `vagrant halt db2Marcos` la web sigue y el clúster baja a 2 | navegador + `comprobaciones.sh` |
| `galera-reinicio.png` | Tras `vagrant halt` y `vagrant up` de todo, el clúster vuelve a tener 3 nodos | `SHOW STATUS LIKE 'wsrep_cluster_size'` |

### Resultados

**Las ocho máquinas en marcha.**

![vagrant status](img/vagrant-status.png)

**Clúster Galera.** Los tres nodos están en el clúster (`wsrep_cluster_size = 3`), sincronizados (`Synced`) y forman el componente primario (`Primary`).

![Estado del clúster Galera](img/galera-cluster.png)

**Replicación.** Se inserta una fila en `db1Marcos` y aparece al instante en `db2Marcos` y `db3Marcos`. Los identificadores van de 3 en 3 porque Galera reparte los autoincrementos entre los nodos para que no choquen (`auto_increment_increment = 3`).

![Replicación entre nodos](img/galera-replicacion.png)

**proxyBD.** Seis conexiones seguidas desde `nfsMarcos` a `192.168.57.30:3306` las atienden los tres nodos por turnos (round robin).

![Reparto de proxyBD](img/proxybd-reparto.png)

![Estadísticas de proxyBD: los tres nodos en verde](img/proxybd-stats.png)

**NFS.** Los dos servidores web tienen montada la misma carpeta `192.168.56.20:/var/www/wordpress` por NFSv4.

![Montaje NFS en web1 y web2](img/nfs.png)

**Balanceo web.** La cabecera `X-Servidor` alterna entre `web1marcos` y `web2marcos`; todas las respuestas son `HTTP/2 200`.

![Reparto entre web1 y web2](img/balanceo.png)

![Estadísticas del balanceador: web1 y web2 en verde](img/balanceador-stats.png)

**Redirección y HTTP/2.** La petición a `http://localhost:8080` devuelve un `301` hacia `https://localhost:8443/`, y el navegador carga la página con el protocolo `HTTP/2`.

![Redirección HTTP a HTTPS](img/redireccion.png)

![HTTP/2 en las herramientas de desarrollador](img/http2.png)

**Caída de un servidor web.** Con `web1Marcos` apagado, todas las peticiones las atiende `web2Marcos` y la web sigue respondiendo `200`.

![Caída de web1](img/caida-web.png)

**Caída de un nodo de la base de datos.** Con `db2Marcos` apagado, el clúster sigue funcionando con dos nodos y WordPress responde `200`. Al volver a arrancarlo, se une solo al clúster y el tamaño vuelve a 3.

![Caída de db2](img/caida-db.png)

![db2 vuelve al clúster](img/caida-db-recuperado.png)

**Recuperación tras apagar todas las máquinas.** Después de un `vagrant halt` de toda la infraestructura y un nuevo `vagrant up`, `galera-arranque.sh` hace que `db1Marcos` vuelva a crear el clúster y los otros dos nodos se unen solos: el clúster vuelve a tener 3 nodos sin intervención manual.

![El clúster se recupera tras apagarlo todo](img/galera-reinicio.png)

## 9. Problemas encontrados y soluciones

- **No existía el paquete de WordPress en español.** `wp core download --locale=es_ES` fallaba porque la última versión (7.2) todavía no tenía paquete traducido. Se resolvió descargando la versión en inglés e instalando después el idioma con `wp language core install es_ES --activate`. Como el contenido de ejemplo se había creado en inglés, el script lo borra y cambia el nombre de la categoría a "Sin categoría".
- **Contact Form 7 pide PHP 8.3.** Debian 12 trae PHP 8.2, así que el plugin no se podía instalar y paraba todo el despliegue. Se cambió el script para que avise y siga con el resto.
- **Corte de luz durante el despliegue.** Se cayó la conexión a internet mientras se creaba `db3Marcos`: no se instaló rsync, la carpeta `/vagrant` quedó vacía y el script siguió ejecutándose sin sus funciones. Se añadió una comprobación para que los scripts se paren si no encuentran `comun.sh`, se configuró apt para usar solo IPv4 y reintentar, y se volvió a aprovisionar el nodo con `vagrant provision db3Marcos`, que se unió al clúster sin problemas.
- **Puertos 8080 y 8443 ocupados.** El balanceador no arrancaba porque la máquina de la práctica LEMP usaba los mismos puertos. Se resolvió apagando esa máquina con `vagrant halt`.
- **Rangos de red de VirtualBox.** VirtualBox 7 solo permite redes host-only dentro de 192.168.56.0/21, por eso se usan 192.168.56.0/24 y 192.168.57.0/24.

## 10. Bibliografía

- Documentación de Vagrant: https://developer.hashicorp.com/vagrant/docs
- MariaDB Galera Cluster: https://mariadb.com/kb/en/galera-cluster/
- HAProxy Configuration Manual: https://docs.haproxy.org/2.6/configuration.html
- WP-CLI: https://developer.wordpress.org/cli/commands/
- **Uso de IA:** Claude (Anthropic), 13/12/2026. Se utilizó para generar el primer borrador de los scripts de aprovisionamiento y de este documento. 
