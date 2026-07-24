locals {
  common_labels = { project = "skyvisor", environment = "production", managed_by = "terraform" }
}

resource "hcloud_ssh_key" "admin" {
  name       = "${var.name}-admin"
  public_key = var.ssh_public_key
  labels     = local.common_labels
}

resource "hcloud_network" "cluster" {
  name     = "${var.name}-network"
  ip_range = "10.42.0.0/16"
  labels   = local.common_labels
}

resource "hcloud_network_subnet" "cluster" {
  network_id   = hcloud_network.cluster.id
  type         = "cloud"
  network_zone = "eu-central"
  ip_range     = "10.42.1.0/24"
}

resource "hcloud_firewall" "cluster" {
  name   = "${var.name}-firewall"
  labels = local.common_labels

  rule {
    direction   = "in"
    protocol    = "tcp"
    port        = "22"
    source_ips  = var.admin_cidrs
    description = "SSH from administrators"
  }
  rule {
    direction   = "in"
    protocol    = "tcp"
    port        = "6443"
    source_ips  = var.admin_cidrs
    description = "Kubernetes API from administrators"
  }
  rule {
    direction   = "in"
    protocol    = "tcp"
    port        = "80"
    source_ips  = ["0.0.0.0/0", "::/0"]
    description = "Public HTTP"
  }
  rule {
    direction   = "in"
    protocol    = "tcp"
    port        = "443"
    source_ips  = ["0.0.0.0/0", "::/0"]
    description = "Public HTTPS"
  }
  rule {
    direction   = "in"
    protocol    = "icmp"
    source_ips  = ["0.0.0.0/0", "::/0"]
    description = "Path MTU discovery"
  }
}

resource "hcloud_server" "cluster" {
  name         = var.name
  location     = var.location
  server_type  = var.server_type
  image        = var.image
  ssh_keys     = [hcloud_ssh_key.admin.id]
  firewall_ids = [hcloud_firewall.cluster.id]
  labels       = local.common_labels
  user_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    k3s_version = var.k3s_version
    volume_id   = hcloud_volume.data.id
  })
  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }
  network {
    network_id = hcloud_network.cluster.id
    ip         = "10.42.1.10"
  }
  depends_on = [hcloud_network_subnet.cluster]
}

resource "hcloud_volume" "data" {
  name      = "${var.name}-data"
  location  = var.location
  size      = var.volume_size_gb
  format    = "ext4"
  automount = false
  labels    = local.common_labels

  lifecycle {
    prevent_destroy = true
  }
}

resource "hcloud_volume_attachment" "data" {
  volume_id = hcloud_volume.data.id
  server_id = hcloud_server.cluster.id
  automount = false
}

resource "hcloud_storage_box" "backups" {
  name             = "${var.name}-backups"
  storage_box_type = var.storage_box_type
  location         = var.storage_box_location
  password         = var.storage_box_password
  ssh_keys         = [var.storage_box_ssh_public_key]
  labels           = local.common_labels

  access_settings = {
    reachable_externally = true
    samba_enabled        = false
    ssh_enabled          = true
    webdav_enabled       = false
    zfs_enabled          = true
  }

  snapshot_plan = {
    max_snapshots = 7
    minute        = 15
    hour          = 5
  }

  delete_protection = true

  lifecycle {
    ignore_changes  = [password, ssh_keys]
    prevent_destroy = true
  }
}
