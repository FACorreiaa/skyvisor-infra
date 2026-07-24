variable "name" {
  type    = string
  default = "skyvisor-production"
}

variable "location" {
  type    = string
  default = "fsn1"
}

variable "server_type" {
  type    = string
  default = "cax21"
}

variable "image" {
  type    = string
  default = "ubuntu-24.04"
}

variable "ssh_public_key" {
  type      = string
  sensitive = true
}

variable "admin_cidrs" {
  type = list(string)
  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for cidr in var.admin_cidrs : cidr != "0.0.0.0/0" && cidr != "::/0"])
    error_message = "admin_cidrs must contain explicit trusted networks, not the public internet."
  }
}

variable "k3s_version" {
  type    = string
  default = "v1.36.1+k3s1"
}

variable "volume_size_gb" {
  type    = number
  default = 40
}

variable "storage_box_type" {
  type    = string
  default = "bx11"
}

variable "storage_box_location" {
  type    = string
  default = "fsn1"
}

variable "storage_box_password" {
  type        = string
  sensitive   = true
  description = "Initial Storage Box password. Terraform ignores later changes because the API cannot update it in place."
}

variable "storage_box_ssh_public_key" {
  type        = string
  description = "Dedicated public key used by the in-cluster rclone backup jobs."
}
