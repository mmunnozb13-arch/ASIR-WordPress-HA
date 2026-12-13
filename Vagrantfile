# -*- mode: ruby -*-
# vi: set ft=ruby :
#
# Práctica 2: WordPress en alta disponibilidad
# Autor: Marcos Muñoz Barroso · 2º ASIR · IES Albarregas
#
#  Red frontal 192.168.56.0/24          Red de datos 192.168.57.0/24
#  ----------------------------         -----------------------------
#  balanceadorMarcos  .10 (HAProxy)
#  web1Marcos         .11 (Nginx)
#  web2Marcos         .12 (Nginx)
#  nfsMarcos          .20 (NFS+PHP-FPM) nfsMarcos      .20
#                                       proxyBDMarcos  .30 (HAProxy MySQL)
#                                       db1Marcos      .41 (Galera)
#                                       db2Marcos      .42 (Galera)
#                                       db3Marcos      .43 (Galera)
#
# Las máquinas se crean una detrás de otra en el orden en que están
# definidas (primero el clúster, al final los balanceadores), porque cada
# capa necesita que la anterior ya funcione.

ENV["VAGRANT_NO_PARALLEL"] = "yes"   # libvirt las crearía todas a la vez

# Crea una máquina con su memoria y sus IP
def maquina(config, nombre, memoria, ips)
  config.vm.define nombre do |m|
    m.vm.hostname = nombre
    ips.each { |ip| m.vm.network "private_network", ip: ip }
    m.vm.provider "virtualbox" do |vb|
      vb.name   = nombre
      vb.memory = memoria
      vb.cpus   = 1
    end
    m.vm.provider "libvirt" do |lv|
      lv.memory = memoria
      lv.cpus   = 1
    end
    yield m
  end
end

Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"
  # rsync funciona igual con VirtualBox y con libvirt (requiere rsync en el anfitrión)
  config.vm.synced_folder ".", "/vagrant", type: "rsync",
    rsync__exclude: [".git/", ".vagrant/", "img/"]

  # ---------------- Capa de datos: clúster MariaDB Galera ----------------
  [["db1Marcos", "192.168.57.41", "primero"],
   ["db2Marcos", "192.168.57.42", "unirse"],
   ["db3Marcos", "192.168.57.43", "unirse"]].each do |nombre, ip, papel|
    maquina(config, nombre, 768, [ip]) do |m|
      m.vm.provision "galera", type: "shell", path: "provision/galera.sh",
        args: [nombre, ip, papel]
      # Cada vez que arranca (vagrant up / reload) comprueba que el clúster está en marcha
      m.vm.provision "galera-arranque", type: "shell", run: "always",
        path: "provision/galera-arranque.sh", args: [papel]
    end
  end

  # ---------------- Balanceador de la base de datos ----------------
  maquina(config, "proxyBDMarcos", 384, ["192.168.57.30"]) do |m|
    m.vm.provision "proxybd", type: "shell", path: "provision/proxybd.sh"
  end

  # ---------------- NFS + PHP-FPM (con WordPress) ----------------
  maquina(config, "nfsMarcos", 1024, ["192.168.56.20", "192.168.57.20"]) do |m|
    m.vm.provision "nfs",       type: "shell", path: "provision/nfs.sh"
    m.vm.provision "wordpress", type: "shell", path: "provision/wordpress.sh"
  end

  # ---------------- Servidores web ----------------
  [["web1Marcos", "192.168.56.11"], ["web2Marcos", "192.168.56.12"]].each do |nombre, ip|
    maquina(config, nombre, 384, [ip]) do |m|
      m.vm.provision "web", type: "shell", path: "provision/web.sh"
    end
  end

  # ---------------- Balanceador web ----------------
  maquina(config, "balanceadorMarcos", 384, ["192.168.56.10"]) do |m|
    m.vm.network "forwarded_port", guest: 80,   host: 8080
    m.vm.network "forwarded_port", guest: 443,  host: 8443
    m.vm.provision "balanceador", type: "shell", path: "provision/balanceador.sh"
  end
end
