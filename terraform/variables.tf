variable "tenancy_ocid" {
  description = "OCID of the tenancy (Oracle Console -> Tenancy details)."
  type        = string
}

variable "user_ocid" {
  description = "OCID of the user that owns the API key."
  type        = string
}

variable "fingerprint" {
  description = "Fingerprint of the API signing key uploaded to the user."
  type        = string
}

variable "private_key_path" {
  description = "Path to the API signing private key (.pem). Keep it outside this repo."
  type        = string
}

variable "region" {
  description = <<-EOT
    Home region of the tenancy. Always Free compute only exists in the home
    region, and the home region is chosen once at signup and is permanent.
    It decides the country your VPN appears in.
  EOT
  type        = string
  default     = "eu-frankfurt-1"
}

variable "compartment_ocid" {
  description = "Compartment for the resources. Empty string uses the root compartment (the tenancy)."
  type        = string
  default     = ""
}

variable "project_name" {
  description = "Name prefix for all created resources."
  type        = string
  default     = "family-vpn"
}

variable "instance_shape" {
  description = <<-EOT
    Always Free shape. VM.Standard.E2.1.Micro (AMD, 1 GB RAM, 50 Mbps cap) is
    the reliable default. VM.Standard.A1.Flex (Arm, up to 2 OCPU / 12 GB,
    higher bandwidth) is faster but often shows "out of host capacity",
    especially in eu-frankfurt-1.
  EOT
  type        = string
  default     = "VM.Standard.E2.1.Micro"

  validation {
    condition     = contains(["VM.Standard.E2.1.Micro", "VM.Standard.A1.Flex"], var.instance_shape)
    error_message = "Only the two Always Free shapes are allowed: VM.Standard.E2.1.Micro or VM.Standard.A1.Flex."
  }
}

variable "a1_ocpus" {
  description = "OCPUs when instance_shape is VM.Standard.A1.Flex. Free allowance is 2 OCPUs total per tenancy."
  type        = number
  default     = 1

  validation {
    condition     = var.a1_ocpus >= 1 && var.a1_ocpus <= 2
    error_message = "Stay within the Always Free allowance: 1 or 2 OCPUs."
  }
}

variable "a1_memory_gb" {
  description = "Memory (GB) when instance_shape is VM.Standard.A1.Flex. Free allowance is 12 GB total per tenancy."
  type        = number
  default     = 6

  validation {
    condition     = var.a1_memory_gb >= 1 && var.a1_memory_gb <= 12
    error_message = "Stay within the Always Free allowance: 1-12 GB."
  }
}

variable "availability_domain_number" {
  description = <<-EOT
    Index (0-based) into the region's availability domain list. In multi-AD
    regions like Frankfurt an E2.1.Micro can only be created in one AD; if
    you get "out of host capacity", try 1 and 2.
  EOT
  type        = number
  default     = 0
}

variable "ssh_public_key" {
  description = "Public key for SSH access to the server (contents of id_ed25519.pub, not the path)."
  type        = string
  sensitive   = true
}

variable "ssh_allowed_cidr" {
  description = "CIDR allowed to reach SSH. Set this to your own IP/32. WireGuard itself listens on UDP and stays open to the world."
  type        = string
  default     = "0.0.0.0/0"
}

variable "wg_port" {
  description = "UDP port WireGuard listens on."
  type        = number
  default     = 51820
}
