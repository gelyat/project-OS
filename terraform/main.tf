# ==============================================================================
# 1. Сетевая инфраструктура (приватная сеть prod-net, подсеть, маршрутизатор)
# ==============================================================================
data "vkcs_networking_network" "extnet" {
  name = "internet"
}

resource "vkcs_networking_network" "prod_net" {
  name = "prod-net"
  sdn  = "sprut"
}

resource "vkcs_networking_subnet" "prod_subnet" {
  name            = "prod-subnet"
  network_id      = vkcs_networking_network.prod_net.id
  cidr            = "192.168.160.0/24"
  dns_nameservers = ["8.8.8.8", "8.8.4.4"]
}

resource "vkcs_networking_router" "prod_router" {
  name                = "prod-router"
  admin_state_up      = true
  external_network_id = data.vkcs_networking_network.extnet.id
}

resource "vkcs_networking_router_interface" "prod_iface" {
  router_id = vkcs_networking_router.prod_router.id
  subnet_id = vkcs_networking_subnet.prod_subnet.id
}

# ==============================================================================
# 2. Группы безопасности (Security Groups) с принципом минимальных привилегий
# ==============================================================================
resource "vkcs_networking_secgroup" "haproxy_sg" {
  name        = "haproxy-sg"
  description = "Security group for HAProxy load balancer (80, 443, 22)"
}

resource "vkcs_networking_secgroup_rule" "haproxy_rules" {
  for_each          = toset(["22", "80", "443"])
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = tonumber(each.value)
  port_range_max    = tonumber(each.value)
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = vkcs_networking_secgroup.haproxy_sg.id
}

resource "vkcs_networking_secgroup" "app_sg" {
  name        = "app-sg"
  description = "Security group for Flask backend servers (5000, 22 from haproxy-sg)"
}

resource "vkcs_networking_secgroup_rule" "app_from_haproxy" {
  for_each          = toset(["22", "5000"])
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = tonumber(each.value)
  port_range_max    = tonumber(each.value)
  remote_group_id   = vkcs_networking_secgroup.haproxy_sg.id
  security_group_id = vkcs_networking_secgroup.app_sg.id
}

resource "vkcs_networking_secgroup" "db_sg" {
  name        = "db-sg"
  description = "Security group for MySQL 8.0 (3306 strictly from app-sg)"
}

resource "vkcs_networking_secgroup_rule" "db_from_app" {
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = 3306
  port_range_max    = 3306
  remote_group_id   = vkcs_networking_secgroup.app_sg.id
  security_group_id = vkcs_networking_secgroup.db_sg.id
}

# ==============================================================================
# 3. Базовые источники данных и SSH-ключ
# ==============================================================================
data "vkcs_compute_flavor" "vm" {
  name = var.vm_flavor
}

data "vkcs_images_image" "ubuntu" {
  visibility = "public"
  default    = true
  properties = {
    mcs_os_distro  = "ubuntu"
    mcs_os_version = "22.04"
  }
}

resource "vkcs_compute_keypair" "key" {
  name       = "leonteva-prod-key"
  public_key = file(var.ssh_public_key_path)
}

# ==============================================================================
# 4. IaaS: 3 виртуальные машины в разных зонах доступности (MS1, PA2, ME1)
# ==============================================================================
resource "vkcs_compute_instance" "haproxy" {
  name               = "haproxy-leonteva"
  flavor_id          = data.vkcs_compute_flavor.vm.id
  key_pair           = vkcs_compute_keypair.key.name
  availability_zone  = "MS1"
  security_group_ids = [vkcs_networking_secgroup.haproxy_sg.id]

  block_device {
    uuid                  = data.vkcs_images_image.ubuntu.id
    source_type           = "image"
    destination_type      = "volume"
    volume_type           = "ceph-ssd"
    volume_size           = 15
    boot_index            = 0
    delete_on_termination = true
  }

  network {
    uuid = vkcs_networking_network.prod_net.id
  }

  depends_on = [vkcs_networking_router_interface.prod_iface]
}

locals {
  app_azs = ["PA2", "ME1"]
}

resource "vkcs_compute_instance" "app" {
  count              = 2
  name               = "app${count.index + 1}-leonteva"
  flavor_id          = data.vkcs_compute_flavor.vm.id
  key_pair           = vkcs_compute_keypair.key.name
  availability_zone  = local.app_azs[count.index]
  security_group_ids = [vkcs_networking_secgroup.app_sg.id]

  block_device {
    uuid                  = data.vkcs_images_image.ubuntu.id
    source_type           = "image"
    destination_type      = "volume"
    volume_type           = "ceph-ssd"
    volume_size           = 15
    boot_index            = 0
    delete_on_termination = true
  }

  network {
    uuid = vkcs_networking_network.prod_net.id
  }

  depends_on = [vkcs_networking_router_interface.prod_iface]
}

# ==============================================================================
# 5. Сервер БД MySQL 8.0 (подключение по TCP 3306 ТОЛЬКО от app_sg)
# ==============================================================================
resource "vkcs_compute_instance" "mysql_vm" {
  name               = "mysql-leonteva"
  flavor_id          = data.vkcs_compute_flavor.vm.id
  key_pair           = vkcs_compute_keypair.key.name
  availability_zone  = "MS1"
  security_group_ids = [vkcs_networking_secgroup.db_sg.id]

  block_device {
    uuid                  = data.vkcs_images_image.ubuntu.id
    source_type           = "image"
    destination_type      = "volume"
    volume_type           = "ceph-ssd"
    volume_size           = 10
    boot_index            = 0
    delete_on_termination = true
  }

  network {
    uuid = vkcs_networking_network.prod_net.id
  }

  user_data = <<-EOF
    #!/bin/bash
    apt-get update && apt-get install -y mysql-server
    sed -i 's/^bind-address.*/bind-address = 0.0.0.0/' /etc/mysql/mysql.conf.d/mysqld.cnf
    systemctl restart mysql
    mysql -e "CREATE DATABASE ${var.db_name}; CREATE USER '${var.db_user}'@'%' IDENTIFIED BY '${var.db_password}'; GRANT ALL PRIVILEGES ON ${var.db_name}.* TO '${var.db_user}'@'%'; FLUSH PRIVILEGES;"
  EOF

  depends_on = [vkcs_networking_router_interface.prod_iface]
}

# ==============================================================================
# 6. Выходные значения (внутренние IP-адреса инфраструктуры)
# ==============================================================================
output "infra_ips" {
  value = {
    haproxy = vkcs_compute_instance.haproxy.access_ip_v4
    app1    = vkcs_compute_instance.app[0].access_ip_v4
    app2    = vkcs_compute_instance.app[1].access_ip_v4
    mysql   = vkcs_compute_instance.mysql_vm.access_ip_v4
  }
}
