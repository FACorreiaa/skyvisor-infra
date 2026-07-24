output "ipv4_address" { value = hcloud_server.cluster.ipv4_address }
output "ipv6_address" { value = hcloud_server.cluster.ipv6_address }
output "storage_box_server" { value = hcloud_storage_box.backups.server }
output "storage_box_username" { value = hcloud_storage_box.backups.username }
output "kubeconfig_command" {
  value = "scp root@${hcloud_server.cluster.ipv4_address}:/etc/rancher/k3s/k3s.yaml ./kubeconfig && sed -i.bak 's/127.0.0.1/${hcloud_server.cluster.ipv4_address}/' ./kubeconfig"
}
